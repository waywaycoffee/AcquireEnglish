"""Single-page JSONL worker for local Qwen3-VL GGUF and llama-server on Windows.

python -u tapbook_gguf_worker.py --server .../llama-server.exe --model ...gguf --mmproj ...gguf
Only the caller handles the book queue. No Python dependencies beyond the standard library.
"""
from __future__ import annotations

import argparse
import base64
from concurrent.futures import Future, wait
from contextlib import contextmanager
import http.client
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
from threading import Thread
import time

MODEL = "Qwen3-VL-4B-Instruct-Q8_0"
HOST = "127.0.0.1"
MAX_LINE = 3 * 1024 * 1024
START_FREE = 7900
TURN_FREE = 2000
IDLE_SECONDS = 6 * 60


class Unavailable(Exception):
    """Only fixed, non-sensitive error codes are sent to the caller."""


def _contain_worker() -> None:
    if os.name != "nt":
        raise Unavailable("windows_required")
    import ctypes as ct
    from ctypes import wintypes as wt

    # Assign this worker before spawning anything so there is no orphan window
    # between CreateProcess and assigning the child. No existing process is moved.
    class BasicLimits(ct.Structure):
        _fields_ = [
            ("process_time", ct.c_longlong), ("job_time", ct.c_longlong),
            ("flags", wt.DWORD), ("min_ws", ct.c_size_t), ("max_ws", ct.c_size_t),
            ("active", wt.DWORD), ("affinity", ct.c_size_t),
            ("priority", wt.DWORD), ("scheduling", wt.DWORD),
        ]

    class ExtendedLimits(ct.Structure):
        _fields_ = [("basic", BasicLimits), ("io", ct.c_ulonglong * 6),
                    ("memory", ct.c_size_t * 4)]

    kernel = ct.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.argtypes = [wt.LPVOID, wt.LPCWSTR]
    kernel.CreateJobObjectW.restype = wt.HANDLE
    kernel.SetInformationJobObject.argtypes = [wt.HANDLE, ct.c_int, wt.LPVOID, wt.DWORD]
    kernel.AssignProcessToJobObject.argtypes = [wt.HANDLE, wt.HANDLE]
    kernel.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
    kernel.CloseHandle.argtypes = [wt.HANDLE]
    current = wt.HANDLE(-1)
    if not kernel.SetPriorityClass(current, subprocess.BELOW_NORMAL_PRIORITY_CLASS):
        raise Unavailable("priority_unavailable")
    job = kernel.CreateJobObjectW(None, None)  # non-inheritable and unnamed
    if not job:
        raise Unavailable("job_unavailable")
    limits = ExtendedLimits()
    limits.basic.flags = 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if not (kernel.SetInformationJobObject(job, 9, ct.byref(limits), ct.sizeof(limits))
            and kernel.AssignProcessToJobObject(job, current)):
        kernel.CloseHandle(job)
        raise Unavailable("job_assignment_failed")
    # Keep this sole raw handle open until process exit, including abrupt SSH termination.


def _local_file(path: Path, suffix: str) -> Path:
    if str(path).startswith(("//", "\\\\")) or path.suffix.lower() != suffix:
        raise Unavailable("local_file_required")
    if os.name == "nt":
        import ctypes
        # Check mapped network drives before resolving the path, then check
        # the resolved target as well (the snapshot can contain junctions).
        for candidate in (path.absolute, path.resolve):
            if ctypes.windll.kernel32.GetDriveTypeW(candidate().anchor) not in (2, 3, 6):
                raise Unavailable("local_drive_required")
    if not path.is_file():
        raise Unavailable("local_file_missing")
    if suffix == ".gguf":
        with path.open("rb") as stream:
            if stream.read(4) != b"GGUF":
                raise Unavailable("invalid_gguf")
    return path.resolve()


def _free_mib(minimum: int) -> int:
    try:
        value = subprocess.check_output(
            ["nvidia-smi", "--id=0", "--query-gpu=memory.free", "--format=csv,noheader,nounits"],
            stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10,
        )
        free = int(value.strip())
    except (subprocess.SubprocessError, OSError, ValueError):
        raise Unavailable("gpu_probe_failed") from None
    if free < minimum:
        raise Unavailable("cuda_busy")
    return free


def _port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind((HOST, 0))
        return sock.getsockname()[1]


def _offline_env() -> dict[str, str]:
    # Do not inherit provider credentials, proxy settings or LLAMA_ARG_* overrides.
    safe = {"PATH", "SYSTEMROOT", "SYSTEMDRIVE", "WINDIR", "USERPROFILE", "LOCALAPPDATA",
            "APPDATA", "TMP", "TEMP", "CUDA_PATH", "NUMBER_OF_PROCESSORS", "COMSPEC"}
    env = {k: v for k, v in os.environ.items() if k.upper() in safe}
    env.update(CUDA_VISIBLE_DEVICES="0", HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1")
    return env


def _request(port: int, key: str, payload: dict | None = None):
    # No URL parsing, redirects, environment proxies, or remote image fetches.
    conn = http.client.HTTPConnection(HOST, port, timeout=120 if payload else 2)
    try:
        headers = {"Authorization": "Bearer " + key, "Content-Type": "application/json"}
        if payload is None:
            conn.request("GET", "/health", headers=headers)
        else:
            conn.request("POST", "/v1/chat/completions", body=json.dumps(payload).encode(),
                         headers=headers)
        response = conn.getresponse()
        if response.status != 200:
            if payload is None and response.status == 503:
                return False
            raise Unavailable("server_http_%d" % response.status)
        data = json.loads(response.read(65536))
        if payload is None:
            return data.get("status") == "ok"
        content = data["choices"][0]["message"]["content"]
        if not isinstance(content, str) or not content.strip():
            raise Unavailable("empty_completion")
        return content
    finally:
        conn.close()


@contextmanager
def _server(exe: Path, model: Path, projector: Path):
    port, key = _port(), secrets.token_hex(32)
    with tempfile.TemporaryDirectory(prefix="book-vl-") as tmp:
        key_path = Path(tmp) / "access"
        key_path.write_text(key, encoding="ascii")
        cmd = [
            str(exe), "--model", str(model), "--mmproj", str(projector),
            "--host", HOST, "--port", str(port), "--api-key-file", str(key_path),
            "--ctx-size", "4096", "--parallel", "1", "--n-gpu-layers", "999",
            "--offline", "--no-webui",
        ]
        child = subprocess.Popen(
            cmd, cwd=exe.parent, env=_offline_env(), close_fds=True,
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            creationflags=subprocess.BELOW_NORMAL_PRIORITY_CLASS | subprocess.CREATE_NO_WINDOW,
        )
        try:
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline:
                if child.poll() is not None:
                    raise Unavailable("server_exit_%d" % child.returncode)
                try:
                    if _request(port, key):
                        break
                except OSError:
                    pass  # listener not bound yet
                time.sleep(0.5)
            else:
                raise Unavailable("server_start_timeout")
            key_path.unlink()
            yield child, port, key
        finally:
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait(timeout=5)


def _payload(request: dict) -> dict:
    prompt, jpeg = request.get("prompt"), request.get("jpeg")
    if not isinstance(prompt, str) or not prompt.strip() or len(prompt) > 8000:
        raise ValueError()
    if not isinstance(jpeg, str) or not base64.b64decode(jpeg, validate=True).startswith(b"\xff\xd8\xff"):
        raise ValueError()
    return {
        "model": MODEL, "temperature": 0, "max_tokens": 320, "stream": False,
        "messages": [{"role": "user", "content": [
            {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + jpeg}},
            {"type": "text", "text": prompt},
        ]}],
    }


def _emit(out, data: dict) -> None:
    print(json.dumps(data, ensure_ascii=True, separators=(",", ":")), file=out, flush=True)


def _next_line(source) -> bytes:
    # A Windows stdin pipe is not selectable. Wait only while reading the
    # next request, never during model startup, inference or reply delivery.
    result = Future()

    def read() -> None:
        try:
            result.set_result(source.readline(MAX_LINE + 1))
        except Exception as exc:
            result.set_exception(exc)

    Thread(target=read, name="book-vl-stdin", daemon=True).start()
    done, _ = wait((result,), timeout=IDLE_SECONDS)
    # Treat an idle pipe like EOF so _server's normal cleanup runs first.
    return result.result() if done else b""


def _serve(args, source, out) -> int:
    request_id = None
    try:
        _contain_worker()
        exe = _local_file(args.server, ".exe")
        model = _local_file(args.model, ".gguf")
        projector = _local_file(args.mmproj, ".gguf")
        baseline = _free_mib(START_FREE)
        with _server(exe, model, projector) as (child, port, key):
            ready = _free_mib(TURN_FREE)
            _emit(out, {"ready": True, "model": MODEL, "free_mib": ready})
            while True:
                request_id = None
                line = _next_line(source)
                if not line:
                    return 0
                if len(line) > MAX_LINE:
                    raise Unavailable("frame_too_large")
                try:
                    request = json.loads(line)
                    rid = request.get("id") if isinstance(request, dict) else None
                    if not isinstance(rid, str) or not 0 < len(rid) <= 256:
                        raise ValueError()
                    request_id = rid
                    payload = _payload(request)
                except (ValueError, RecursionError):
                    _emit(out, {"id": request_id, "error": "invalid_frame"})
                    continue
                if child.poll() is not None:
                    raise Unavailable("server_unavailable")
                before = _free_mib(TURN_FREE)
                start = time.monotonic()
                try:
                    text = _request(port, key, payload)
                except Unavailable as exc:
                    if str(exc) != "empty_completion":
                        raise
                    text = ""
                seconds = round(time.monotonic() - start, 3)
                free = _free_mib(0)
                # Sampled footprint delta, not the allocator's exact high-water mark.
                peak = max(0, baseline - min(ready, before, free))
                _emit(out, {"id": request_id, "text": text, "seconds": seconds,
                            "peak_mib": peak, "free_mib": free})
                if free < TURN_FREE:
                    return 2
    except (BrokenPipeError, KeyboardInterrupt):
        return 1
    except Exception as exc:
        code = str(exc) if isinstance(exc, Unavailable) else type(exc).__name__
        try:
            _emit(out, {"id": request_id, "error": code})
        except OSError:
            pass
        return 2


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("--model", "--mmproj", "--server"):
        parser.add_argument(arg, type=Path, required=True)
    # Use a private buffered reader. On idle expiry its daemon may still be
    # blocked; interpreter shutdown must not wait for sys.stdin's buffer lock.
    args = parser.parse_args()
    source = os.fdopen(os.dup(sys.stdin.fileno()), "rb")
    return _serve(args, source, sys.stdout)


if __name__ == "__main__":
    raise SystemExit(main())

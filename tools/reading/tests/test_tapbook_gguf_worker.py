"""Exercise the process, transport and JSONL contract without a network or GPU."""
import base64
from contextlib import nullcontext
import ctypes
from ctypes import wintypes
from http.client import HTTPException
import io
import json
from pathlib import Path
import sys
import threading
import time
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import tapbook_gguf_worker as worker

KEY = "random-private-key"
JPEG = base64.b64encode(
    b"\xff\xd8\xff\xe0\x00\x02\xff\xc0\x00\x0b\x08\x00\x20\x00\x18\x01\x01\x11\x00\xff\xd9"
).decode()
PROMPT = "private-instruction"


def frame(rid, jpeg=JPEG):
    return (json.dumps({"id": rid, "jpeg": jpeg, "prompt": PROMPT}) + "\n").encode()


class WorkerTests(unittest.TestCase):
    def setUp(self):
        self.args = SimpleNamespace(server=Path("llama-server.exe"), model=Path("model.gguf"),
                                    mmproj=Path("mmproj.gguf"))

    def serve(self, source, readings, error=None):
        out = io.StringIO()
        child = MagicMock()
        child.poll.return_value = None
        with (
            patch.object(worker, "_contain_worker") as contain,
            patch.object(worker, "_local_file", side_effect=lambda path, suffix: path),
            patch.object(worker.subprocess, "check_output", side_effect=[str(n).encode() for n in readings]),
            patch.object(worker, "_server", return_value=nullcontext((child, 43210, KEY))) as server,
            patch.object(worker, "_request", side_effect=error, return_value="response") as request,
        ):
            code = worker._serve(self.args, io.BytesIO(source), out)
        contain.assert_called_once()
        for value in (KEY, PROMPT, JPEG):
            self.assertNotIn(value, out.getvalue())
        return code, [json.loads(row) for row in out.getvalue().splitlines()], server, request

    def test_single_image(self):
        code, rows, server, request = self.serve(frame("book:42"), [7900, 2500, 2250, 2111])
        self.assertEqual(code, 0)
        self.assertEqual(rows[0], {"ready": True, "model": worker.MODEL, "free_mib": 2500})
        self.assertEqual(rows[1]["id"], "book:42")
        self.assertEqual(rows[1]["text"], "response")
        self.assertEqual(rows[1]["peak_mib"], 7900 - 2111)
        server.assert_called_once()
        payload = request.call_args.args[2]
        self.assertEqual((payload["temperature"], payload["max_tokens"]), (0, 320))
        parts = payload["messages"][0]["content"]
        self.assertEqual(parts[0]["image_url"]["url"], "data:image/jpeg;base64," + JPEG)
        self.assertEqual(parts[1]["text"], PROMPT)

    def test_refuse_busy_before_launch_and_each_turn(self):
        code, rows, server, request = self.serve(frame("x"), [7899])
        self.assertEqual((code, rows), (2, [{"id": None, "error": "cuda_busy"}]))
        server.assert_not_called()
        request.assert_not_called()
        code, rows, _, request = self.serve(frame("x"), [9000, 3000, 1999])
        self.assertEqual(code, 2)
        self.assertEqual(rows[-1], {"id": "x", "error": "cuda_busy"})
        request.assert_not_called()

    def test_no_remote_inputs_or_retries(self):
        code, rows, _, request = self.serve(
            frame("bad", "http://invalid.example") + frame("first") + frame("second"),
            [10000, 3500, 3500], HTTPException(PROMPT + KEY + JPEG),
        )
        self.assertEqual(code, 2)
        self.assertEqual(rows[1], {"id": "bad", "error": "invalid_frame"})
        self.assertEqual(rows[2], {"id": "first", "error": "HTTPException"})
        request.assert_called_once()
        with self.assertRaises(worker.Unavailable):
            worker._local_file(Path("//share/remote.gguf"), ".gguf")

    def test_empty_page_preserves_id_and_continues_only_for_empty_completion(self):
        code, rows, _, request = self.serve(
            frame("a") + frame("b") + frame("c") + frame("d"),
            [9500, 3500, 3500, 3400, 3400, 3300, 3300],
            [worker.Unavailable("empty_completion"), "next", worker.Unavailable("server_http_503")],
        )
        self.assertEqual(code, 2)
        self.assertEqual([(r["id"], r["text"]) for r in rows[1:3]], [("a", ""), ("b", "next")])
        self.assertEqual(rows[3:], [{"id": "c", "error": "server_http_503"}])
        self.assertEqual(request.call_count, 3)

    def test_idle_pipe_exits_and_reaps_child_before_stdin_closes(self):
        self.assertTrue(300 <= worker.IDLE_SECONDS <= 600)
        source, out = MagicMock(), io.StringIO()
        release = threading.Event()
        source.readline.side_effect = lambda _: release.wait(timeout=3) and b""
        with (
            patch.object(worker, "_contain_worker"),
            patch.object(worker, "_local_file", side_effect=lambda path, suffix: path),
            patch.object(worker, "_free_mib", return_value=9200),
            patch.object(worker, "_port", return_value=45671),
            patch.object(worker, "_request", return_value=True),
            patch.object(worker, "IDLE_SECONDS", 0.05),
            patch.object(worker.subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0x4000, create=True),
            patch.object(worker.subprocess, "CREATE_NO_WINDOW", 0x08000000, create=True),
            patch.object(worker.subprocess, "Popen") as popen,
        ):
            popen.return_value.poll.return_value = None
            start = time.monotonic()
            try:
                self.assertEqual(worker._serve(self.args, source, out), 0)
                self.assertLess(time.monotonic() - start, 2)
                self.assertTrue(json.loads(out.getvalue())["ready"])
                popen.return_value.terminate.assert_called_once()
                popen.return_value.wait.assert_called_once()
            finally:
                release.set()

    def test_idle_deadline_does_not_include_generation_time(self):
        def slow_response(*args):
            time.sleep(0.1)
            return "complete"

        with patch.object(worker, "IDLE_SECONDS", 0.05):
            code, rows, _, request = self.serve(
                frame("a") + frame("b"), [9000, 4000, 4000, 3000, 3000, 2700], slow_response,
            )
        self.assertEqual(code, 0)
        self.assertEqual(request.call_count, 2)
        self.assertEqual([r["text"] for r in rows[1:]], ["complete", "complete"])

    def test_loopback_only_no_redirect_following(self):
        with patch.object(worker.http.client, "HTTPConnection") as http:
            client = http.return_value
            client.getresponse.return_value.status = 302
            with self.assertRaises(worker.Unavailable):
                worker._request(41002, KEY, {"prompt": PROMPT})
            http.assert_called_once_with("127.0.0.1", 41002, timeout=120)
            client.request.assert_called_once()
            self.assertEqual(client.request.call_args.args, ("POST", "/v1/chat/completions"))
            self.assertEqual(client.request.call_args.kwargs["headers"]["Authorization"], "Bearer " + KEY)
            client.close.assert_called_once()

    def test_launch_with_private_key_file_and_cleanup_on_interruption(self):
        with (
            patch.object(worker, "_port", return_value=45671),
            patch.object(worker, "_request", return_value=True),
            patch.object(worker.subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0x4000, create=True),
            patch.object(worker.subprocess, "CREATE_NO_WINDOW", 0x08000000, create=True),
            patch.object(worker.subprocess, "Popen") as popen,
            patch.dict(worker.os.environ, {"HTTP_PROXY": "http://invalid", "LLAMA_ARG_HOST": "0.0.0.0"}),
        ):
            popen.return_value.poll.return_value = None
            with self.assertRaises(KeyboardInterrupt):
                with worker._server(self.args.server, self.args.model, self.args.mmproj) as (_, port, key):
                    self.assertEqual(port, 45671)
                    cmd = popen.call_args.args[0]
                    self.assertEqual(cmd[cmd.index("--host") + 1], "127.0.0.1")
                    self.assertEqual(cmd[cmd.index("--parallel") + 1], "1")
                    self.assertEqual(cmd[cmd.index("--ctx-size") + 1], "4096")
                    self.assertIn("--offline", cmd)
                    self.assertNotIn(key, str(popen.call_args))
                    self.assertFalse(Path(cmd[cmd.index("--api-key-file") + 1]).exists())
                    env = popen.call_args.kwargs["env"]
                    self.assertFalse({"LLAMA_ARG_HOST", "HTTP_PROXY"}.intersection(env))
                    raise KeyboardInterrupt()
            popen.return_value.terminate.assert_called_once()
            popen.return_value.wait.assert_called_once()

    def test_windows_job_is_kill_on_close_for_this_worker(self):
        kernel = MagicMock()
        kernel.CreateJobObjectW.return_value = 1234
        with (
            patch.object(worker, "os", SimpleNamespace(name="nt")),
            patch.object(ctypes, "WinDLL", return_value=kernel, create=True),
            patch.object(worker.subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0x4000, create=True),
        ):
            worker._contain_worker()
            job, info, ptr, _ = kernel.SetInformationJobObject.call_args.args
            self.assertEqual((job, info, ptr._obj.basic.flags), (1234, 9, 0x2000))
            job, proc = kernel.AssignProcessToJobObject.call_args.args
            self.assertEqual((job, proc.value), (1234, wintypes.HANDLE(-1).value))
            kernel.CloseHandle.assert_not_called()
            kernel.AssignProcessToJobObject.return_value = 0
            with self.assertRaises(worker.Unavailable):
                worker._contain_worker()
            kernel.CloseHandle.assert_called_once_with(1234)


if __name__ == "__main__":
    unittest.main()

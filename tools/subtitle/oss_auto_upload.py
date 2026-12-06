"""Upload local subtitle files to Aliyun OSS via the Guangzhou ECS API host.

Vendor OSS keys stay on ECS. This helper:
  1) scp local ``.srt`` files into ``/opt/acquireenglish/services/api/media/{rel}``
  2) runs ``oss_storage.put_file`` on ECS for each rel

Used by backfill / translate scripts so a finished subtitle is not left only on
the workstation.
"""

from __future__ import annotations

import json
import subprocess
import tempfile
from pathlib import Path

REMOTE_MEDIA = "/opt/acquireenglish/services/api/media"
REMOTE_PUSH = "/opt/acquireenglish/tools/subtitle/push_srt_to_oss.py"
REMOTE_API = "/opt/acquireenglish/services/api"


def _ssh(ssh_host: str, *remote_cmd: str, timeout: int = 300) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=20",
            ssh_host,
            *remote_cmd,
        ],
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def _scp(ssh_host: str, local: Path, remote: str, timeout: int = 300) -> None:
    result = subprocess.run(
        [
            "scp",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=20",
            str(local),
            f"{ssh_host}:{remote}",
        ],
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    if result.returncode != 0:
        raise RuntimeError(
            (result.stderr or result.stdout or "scp failed").strip()[:400]
        )


def ensure_remote_push_script(ssh_host: str, local_push: Path | None = None) -> None:
    """Make sure ECS has the push helper (idempotent scp)."""
    src = local_push or Path(__file__).resolve().parent / "push_srt_to_oss.py"
    if not src.is_file():
        return
    _ssh(ssh_host, f"mkdir -p {REMOTE_MEDIA} $(dirname {REMOTE_PUSH})")
    _scp(ssh_host, src, REMOTE_PUSH)


def upload_srt_pairs(
    pairs: list[tuple[Path, str]],
    *,
    ssh_host: str = "acquireenglish",
) -> tuple[int, int, list[str]]:
    """Upload ``(local_srt, oss_rel)`` pairs. Returns (ok, fail, errors)."""
    ready: list[tuple[Path, str]] = []
    for local, rel in pairs:
        rel = (rel or "").strip().lstrip("/")
        if not rel or not local.is_file() or local.stat().st_size <= 0:
            continue
        ready.append((local, rel))
    if not ready:
        return 0, 0, []

    ensure_remote_push_script(ssh_host)

    # Create remote dirs once, then scp each file next to its final media path.
    dirs = sorted({f"{REMOTE_MEDIA}/{Path(rel).parent.as_posix()}" for _, rel in ready})
    mkdir_cmd = "mkdir -p " + " ".join(f"'{d}'" for d in dirs)
    mk = _ssh(ssh_host, mkdir_cmd)
    if mk.returncode != 0:
        raise RuntimeError((mk.stderr or mk.stdout or "mkdir failed").strip()[:400])

    for local, rel in ready:
        remote_path = f"{REMOTE_MEDIA}/{rel}"
        _scp(ssh_host, local, remote_path)

    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as fh:
        for _, rel in ready:
            fh.write(rel + "\n")
        rels_local = Path(fh.name)

    try:
        _scp(ssh_host, rels_local, "/tmp/ae_srt_auto_rels.txt")
        push = _ssh(
            ssh_host,
            f"cd {REMOTE_API} && .venv/bin/python {REMOTE_PUSH} "
            f"--mode push --rels-file /tmp/ae_srt_auto_rels.txt",
            timeout=600,
        )
    finally:
        try:
            rels_local.unlink()
        except OSError:
            pass

    if push.returncode != 0:
        err = (push.stderr or push.stdout or "push failed").strip()
        return 0, len(ready), [err[:500]]

    # Parse "完成：成功 N，失败 M" if present; otherwise treat as all ok.
    ok = len(ready)
    fail = 0
    for line in (push.stdout or "").splitlines():
        if "完成：成功" in line:
            # 完成：成功 2，失败 0
            try:
                part = line.split("成功", 1)[1]
                ok = int(part.split("，", 1)[0].strip())
                fail = int(part.split("失败", 1)[1].strip())
            except (IndexError, ValueError):
                pass
            break
    errors: list[str] = []
    if fail:
        errors.append((push.stdout or "")[-400:])
    return ok, fail, errors


def upload_from_manifest_row(
    row: dict,
    *,
    ssh_host: str = "acquireenglish",
) -> tuple[int, int, list[str]]:
    pairs: list[tuple[Path, str]] = []
    for path_key, rel_key in (("en_file", "en_rel"), ("zh_file", "zh_rel")):
        src = row.get(path_key)
        rel = row.get(rel_key)
        if src and rel:
            pairs.append((Path(src), str(rel)))
    return upload_srt_pairs(pairs, ssh_host=ssh_host)


def upload_manifest(
    manifest: Path,
    *,
    ssh_host: str = "acquireenglish",
    since: str | None = None,
) -> tuple[int, int, list[str]]:
    if not manifest.is_file():
        return 0, 0, [f"missing manifest {manifest}"]
    latest: dict[str, dict] = {}
    for line in manifest.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        row = json.loads(line)
        if since and str(row.get("finished_at") or "") < since:
            continue
        latest[str(row.get("id") or "")] = row
    pairs: list[tuple[Path, str]] = []
    for row in latest.values():
        for path_key, rel_key in (("en_file", "en_rel"), ("zh_file", "zh_rel")):
            src = row.get(path_key)
            rel = row.get(rel_key)
            if src and rel:
                pairs.append((Path(src), str(rel)))
    return upload_srt_pairs(pairs, ssh_host=ssh_host)

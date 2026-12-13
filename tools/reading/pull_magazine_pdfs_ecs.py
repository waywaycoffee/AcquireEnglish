#!/usr/bin/env python3
"""Download media/reading/magazines/mg_*.pdf via ECS OSS creds into local pdf_inbox.

1) Upload a small helper to ECS
2) Pull objects with server-side OSS keys into /tmp/mag_inbox_mg
3) Tar in chunks and scp + extract into tools/tapbook/.work/magazines/pdf_inbox
"""

from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_LOCAL = ROOT / "tools" / "tapbook" / ".work" / "magazines" / "pdf_inbox"
DEFAULT_HOST = "acquireenglish"
REMOTE_SCRIPT = "/tmp/pull_mag_oss.py"

REMOTE_PY = r'''
from pathlib import Path
import os, sys, tarfile

os.chdir("/opt/acquireenglish/services/api")
for line in Path(".env").read_text(encoding="utf-8", errors="ignore").splitlines():
    if "=" in line and not line.strip().startswith("#"):
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))

cmd = sys.argv[1]
inbox = Path("/opt/acquireenglish/tmp/mag_inbox_mg")
inbox.mkdir(parents=True, exist_ok=True)

if cmd == "pull":
    import oss2
    start, end = int(sys.argv[2]), int(sys.argv[3])
    auth = oss2.AuthV4(os.environ["OSS_ACCESS_KEY_ID"], os.environ["OSS_ACCESS_KEY_SECRET"])
    ep = (os.environ.get("OSS_INTERNAL_ENDPOINT") or os.environ["OSS_ENDPOINT"]).strip()
    if not ep.startswith("http"):
        ep = "https://" + ep
    region = (os.environ.get("OSS_REGION") or "").strip()
    if not region:
        host = ep.removeprefix("https://").removeprefix("http://")
        region = host.split(".", 1)[0].removeprefix("oss-")
    bucket = oss2.Bucket(auth, ep, os.environ["OSS_BUCKET"].strip(), region=region, connect_timeout=30)
    prefix = (os.environ.get("OSS_KEY_PREFIX") or "media").rstrip("/") + "/reading/magazines/"
    ok = fail = 0
    for i in range(start, end + 1):
        name = f"mg_{i:03d}.pdf"
        dest = inbox / name
        if dest.is_file() and dest.stat().st_size > 1000:
            ok += 1
            continue
        try:
            print(f"dl {prefix}{name}", flush=True)
            bucket.get_object_to_file(prefix + name, str(dest))
            ok += 1
        except Exception as exc:  # noqa: BLE001
            fail += 1
            print(f"fail {name} {exc}", flush=True)
    names = sorted(p.name for p in inbox.glob("mg_*.pdf") if p.stat().st_size > 1000)
    print(f"READY {len(names)} ok={ok} fail={fail}", flush=True)
elif cmd == "tar":
    start, end = int(sys.argv[2]), int(sys.argv[3])
    out = Path(sys.argv[4])
    names = [f"mg_{i:03d}.pdf" for i in range(start, end + 1)]
    with tarfile.open(out, "w") as tar:
        n = 0
        for name in names:
            path = inbox / name
            if path.is_file() and path.stat().st_size > 1000:
                tar.add(path, arcname=name)
                n += 1
    print(f"TAR {out} count={n} bytes={out.stat().st_size if out.is_file() else 0}", flush=True)
else:
    raise SystemExit(f"unknown cmd {cmd}")
'''


def run(cmd: list[str], *, timeout: int | None = None) -> subprocess.CompletedProcess[str]:
    print("+", " ".join(cmd), flush=True)
    return subprocess.run(cmd, text=True, capture_output=True, timeout=timeout, check=False)


def ssh(host: str, remote: str, *, timeout: int) -> subprocess.CompletedProcess[str]:
    return run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=30",
            "-o",
            "ServerAliveInterval=15",
            host,
            remote,
        ],
        timeout=timeout,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default=DEFAULT_HOST)
    parser.add_argument("--local-dir", type=Path, default=DEFAULT_LOCAL)
    parser.add_argument("--start", type=int, default=1)
    parser.add_argument("--end", type=int, default=94)
    parser.add_argument("--chunk-size", type=int, default=15)
    args = parser.parse_args()
    local = args.local_dir.expanduser().resolve()
    local.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp) / "pull_mag_oss.py"
        script.write_text(REMOTE_PY, encoding="utf-8")
        put = run(
            ["scp", "-o", "BatchMode=yes", "-o", "ConnectTimeout=30", str(script), f"{args.host}:{REMOTE_SCRIPT}"],
            timeout=120,
        )
        if put.returncode != 0:
            print(put.stderr or put.stdout, file=sys.stderr)
            return put.returncode or 2

        remote_py = "/opt/acquireenglish/services/api/.venv/bin/python"
        pull = ssh(
            args.host,
            f"{remote_py} {REMOTE_SCRIPT} pull {args.start} {args.end}",
            timeout=7200,
        )
        sys.stdout.write(pull.stdout or "")
        if pull.stderr:
            sys.stderr.write(pull.stderr)
        if pull.returncode != 0:
            return pull.returncode or 2

        for start in range(args.start, args.end + 1, max(1, args.chunk_size)):
            end = min(args.end, start + args.chunk_size - 1)
            tar_name = f"mag_pdfs_{start:03d}_{end:03d}.tar"
            remote_tar = f"/tmp/{tar_name}"
            pack = ssh(
                args.host,
                f"{remote_py} {REMOTE_SCRIPT} tar {start} {end} {remote_tar}",
                timeout=1800,
            )
            sys.stdout.write(pack.stdout or "")
            if pack.returncode != 0:
                print(pack.stderr or "", file=sys.stderr)
                continue
            local_tar = Path(tmp) / tar_name
            get = run(
                [
                    "scp",
                    "-o",
                    "BatchMode=yes",
                    "-o",
                    "ConnectTimeout=60",
                    "-o",
                    "ServerAliveInterval=15",
                    f"{args.host}:{remote_tar}",
                    str(local_tar),
                ],
                timeout=1800,
            )
            if get.returncode != 0 or not local_tar.is_file():
                print(get.stderr or f"scp failed {remote_tar}", file=sys.stderr)
                continue
            extract = run(["tar", "-xf", str(local_tar), "-C", str(local)], timeout=600)
            if extract.returncode != 0:
                print(extract.stderr or extract.stdout, file=sys.stderr)
            else:
                print(f"extracted {tar_name} -> {local}", flush=True)
            ssh(args.host, f"rm -f {remote_tar}", timeout=60)

    count = len(list(local.glob("mg_*.pdf")))
    print(f"LOCAL_COUNT {count}", flush=True)
    return 0 if count else 1


if __name__ == "__main__":
    raise SystemExit(main())

"""Local, credential-free Python client for the private factory."""

import json
import subprocess
import sys

REMOTE = "cd /opt/acquireenglish/private-corpus-v1 && umask 077 && PYTHONPATH=/opt/acquireenglish/services/api /opt/acquireenglish/services/api/.venv/bin/python rpc.py"


def call(op, **payload):
    request = json.dumps(dict(payload, op=op), ensure_ascii=False)
    if len(request.encode()) > 65536:
        raise ValueError("一次请求请控制在 64 KiB 以内")
    p = subprocess.run(
        ["ssh", "-oBatchMode=yes", "-oConnectTimeout=12", "ecs-ts", REMOTE],
        input=request,
        capture_output=True,
        text=True,
        timeout=45,
        check=True,
    )
    obj = json.loads(p.stdout)
    if "error" in obj:
        raise ValueError(obj["error"])
    return obj["result"]


if __name__ == "__main__":
    print(json.dumps(call(**json.load(sys.stdin)), ensure_ascii=False, indent=2))

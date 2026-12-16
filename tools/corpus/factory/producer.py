"""Operator-only entry point. Use only after approving a new paid allowance."""

import json
import subprocess
import sys

from .client import REMOTE, call


def produce(senses, *, batch, max_calls):
    """Submit specific senses and synchronously process a metered batch."""
    if (
        not isinstance(senses, list)
        or not senses
        or type(max_calls) != int
        or not 1 <= max_calls <= 6 * len(set(senses))
    ):
        raise ValueError("请指定义项及本批模型调用上限")
    tasks = call("generate", senses=senses)
    ids = [
        t["id"]
        for t in tasks
        if t["status"] in {"queued", "audit", "rewrite", "deferred"}
    ]
    if not ids:
        return {"requests": 0, "tasks": tasks}
    request = {"batch": batch, "jobs": ids, "max_calls": min(max_calls, 6 * len(ids))}
    p = subprocess.run(
        [
            "ssh",
            "-oBatchMode=yes",
            "-oConnectTimeout=12",
            "ecs-ts",
            REMOTE.removesuffix("rpc.py") + "worker.py",
        ],
        input=json.dumps(request),
        capture_output=True,
        text=True,
        check=True,
    )
    return json.loads(p.stdout)


if __name__ == "__main__":
    if sys.argv[1:] != ["--paid-batch"]:
        raise SystemExit("必须显式授权批次和限额")
    print(json.dumps(produce(**json.load(sys.stdin)), ensure_ascii=False))

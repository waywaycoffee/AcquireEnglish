"""Run a local Ollama model against the private factory via SSH, without cloud fallback."""
import argparse
import http.client
import ipaddress
import json
import re
import subprocess
import sys
import uuid

from .client import REMOTE, call


class Ollama:
    def __init__(self, host, model, port=11434):
        ip = ipaddress.IPv4Address(host)
        if not any(ip in ipaddress.ip_network(net) for net in (
            "127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10"
        )):
            raise ValueError("仅支持本机、局域网或 Tailscale IPv4")
        if not re.fullmatch(r"[a-zA-Z0-9_./:-]+", model) or "cloud" in model.lower():
            raise ValueError("需要本地模型")
        self.host, self.port, self.model = str(ip), port, model

    def api(self, route, body=None):
        conn = http.client.HTTPConnection(self.host, self.port, timeout=480 if body else 10)
        try:
            conn.request("POST" if body else "GET", "/api/" + route,
                         json.dumps(body) if body else None, {"Content-Type":"application/json"})
            response = conn.getresponse()
            if response.status != 200:
                raise ConnectionError(f"Ollama {route} HTTP {response.status}")
            return json.loads(response.read(2**20))
        finally:
            conn.close()

    def check(self):
        names = [row["name"] for row in self.api("tags")["models"]
                 if not row.get("remote_model") and not row.get("remote_host")]
        if self.model not in names:
            raise ValueError(f"模型未安装，可用模型 {names}")
        info = self.api("show", {"model":self.model})
        if info.get("remote_model") or info.get("remote_host"):
            raise ValueError("拒绝云模型")
        probe = self.ask('Return only JSON {"ok":true}', {})
        if probe.get("ok") is not True:
            raise ValueError("模型 JSON 探测失败")
        return self.vram()

    def vram(self):
        for row in self.api("ps")["models"]:
            if row["name"] == self.model and row.get("size_vram", 0) > 0:
                return row["size_vram"]
        raise RuntimeError("未检测到模型占用显存，停止任务")

    def ask(self, prompt, data, *, schema="json"):
        result = self.api("chat", dict(
            model=self.model, stream=False, think=False, format=schema,
            options=dict(num_ctx=8192, num_predict=3072, temperature=0.1 if "lesson" in data else 0.35),
            messages=[dict(role="system",content=prompt),
                      dict(role="user",content=json.dumps(data,ensure_ascii=False))]))
        if result.get("done_reason") == "length" or result.get("remote_host"):
            raise ValueError("推理异常")
        obj = json.loads(result["message"]["content"])
        if not isinstance(obj, dict):
            raise ValueError("需要 JSON 对象")
        return obj


def exchange(proc, request, model):
    def send(obj):
        print(json.dumps(obj, ensure_ascii=False), file=proc.stdin, flush=True)

    send(request)
    for n in range(request["max_calls"] + 1):
        msg = json.loads(proc.stdout.readline(131072))
        if "result" in msg:
            return msg["result"]
        if n >= request["max_calls"]:
            raise RuntimeError("超出本地调用上限")
        try:
            result = model.ask(msg["prompt"],msg["data"])
            model.vram()
        except Exception:
            send(None)
            proc.stdout.readline(131072)
            raise
        send(result)
        print(f"本地推理完成 {n+1} 次", file=sys.stderr)


def produce(model, senses, max_calls):
    if type(max_calls) is not int or not 1 <= max_calls <= 600:
        raise ValueError("请指定本地请求上限 1–600")
    print("模型显存占用", model.check(), "bytes", file=sys.stderr)
    tasks = call("generate", senses=senses)
    jobs = [t["id"] for t in tasks if t["status"] in {"queued","audit","rewrite","deferred"}]
    if not jobs:
        return {"requests":0, "tasks":tasks}
    request = dict(batch="gpu-"+uuid.uuid4().hex, jobs=jobs, max_calls=min(max_calls, 6*len(jobs)))
    cmd = ["ssh","-T","-oBatchMode=yes","-oConnectTimeout=12","ecs-ts",
           REMOTE.removesuffix("rpc.py")+"gpu_worker.py"]
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as proc:
        return exchange(proc, request, model)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=11434)
    parser.add_argument("--model", required=True)
    parser.add_argument("--max-calls", type=int, default=6)
    parser.add_argument("senses", nargs="*")
    args = parser.parse_args()
    backend = Ollama(args.host, args.model, args.port)
    print(produce(backend,args.senses,args.max_calls) if args.senses else backend.check())

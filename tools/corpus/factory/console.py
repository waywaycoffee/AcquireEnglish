"""Local console and loopback JSON API. Keys stay in the server-side operator environment."""

import json
import secrets
import subprocess
import sys
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

if __package__:
    from .client import call
else:
    from client import call


def page(data=None):
    template = Path(__file__).with_name("console.html").read_text(encoding="utf8")
    return template.replace(
        "/*SNAPSHOT*/null", json.dumps(data, ensure_ascii=False).replace("<", r"\u003c")
    )


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, data, mime="application/json"):
        body = (
            data if isinstance(data, str) else json.dumps(data, ensure_ascii=False)
        ).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'none'; connect-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'",
        )
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path != "/" or self.headers.get("Host") != self.server.host:
            return self.reply(404, {})
        self.reply(200, page(), "text/html")

    def do_POST(self):
        if (
            self.path != "/api"
            or self.headers.get("Host") != self.server.host
            or self.headers.get("Origin") not in (None, "http://" + self.server.host)
            or not secrets.compare_digest(
                self.headers.get("Authorization", "").encode(),
                ("Bearer " + self.server.token).encode(),
            )
        ):
            return self.reply(403, {"error": "请用启动器打开工作台"})
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if not 0 < n <= 65536:
                raise ValueError("请求长度异常")
            req = json.loads(self.rfile.read(n))
            if not isinstance(req, dict) or not isinstance(req.get("op"), str):
                raise ValueError("需要操作名称")  # noqa: TRY004
            self.reply(200, {"result": call(**req)})
        except ValueError as exc:
            self.reply(400, {"error": str(exc)})
        except (OSError, subprocess.SubprocessError):
            self.reply(503, {"error": "暂时无法连接 ECS，请检查专用网络及 SSH"})

    def log_message(self, *args):
        pass


def server():
    http = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    http.host = f"127.0.0.1:{http.server_port}"
    http.token = secrets.token_urlsafe(32)
    return http


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "snapshot":
        Path(sys.argv[2]).write_text(page(call("preview")), encoding="utf8")
    else:
        with server() as http:
            print("工作台运行中，按 Ctrl+C 关闭。", flush=True)
            webbrowser.open("http://" + http.host + "/#" + http.token)
            try:
                http.serve_forever()
            except KeyboardInterrupt:
                pass

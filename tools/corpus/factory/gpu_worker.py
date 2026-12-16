"""Private SSH stdio transport. Only this operator process can open a local batch."""
import json
from pathlib import Path
import select
import sys

if __package__:
    from . import engine, worker
else:
    import engine
    import worker


def receive():
    if not select.select([sys.stdin], [], [], 600)[0]:
        raise TimeoutError()
    line = sys.stdin.readline(65537)
    if not line.endswith("\n"):
        raise EOFError()
    return json.loads(line)


def serve(path):
    request = receive()

    def ask(prompt, data):
        ask.disconnected = True
        print(engine.enc(dict(prompt=prompt, data=data)), flush=True)
        result = receive()
        if not isinstance(result, dict):
            raise ValueError("local model failed")
        ask.disconnected = False
        return result

    result = worker.start(path, request, ask=ask, local=True)
    print(engine.enc(dict(result=result)), flush=True)


if __name__ == "__main__":
    serve(Path(__file__).with_name("store.sqlite3"))

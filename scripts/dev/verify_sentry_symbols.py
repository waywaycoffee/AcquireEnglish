"""Upload missing Android debug files, verify both remote UUIDs before distribution."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import socket
import urllib.request
import urllib.parse

# On macOS a shell can still reference the prior local proxy after a network switch.
if sys.platform == "darwin":
    current = urllib.parse.urlsplit(os.getenv("https_proxy") or os.getenv("HTTPS_PROXY", ""))
    if current.hostname in ("localhost", "127.0.0.1") and current.port:
        try:
            socket.create_connection((current.hostname, current.port), timeout=1).close()
        except OSError:
            fallback = urllib.request.getproxies_macosx_sysconf().get("https")
            if fallback and urllib.parse.urlsplit(fallback).hostname in ("localhost", "127.0.0.1"):
                for key in ("https_proxy", "HTTPS_PROXY", "HTTP_PROXY", "http_proxy"):
                    os.environ[key] = fallback

os.environ.setdefault("SENTRY_ORG", "edu-aeenglish")
os.environ.setdefault("SENTRY_PROJECT", "acquire-english")
org, project = os.environ["SENTRY_ORG"], os.environ["SENTRY_PROJECT"]
folder = Path(sys.argv[1]).resolve()
dart = str(folder / "app.android-arm64.symbols")
mapping = str(folder / "mapping.txt")


def cli(*args):
    return json.loads(subprocess.check_output(["sentry", *args], text=True))


def remote():
    return {item["uuid"] for item in cli("api", f"/projects/{org}/{project}/files/dsyms/")}


obj = cli("debug-files", "check", dart, "--json")["objects"][0]
if not obj["hasDebugInfo"] or obj["arch"] != "arm64":
    sys.exit("Invalid arm64 symbols")
debug_id = obj["debugId"]
proguard = cli("debug-files", "proguard", "upload", "--no-upload", "--json", mapping)["mappings"][0]["uuid"]
existing = remote()
if debug_id not in existing:
    cli("debug-files", "upload", "--no-sources", "--wait=120", "--json", dart)
if proguard not in existing:
    cli("debug-files", "proguard", "upload", "--require-one", "--json", mapping)
for delay in (0, 3, 10, 20):
    time.sleep(delay)
    if {debug_id, proguard} <= remote():
        print(f"Verified {org}/{project} Dart={debug_id} R8={proguard}")
        break
else:
    sys.exit("Missing remote debug files")

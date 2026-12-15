"""Reserve a version on origin without switching branches or staging app code."""
import os
import re
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
COUNTER = "apps/mobile/version_code.txt"
SPEC = "apps/mobile/pubspec.yaml"
MAIN = "refs/heads/main"
LEDGER = "refs/heads/codex/android-version-counter"


def git(*args, data=None, env=None):
    return subprocess.run(
        ["git", *args], cwd=ROOT, text=True, input=data, env=env,
        stdout=subprocess.PIPE, check=True, timeout=90,
    ).stdout.strip()


def semver(value):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", value):
        raise ValueError(f"无效版本名 {value!r}")
    return tuple(map(int, value.split(".")))


def version(text):
    match = re.search(r"^version: +([^+\s]+)\+([0-9]+) *$", text, re.M)
    if not match:
        raise ValueError("pubspec.yaml 版本格式错误")
    return semver(match[1]), int(match[2])


def heads():
    return {ref: sha for sha, ref in (
        line.split() for line in git("ls-remote", "--heads", "origin", MAIN, LEDGER).splitlines()
    )}


def reserve(parent, main, name, code):
    # A private index keeps unrelated files, staged changes and signing keys out.
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(tmp) / "index"))
        git("read-tree", main, env=env)
        for path, text in [(COUNTER, f"{code}\n"), (SPEC, name)]:
            blob = git("hash-object", "-w", "--stdin", data=text)
            git("update-index", "--add", "--cacheinfo", "100644", blob, path, env=env)
        tree = git("write-tree", env=env)
    # Different machines with identical Git identities must still produce distinct commits.
    return git("commit-tree", tree, "-p", parent, "-m",
               f"Reserve Android {code} [{uuid.uuid4().hex}] [skip ci]")


def allocate(requested, device_code, device_name):
    local = (ROOT / SPEC).read_text()
    local_name, local_code = version(local)
    names = [local_name]
    codes = [local_code, int((ROOT / COUNTER).read_text()), int(device_code)]
    if device_name and device_name != "9.9.999":
        names.append(semver(device_name))
    for _ in range(6):
        refs = heads()
        main = refs[MAIN]
        parent = refs.get(LEDGER, main)
        git("fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "origin",
            *sorted(set(refs.values())))
        main_spec = git("show", f"{main}:{SPEC}") + "\n"
        for sha in set(refs.values()):
            name, code = version(git("show", f"{sha}:{SPEC}"))
            names.append(name)
            codes.extend([code, int(git("show", f"{sha}:{COUNTER}"))])
        latest = max(names)
        chosen = max(semver(requested), latest) if requested else latest
        if chosen == latest:
            chosen = (*latest[:2], latest[2] + 1)
        code = max(codes) + 1
        if code > 2100000000 or chosen >= (9, 9, 999):
            raise ValueError("版本超限，请检查计数来源")
        label = ".".join(map(str, chosen)) + f"+{code}"

        def replace(text):
            return re.sub(r"^version: .*", f"version: {label}", text, flags=re.M)

        commit = reserve(parent, main, replace(main_spec), code)
        try:
            git("push", "--quiet", "origin", f"{commit}:{LEDGER}")
        except subprocess.CalledProcessError:
            current = heads().get(LEDGER)
            if current != commit:
                if current and current != parent:
                    continue
                raise
        (ROOT / COUNTER).write_text(f"{code}\n")
        (ROOT / SPEC).write_text(replace(local))
        return label
    raise RuntimeError("其他机器持续占号，请稍后重试")


if __name__ == "__main__":
    try:
        print(allocate(*sys.argv[1:]))
    except (KeyError, OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"GitHub 版本预留失败，停止构建：{error}")

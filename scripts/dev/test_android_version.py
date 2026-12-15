"""Offline integration test with two independent checkouts and a bare origin."""
import concurrent.futures
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


def git(root, *args):
    subprocess.run(["git", *args], cwd=root, check=True, stdout=subprocess.PIPE)


class VersionTest(unittest.TestCase):
    def test_cross_machine(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            remote = root / "origin.git"
            git(root, "init", "-q", "--bare", "-b", "main", str(remote))
            clients = [root / name for name in ("a", "b")]
            for repo in clients:
                git(root, "clone", "-q", str(remote), str(repo))
                git(repo, "config", "user.name", "test")
                git(repo, "config", "user.email", "test@example.org")
                script = repo / "scripts/dev/reserve_android_version.py"
                script.parent.mkdir(parents=True, exist_ok=True)
                script.write_bytes(Path(__file__).with_name(script.name).read_bytes())
                if repo == clients[0]:
                    mobile = repo / "apps/mobile"
                    mobile.mkdir(parents=True)
                    (mobile / "version_code.txt").write_text("30\n")
                    (mobile / "pubspec.yaml").write_text("version: 0.2.9+30\n")
                    git(repo, "add", ".")
                    git(repo, "commit", "-qm", "init")
                    git(repo, "push", "-q", "origin", "main")

            def run(repo, name="0.2.1", code="31"):
                return subprocess.check_output(
                    [sys.executable, "scripts/dev/reserve_android_version.py",
                     name, code, "0.2.9"], cwd=repo, text=True,
                ).strip()

            with concurrent.futures.ThreadPoolExecutor(2) as pool:
                self.assertCountEqual(pool.map(run, clients), ["0.2.10+32", "0.2.11+33"])
            self.assertEqual(run(clients[0], "0.3.0", "40"), "0.3.0+41")
            self.assertEqual(run(clients[1]), "0.3.1+42")
            git(clients[1], "remote", "remove", "origin")
            with self.assertRaises(subprocess.CalledProcessError):
                run(clients[1])
            self.assertEqual((clients[1] / "apps/mobile/version_code.txt").read_text(), "42\n")


if __name__ == "__main__":
    unittest.main()

import subprocess
from unittest.mock import MagicMock

from scripts import guard_tapbook_batch as guard


def test_pressure_thresholds_and_missing_metrics(tmp_path):
    def check(starting=False):
        return guard.pressure(starting=starting, proc=tmp_path)
    assert check() == "metrics_unavailable"
    directory = tmp_path / "pressure"
    directory.mkdir()
    mem = tmp_path / "meminfo"
    mem.write_text("MemAvailable: 680000 kB\n")
    (directory / "memory").write_text("some avg10=0.10 total=2\n")
    (directory / "io").write_text("some avg10=96.2\nfull avg10=2.1\n")
    assert check(True) == "memory_available"
    assert check() == ""
    mem.write_text("MemAvailable: 410000 kB\n")
    assert check() == "memory_available"
    mem.write_text("MemAvailable: 980000 kB\n")
    assert check(True) == ""
    (directory / "io").write_text("full avg10=36.3\n")
    assert check() == "io_pressure"
    (directory / "memory").write_text("some avg10=4.1\n")
    assert check() == "memory_pressure"


def test_defers_before_importing_application(monkeypatch):
    monkeypatch.setattr(guard, "pressure", lambda **kwargs: "memory_available")
    launch = MagicMock()
    monkeypatch.setattr(subprocess, "Popen", launch)
    assert guard.run() == 75
    launch.assert_not_called()


def test_only_terminates_its_child_on_pressure(monkeypatch):
    check = MagicMock(side_effect=["", "io_pressure"])
    monkeypatch.setattr(guard, "pressure", check)
    launch = MagicMock()
    child = launch.return_value.__enter__.return_value
    child.wait.side_effect = [subprocess.TimeoutExpired("worker", 3), 0]
    monkeypatch.setattr(subprocess, "Popen", launch)
    assert guard.run() == 75
    child.terminate.assert_called_once()
    child.kill.assert_not_called()


def test_model_format_failure_is_not_retried(monkeypatch):
    monkeypatch.setattr(guard, "pressure", lambda **kwargs: "")
    launch = MagicMock()
    child = launch.return_value.__enter__.return_value
    child.wait.return_value = 65
    monkeypatch.setattr(subprocess, "Popen", launch)
    assert guard.run() == 65
    child.terminate.assert_not_called()

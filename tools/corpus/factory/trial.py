"""One-time operator command. Reruns never grant additional requests."""

import sys
from pathlib import Path

import engine as e

SENSES = [
    "pick_up__2.35.01",
    "pick_up__2.38.00",
    "clean_up__2.30.03",
    "get_dressed__2.29.00",
    "go_home__2.38.00",
    "sit_down__2.38.00",
    "stand_up__2.38.00",
    "take_turns__2.30.00",
    "turn_off__2.35.00",
    "wake_up__2.29.00",
]
NAME = "trial-20261216"


def start(path):
    with e.connect(path) as db:
        jobs = [e.enqueue(db, "oewn-" + key + "..") for key in SENSES]
        assert len(set(jobs)) == 10
        e.authorize(db, NAME, jobs, 30)
    e.run(path, NAME)


if __name__ == "__main__" and sys.argv[1:] == ["--confirmed-10x30"]:
    start(Path(__file__).with_name("store.sqlite3"))

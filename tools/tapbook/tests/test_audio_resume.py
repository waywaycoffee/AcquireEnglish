"""Offline regression tests for Edge narration cache recovery."""

import runpy
from pathlib import Path

import pytest


prior_entry = runpy.run_path(
    str(Path(__file__).parents[1] / "scripts" / "generate_audio.py")
)["prior_entry"]


@pytest.fixture
def cached_page(tmp_path):
    job = {"kind": "english-page", "path": "page.mp3", "cacheKey": "x", "text": "well-known"}
    (tmp_path / job["path"]).write_bytes(b"test")
    entry = {
        "cacheKey": "x",
        "bytes": 4,
        "wordTimings": [
            {"text": "well", "start": 0, "duration": 0.4},
            {"text": "known", "start": 0.5, "duration": 0.3},
        ],
    }
    return entry, lambda: prior_entry({"files": {job["path"]: entry}}, job, tmp_path)


def test_split_hyphen_is_reusable(cached_page):
    entry, resume = cached_page
    assert resume() is entry


@pytest.mark.parametrize("bad", [None, {}, [], [None], [{"text": "well-known"}]])
def test_damaged_timing_metadata_is_a_cache_miss(cached_page, bad):
    entry, resume = cached_page
    entry["wordTimings"] = bad
    assert resume() is None


@pytest.mark.parametrize("duration", [0, -1, float("nan"), float("inf"), "one"])
def test_invalid_duration_needs_regeneration(cached_page, duration):
    entry, resume = cached_page
    entry["wordTimings"][0]["duration"] = duration
    assert resume() is None


def test_reversed_timeline_needs_regeneration(cached_page):
    entry, resume = cached_page
    entry["wordTimings"][0]["start"] = 1
    assert resume() is None


def test_truncated_file_needs_regeneration(cached_page):
    entry, resume = cached_page
    entry["bytes"] += 1
    assert resume() is None

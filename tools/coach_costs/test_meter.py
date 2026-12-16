from __future__ import annotations

import asyncio
import io
import os
import tempfile
import sys
import unittest
from datetime import datetime
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.coach_costs.coach_costs import reconcile
import digital_human_usage as costs
from tools.digital_human_coach.agent.realtime_usage import RealtimeUsage

MODEL = "qwen3.8-omni-flash-realtime"
USAGE = dict(
    input_tokens=200, output_tokens=100, total_tokens=300,
    input_tokens_details={"text_tokens": 50, "audio_tokens": 100, "image_tokens": 50},
    output_tokens_details={"text_tokens": 60, "audio_tokens": 40},
)
ARG = dict(source="realtime", provider="dashscope", model=MODEL, usage=USAGE)


class Meter(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.db = Path(temp.name) / "counter.sqlite3"
        env = patch.dict(os.environ, AE_COACH_COST_DB=str(self.db), AE_COACH_HOLIDAYS="",
                         AE_COACH_COST_REGION="cn-beijing")
        env.start()
        self.addCleanup(env.stop)

    def test_prices_each_modality_once_including_output_text(self):
        row = costs.receipt(**ARG)
        self.assertEqual(row["price_nano"], 1500000)
        self.assertEqual(row["status"], "priced")
        self.assertEqual(costs.receipt(**ARG, region="ap-southeast-1")["price_nano"], 1697480)

    def test_unknown_or_missing_is_not_free(self):
        for changes, status in [
            ({"model": "unknown-model"}, "unknown_model"),
            ({"region": "unpriced"}, "unknown_model"),
            ({"usage": {"input_tokens": 30}}, "incomplete"),
            ({"usage": {**USAGE, "output_tokens": 4}}, "incomplete"),
            ({"usage": None}, "missing_usage"),
            ({"usage": {"input_tokens": 0, "output_tokens": 0}}, "priced"),
        ]:
            with self.subTest(status=status):
                row = costs.receipt(**{**ARG, **changes})
                self.assertEqual(row["status"], status)
                self.assertEqual(row["price_nano"], 0 if status == "priced" else None)

    def test_cache_hits_are_a_subset_and_peak_is_china_time(self):
        request = dict(provider="deepseek", model="deepseek-flash", source="reading",
                       usage={"prompt_tokens": 30, "prompt_cache_hit_tokens": 8, "completion_tokens": 4})
        def at(h):
            return costs.receipt(**request, now=datetime(2026, 12, 16, h, 0, tzinfo=costs.CHINA))
        self.assertEqual(at(9)["price_nano"], 76320)
        self.assertEqual(at(12)["price_nano"], 38160)
        self.assertEqual(at(14)["price_nano"], 76320)
        with patch.dict(os.environ, AE_COACH_HOLIDAYS="2026-12-16"):
            self.assertEqual(at(14)["price_nano"], 38160)
        request["usage"]["prompt_cache_miss_tokens"] = 30
        self.assertIsNone(at(9)["price_nano"])

    def test_seconds_and_characters_are_not_tokens(self):
        char = costs.receipt(provider="dashscope", model="qwen-audio-3.1-tts-plus", source="oral",
                             units=50, unit="characters", kind="tts")
        self.assertIsNone(char["input_tokens"])
        self.assertEqual(char["price_nano"], 7000000)
        audio = costs.receipt(provider="dashscope", model="qwen3-asr-flash", source="reading",
                              unit="seconds", units=1.25, kind="asr", measured=False)
        self.assertEqual(audio["price_nano"], 275000)
        self.assertEqual(audio["measured"], 0)

    def test_parallel_retry_and_sanitizing(self):
        async def submit():
            await asyncio.gather(*(costs.record_usage_async(**{
                **ARG, "usage": {**USAGE, "text": "SECRET-child"},
                "request_id": "SECRET-id" + str(n % 4), "session_id": "SECRET-room",
                "teacher": "SECRET-child",
            }) for n in range(24)))
        asyncio.run(submit())
        rows, bills = costs.read_period(*costs.period())
        self.assertEqual(len(rows), 4)
        self.assertFalse(bills)
        self.assertEqual(len({r["session"] for r in rows}), 1)
        self.assertNotIn(b"SECRET", self.db.read_bytes())
        total = costs.overview(*costs.period())["models"][0]
        self.assertEqual(total["input_tokens"], 800)
        self.assertEqual(total["price_cny"], .006)
        with self.assertRaises(OverflowError):
            costs.read_period(*costs.period(), limit=3)

    def test_realtime_barge_in_delayed_old_audio_and_no_transcript(self):
        async def run():
            times = iter((1., 2., 2.375))
            meter = RealtimeUsage(MODEL, "cn-beijing", clock=lambda: next(times))
            for kind, data in [
                ("input_audio_buffer.speech_stopped", {}),
                ("response.created", {"response": {"id": "old"}}),
                ("input_audio_buffer.speech_started", {}),
                ("input_audio_buffer.speech_stopped", {}),
                ("response.created", {"response": {"id": "new"}}),
                ("response.audio.delta", {"response_id": "old", "delta": "x"}),
                ("response.done", {"response": {"id": "old", "status": "cancelled", "usage": USAGE}}),
                ("response.audio.delta", {"response_id": "new", "delta": "x"}),
                ("response.done", {"response": {"id": "new"}}),
            ]:
                meter.observe({"type": kind, **data}, "mia")
            await meter.close()
        asyncio.run(run())
        rows, _ = costs.read_period(*costs.period())
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[0]["session"], rows[1]["session"])
        old, new = sorted(rows, key=lambda r: -r["cancelled"])
        self.assertEqual(old["price_cny"], .0015)
        self.assertIsNone(old["first_audio_ms"])
        self.assertEqual(new["first_audio_ms"], 375)
        self.assertEqual(new["status"], "missing_usage")

    def test_bill_reconciliation_is_explicit_and_atomic(self):
        def load(rows, replace=False):
            return reconcile(self.db, io.StringIO("day,provider,model,paid_cny\n" + rows), replace=replace)
        good = "2026-12-16,dashscope,qwen-max,0.012345\n"
        load(good)
        load(good)
        with self.assertRaises(ValueError):
            load("2026-12-15,dashscope,qwen-max,1\n" + good.replace("0.012345", "20"))
        with self.assertRaises(ValueError):
            load(good + good)
        self.assertEqual(costs.read_period("2026-12-15", "2026-12-16")[1], [
            dict(day="2026-12-16", provider="dashscope", model="qwen-max", paid_cny=.012345)
        ])
        load(good.replace("0.012345", "0"), replace=True)
        self.assertEqual(costs.overview("2026-12-16", "2026-12-16")["paid_cny"], 0)

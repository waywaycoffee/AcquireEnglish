import base64
import hashlib
import json
import re
import unittest
from decimal import Decimal

if __package__:
    from .report import render_html
else:
    from report import render_html


def embedded(html):
    match = re.search(r'<script type="application/json" id="data">(.*?)</script>', html, re.S)
    return json.loads(match.group(1))


class ReportTests(unittest.TestCase):
    def test_empty_report_is_offline_and_unpriced(self):
        page = render_html([], [])
        self.assertEqual(embedded(page), {"rows": [], "bills": []})
        self.assertIn("暂无记录", page)
        self.assertIn('<strong id="estimate">—</strong>', page)
        self.assertIn("default-src 'none'", page)
        self.assertNotRegex(page, r'https?://|<script\s+src=|\bfetch\(|\.innerHTML\b')
        script = re.search(r"<script>(.*?)</script>", page, re.S).group(1)
        digest = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
        self.assertIn(f"script-src 'sha256-{digest}'", page)

    def test_only_expected_columns_and_no_script_breakout(self):
        marker = '</ScRiPt><script>alert("泄露")</script>&\u2028\u2029'
        secret = "never-include-transcripts-or-identifiers"
        page = render_html(
            [dict(day="2026-12-01", teacher=marker, transcript=secret, api_key=secret,
                  paid_cny=99, response=secret, user_id=secret)],
            [dict(day="2026-12-01", model=marker, session=secret, teacher=secret, paid_cny=3)],
        )
        self.assertNotIn(secret, page)
        self.assertNotIn(marker, page)
        self.assertEqual(page.lower().count("</script>"), 2)
        data = embedded(page)
        self.assertEqual(data["rows"][0]["teacher"], marker)
        self.assertNotIn("paid_cny", data["rows"][0])
        self.assertEqual(data["bills"][0], {"day": "2026-12-01", "model": marker, "paid_cny": 3})

    def test_unknown_and_invalid_prices_remain_distinct_from_zero(self):
        values = [None, float("nan"), float("inf"), True, 0, Decimal("0.000000001")]
        page = render_html([{"price_cny": x} for x in values], [{"paid_cny": 0}])
        data = embedded(page)
        self.assertEqual([x.get("price_cny") for x in data["rows"]], [None] * 4 + [0, 1e-9])
        self.assertEqual(data["bills"][0]["paid_cny"], 0)

    def test_usage_dimensions_round_trip_without_joining_bill_amounts(self):
        event = dict(
            day="2026-12-16", time="21:10:12", source="realtime", kind="realtime",
            provider="bailian", model="omni", teacher="Mia", session="7cb2da31",
            input_tokens=90, output_tokens=50, input_audio_tokens=30, output_audio_tokens=40,
            cached_tokens=20, units=2.5, unit="seconds", price_cny=.002, status="priced",
            cancelled=1, first_audio_ms=178,
        )
        bill = dict(day="2026-12-16", provider="bailian", model="omni", paid_cny=.05)
        page = render_html([event], [bill])
        self.assertEqual(embedded(page), {"rows": [event], "bills": [bill]})
        for mode in ("match", "day", "model", "session", "events"):
            self.assertIn(f'data-mode="{mode}"', page)


if __name__ == "__main__":
    unittest.main()

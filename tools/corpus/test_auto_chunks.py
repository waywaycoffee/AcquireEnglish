import subprocess
import unittest

from .auto_chunks import CHECK, produce, quality

SEED = dict(phrase="go for", senses={"s1": "make an attempt"}, hint="努力争取")
CARD = dict(sense="s1", gloss="争取", scene="校园", cefr="B1",
            setup="We have trained hard.", line="Let's [go for] gold!",
            question="What prize will you go for?")
PASS = dict(meaning=95, natural=94, useful=90, pedagogy=93, safe=True, issues=[])


class PipelineTests(unittest.TestCase):
    def test_fail_closed(self):
        for bad in [dict(safe=1), dict(issues=["需改写"]), dict(natural=89),
                    dict(meaning=True), dict(useful=101), dict(pedagogy=None)]:
            self.assertFalse(quality({**PASS, **bad}))

    def test_rework(self):
        calls = iter([dict(CARD, line="Go for gold!"), CARD, dict(PASS, issues=["歧义"]), CARD, PASS])
        def ask(prompt, data):
            if prompt == CHECK:
                self.assertNotIn("line", data["card"])
                self.assertNotIn("feedback", data)
            return next(calls)
        r = produce(SEED, ask)
        self.assertEqual(r["status"], "candidate")
        self.assertEqual(len(r["attempts"]), 3)
        self.assertNotIn("approved", r["card"])
        self.assertEqual(r["card"]["example"], "Let's go for gold!")

    def test_invalid_sense_cannot_escape(self):
        r = produce(SEED, lambda *_: dict(CARD, sense="fake"))
        self.assertEqual(r["status"], "exception")
        self.assertEqual(len(r["attempts"]), 3)

    def test_network_deferred(self):
        def offline(*args):
            raise subprocess.TimeoutExpired("ssh", 1)
        self.assertEqual(produce(SEED, offline)["status"], "deferred")

    def test_borderline_requires_independent_pass(self):
        borderline = dict(PASS, pedagogy=88)
        calls = iter([CARD, borderline, PASS])
        r = produce(SEED, lambda *_: next(calls))
        self.assertEqual(r["status"], "candidate")
        self.assertIn("second", r["attempts"][0])
        calls = iter([CARD, borderline, borderline] * 3)
        self.assertEqual(produce(SEED, lambda *_: next(calls))["status"], "exception")

    def test_sampling_keeps_failures_blocked_and_escapes_html(self):
        from .auto_chunks import exception_sample, review_page
        failed = produce(SEED, lambda *_: dict(CARD, sense="<script>"))
        failed["seed"] = dict(SEED, phrase="<script>")
        sample = exception_sample([failed, failed])
        self.assertEqual(len(sample), 1)
        self.assertIn("同类 2 条", sample[0]["reason"])
        self.assertNotIn("<script>", review_page(sample))
        self.assertEqual(failed["status"], "exception")

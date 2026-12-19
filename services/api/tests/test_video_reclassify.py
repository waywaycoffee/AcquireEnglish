"""精准分类入库规则的回归测试（纯函数，不联网、不依赖 httpx/pytest）。

运行：
  python3 services/api/tests/test_video_reclassify.py
"""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
RC_PATH = REPO / "tools" / "video" / "reclassify_catalog.py"
MEAS_PATH = REPO / "tools" / "video" / "measure_catalog_subs.py"


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


rc = _load("reclassify_catalog_test", RC_PATH)
ms = _load("measure_catalog_subs_test", MEAS_PATH)


def _metric(**kw):
    base = {
        "ok": True, "coverage": 0.9, "score": 0.9, "words_per_min": 120,
        "avg_words_per_cue": 4, "type_count": 80, "word_count": 200,
        "function_rate": 0.35, "top_tokens": [], "level": "A2", "a0": False,
        "question_cue_rate": 0.0,
    }
    base.update(kw)
    return base


def _item(title, author="x", level="A2", topic_tags=None, skill="oral_scene", **kw):
    it = {
        "id": kw.pop("id", "t"), "title": title, "author": author, "level": level,
        "topic_tags": topic_tags or ["daily_life"], "skill_tag": skill,
    }
    it.update(kw)
    return it


def test_topic_regressions():
    """历史错标案例（title → 期望 topic_tags）。"""
    cases = [
        ("情景英语口语：机场退税 Airport Tax Refund", ["travel"]),
        ("【老友记中级跟读】Shadowing English Firends#1", ["film"]),
        ("恐怖游戏《The Guidelines : Hotel Napoli》直播实况全流程", ["gaming"]),
        ("《我的世界》英语课 #14：修建铁轨（地道慢速英语）", ["gaming"]),
        ("Zelda Breath of the Wild - All Cutscenes The Movie", ["gaming"]),
        ("SSS Alphabet Song", ["campus"]),
        ("【中英双语字幕】BBC官方音标教程", ["campus"]),
        ("【EnglishPod】英语口语听力阅读学习视频（365期全）", ["daily_life"]),
        ("Friends Song", ["daily_life"]),
        ("慢速英语 💬 | 初学者英语 | 快乐学英语", ["daily_life"]),
        ("【英语播客·初中级】沉浸式分级训练", ["daily_life"]),
        ("SSS英文早教儿歌 36 Old MacDonald", ["daily_life"]),
        ("SSS英文早教儿歌 47 The Wheels On The Bus", ["daily_life"]),
        ("旅游 单词速记", ["campus", "travel"]),
        ("商务英语：会展 Business English_Exhibitions", ["workplace"]),
        ("工作英语| 办公室英语 | Work English | Office English", ["workplace"]),
        ("【TED-Ed】演奏乐器是如何让大脑获益的？", ["tech"]),
        ("每日英语听写 Daily English Dictation 1-400", ["daily_life"]),
        ("David&#x27;s Greek Alphabet Song", ["campus"]),
        ("Longman English Hong Kong 1A 朗曼英语 香港小学教材", ["campus"]),
    ]
    bad = []
    for title, want in cases:
        got = rc.classify_item(_item(title), _metric())["topic_tags"]
        if got != want:
            bad.append((title, got, want))
    assert not bad, bad


def test_auto_title_uses_tokens_not_template():
    it = _item("Daily English · everyday routine vlog · 日常生活·A1·小学·", author="B站英语候选")
    got = rc.classify_item(it, _metric(top_tokens=["airport", "flight", "hotel"]))
    assert got["topic_tags"] == ["travel"] and got["topic_source"] == "tokens"
    # 没有字幕证据 → 保留模板主题材，去掉多余标签
    it2 = _item("Gaming English · AAA/Genshin ·", author="B站英语候选", topic_tags=["gaming", "film", "campus"])
    got2 = rc.classify_item(it2, _metric(top_tokens=["hello", "world"]))
    assert got2["topic_tags"] == ["gaming"] and got2["topic_source"] == "template"


def test_skill_only_from_explicit_title_words():
    assert rc.classify_item(_item("【老友记中级跟读】Shadowing English"), _metric())["skill_tag"] == "shadowing"
    assert rc.classify_item(_item("travel 单词速记"), _metric())["skill_tag"] == "chunks"
    # 纯疑问句对话不再被推断成 listening_explain，保持原值
    it = _item("Real Easy English", skill="oral_scene")
    assert rc.classify_item(it, _metric(question_cue_rate=0.5))["skill_tag"] == "oral_scene"


def test_level_measured_rules():
    # A0 结构规则直接成立
    lv, status, _ = rc.measured_level(_metric(a0=True, level="B1"), "A2")
    assert (lv, status) == ("A0", "measured")
    # 长片 B1 覆盖率 0.87 → B1
    lv, _, _ = rc.measured_level(_metric(level="B1", coverage=0.87, score=0.87, word_count=1200, avg_words_per_cue=7, words_per_min=150), "A2")
    assert lv == "B1"
    # 短片重复生词：覆盖率被压低也不判 C1/C2（结构定档最高 B1）
    lv, _, reasons = rc.measured_level(_metric(level="C2", coverage=0.6, score=0.6, word_count=90, avg_words_per_cue=4, words_per_min=80), "A2")
    assert lv == "B1" and any("短片" in r for r in reasons)
    # 短句慢速 + 覆盖率不低 → 最高 A2
    lv, _, _ = rc.measured_level(_metric(level="C1", coverage=0.80, score=0.74, word_count=900, avg_words_per_cue=4, words_per_min=120), "A2")
    assert lv == "A2"
    # 没有实测字幕：不改等级，标 unmeasured
    lv, status, _ = rc.measured_level({"ok": False, "reason": "missing:ConnectionError"}, "B1")
    assert lv is None and status == "unmeasured"
    # 英文字幕可疑（虚词占比过低）
    lv, status, _ = rc.measured_level(_metric(function_rate=0.05), "B1")
    assert lv is None and status == "unmeasured"


def test_series_like_keeps_topic():
    it = _item("bob:0DSc4v57rb0", topic_tags=["daily_life"], level="A2")
    got = rc.classify_item(it, _metric(a0=True, level="A2"))
    assert "topic_tags" not in got and got["level"] == "A0" and got["level_status"] == "measured"


def test_measure_srt_metrics():
    words = {"this", "is", "a", "cat"}
    fast = "\n\n".join(
        f"{i}\n00:00:0{i},000 --> 00:00:0{i},900\nThis is a cat."
        for i in range(1, 9)
    )
    m = ms.measure(fast, words)
    assert m["ok"] and m["coverage"] == 1.0 and m["level"] == "A1"
    # 总时长 ≤30s 时语速不计算（记 0），结构规则不成立
    assert m["avg_words_per_cue"] == 4.0 and m["cue_count"] == 8 and m["words_per_min"] == 0.0
    assert ms.a0_ok(m, 60) is False
    # 同样 8 条短句，每条拉长到 5 秒：语速 ≤100 wpm、短句、词型少、60–600s → 满足 A0 结构规则
    slow = "\n\n".join(
        f"{i}\n00:00:{5 * i:02d},000 --> 00:00:{5 * i + 4:02d},000\nThis is a cat."
        for i in range(8)
    )
    m_slow = ms.measure(slow, words)
    assert 0 < m_slow["words_per_min"] <= 100 and ms.a0_ok(m_slow, 60) is True
    # 词数不足 → 不判
    assert ms.measure("1\n00:00:01,000 --> 00:00:02,000\nhello world\n", set())["ok"] is False


if __name__ == "__main__":
    failed = 0
    for name, fn in list(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn()
                print("PASS", name)
            except AssertionError as exc:
                failed += 1
                print("FAIL", name, exc)
    sys.exit(1 if failed else 0)
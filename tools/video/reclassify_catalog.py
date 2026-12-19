#!/usr/bin/env python3
"""按真实字幕重标目录（level / topic_tags / skill_tag）——精准分类入库的离线写回工具。

输入：
  - services/api/data/video_classified_catalog.json
  - measure_catalog_subs.py 在 ECS 上产出的实测文件（--measured，如 /tmp/measured_levels.json）

规则（对齐 services/api/data/video_taxonomy.json）：
  - level：`level_measured_not_guessed`。用真实英文字幕的 top-3000 覆盖率 + 平均词长 +
    稀有词型率算分；A0 走结构规则（短句/慢速/词型上限/时长）。覆盖率在「重复词多、
    篇幅短」的启蒙短片/儿歌上会被少数生词压低（如蛋、勺、奶粉），因此加一条结构钳制：
    平均句长 ≤5 词且语速 ≤135 wpm 且覆盖率 ≥0.65 的片，实测结果最高只到 A2。
    无字幕或字幕词数 <20 的条目不写 level，只标 `level_status=unmeasured`。
  - topic_tags：以标题强词为准（中文 + 英文），只有标题明显跨两个题材才给两个标签，
    第 1 个为主题材（进兴趣轮转）；无任何命中才落 daily_life。字幕 top_tokens 不作为
    判题材依据（会把 "game / friend / movie" 这类泛词误当题材）。
  - skill_tag：按标题 + 实测语速/句长/疑问句比例：跟读/影子 → shadowing；单词/短语/词汇 →
    chunks；讲解/音标/语法/TED/播客 → listening_explain；其余 → oral_scene。
  - 系列条目（series_id 有值，或 bob:/volka: 这类无标题系列集）保持 taxonomy 的系列默认标签。
  - 自动拼标题的候选行（author 为「B站英语候选 / B站候选 / B站英语游戏」）标题里自带
    的题材词不可信：这类行回退到字幕 top_tokens 的题材词证据，没有证据就落 daily_life。

用法：
  python3 tools/video/reclassify_catalog.py --measured /tmp/measured_levels.json            # 只出对照
  python3 tools/video/reclassify_catalog.py --measured /tmp/measured_levels.json --apply    # 写回 catalog
"""

from __future__ import annotations

import argparse
import copy
import html
import json
import re
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
TAXONOMY = REPO / "services" / "api" / "data" / "video_taxonomy.json"
OUT_DIR = REPO / "tools" / "video" / "out"

TOPICS = ("travel", "film", "gaming", "campus", "workplace", "tech", "daily_life")
LEVELS = ("A0", "A1", "A2", "B1", "B2", "C1", "C2")

# 标题强词：命中即算该题材的一票（3 分）；弱词仅在无强词时兜底（1 分）。
TOPIC_STRONG: dict[str, tuple[str, ...]] = {
    "gaming": (
        "minecraft", "我的世界", "roblox", "罗布乐思", "原神", "genshin", "塞尔达", "zelda",
        "荒野大镖客", "red dead", "生化危机", "resident evil", "gta", "黑神话", "空洞骑士",
        "hollow knight", "among us", "fortnite", "堡垒之夜", "艾尔登", "elden ring", "星露谷",
        "stardew", "蛋仔", "赛马娘", "第五人格", "王者荣耀", "和平精英", "绝地求生", "pubg",
        "游戏英语", "英语游戏", "游戏情境", "gaming", "gameplay", "speedrun", "实况", "通关",
        "速通", "mc英语", "玩游戏学英语", "游戏学英语", "学英语游戏", "游戏解说", "游戏",
    ),
    "film": (
        "老友记", "美剧", "英剧", "绝望主妇", "desperate housewives", "摩登家庭",
        "modern family", "生活大爆炸", "big bang", "破产姐妹", "小猪佩奇", "peppa pig",
        "电影", "影视", "剧集", "sitcom", "情景喜剧", "看美剧", "看剧学英语",
        "影库", "字幕社", "美剧精讲",
    ),
    "travel": (
        "旅行", "旅游", "travel", "trip", "机场", "airport", "酒店", "hotel", "海关", "customs",
        "签证", "visa", "退税", "航班", "flight", "行李", "问路", "directions", "度假",
        "vacation", "景点", "订房", "商务旅行", "出国", "民宿", "航空", "酒店订房", "登机",
    ),
    "workplace": (
        "职场", "商务", "business", "面试", "interview", "办公", "办公室", "office", "会议",
        "meeting", "邮件", "email", "求职", "简历", "resume", "谈判", "negotiation", "外贸",
        "telephoning", "会展", "exhibition", "汇报", "presentation", "同事", "boss",
        "工作英语", "work english", "上班", "商务用餐", "商务英语",
    ),
    "campus": (
        "音标", "发音", "pronunciation", "自然拼读", "phonics", "字母", "alphabet", "语法",
        "grammar", "单词", "vocabulary", "词汇", "背单词", "记单词", "教材", "课本", "小学",
        "初中", "高中", "大学", "university", "college", "校园", "campus", "雅思", "ielts",
        "托福", "toefl", "四六级", "cet", "考研", "新概念", "朗文", "longman", "年级",
        "中考", "高考", "alphablocks", "big muzzy", "gogo",
    ),
    "tech": (
        "科技", "tech", "人工智能", "编程", "coding", "python", "计算机", "computer", "机器人",
        "robot", "数码", "gadget", "芯片", "物理", "化学", "太空", "space", "宇宙", "科学",
        "science", "大脑", "brain", "医学", "medical", "生物", "biology", "ted科普", "科普",
    ),
    "daily_life": (
        "儿歌", "早教", "启蒙", "少儿", "动画片", "英语动画", "小朋友", "didi's day", "小鼠波波",
        "maisy", "dictation", "听写", "播客", "podcast", "亲子", "宝宝",
    ),
}

# 弱词：只在没有强词命中时使用（避免 "英语口语/零基础/听力" 这种通用词把片推进错误栏目）。
TOPIC_WEAK: dict[str, tuple[str, ...]] = {
    "travel": ("旅游英语", "出行", "酒店英语", "机场英语"),
    "film": ("movie", "film", "动画", "cartoon", "旁白", "cutscene", "过场动画", "预告片", "trailer"),
    "gaming": ("玩家", "电竞"),
    "campus": (),
    "workplace": ("职场英语", "工作"),
    "tech": ("手机", "internet", "软件", "software", "app", "ted-ed", "ted ed"),
    "daily_life": (
        "日常", "生活", "口语", "情景", "对话", "跟读", "慢速", "听力", "song", "歌曲", "美食",
        "做饭", "购物", "健康", "医院", "看病", "天气", "家庭", "ted",
    ),
}

# 词汇/单词讲解类：标题里出现这些词时，即便同时出现 travel 等题材词，也以 campus（词汇）为主。
VOCAB_LESSON_MARKERS = ("讲单词", "单词速记", "背单词", "记单词", "词汇课", "词汇讲解", "单词课")

# 字幕词证据（只给自动拼标题的候选行用）：必须是该题材的专有信号词，泛词不算。
TOKEN_TOPIC_EVIDENCE: dict[str, frozenset[str]] = {
    "gaming": frozenset({"minecraft", "creeper", "roblox", "genshin", "zelda", "redstone",
                         "speedrun", "gameplay", "inventory", "pickaxe", "steve", "lpl", "esports"}),
    "film": frozenset({"friends", "sitcom", "joey", "chandler", "ross", "monica", "rachel",
                       "phoebe", "pheobe", "actress", "director", "cinema"}),
    "travel": frozenset({"airport", "hotel", "flight", "boarding", "passport", "luggage",
                         "customs", "taxi", "ticket", "visa", "trip", "road", "driver", "traffic", "highway"}),
    "workplace": frozenset({"office", "meeting", "manager", "client", "resume", "interview",
                            "deadline", "boss", "salary", "email", "presentation", "colleague"}),
    "campus": frozenset({"school", "teacher", "classroom", "homework", "student", "lesson",
                         "grammar", "university", "campus", "pencil", "exam", "alphabet"}),
    "tech": frozenset({"computer", "robot", "internet", "software", "code", "coding",
                       "algorithm", "browser", "technology", "nobel", "physics", "math",
                       "mathematics", "energy", "nuclear", "extinct", "dinosaur", "t-rex",
                       "science", "scientist", "experiment", "researchers", "planet", "climate",
                       "scishow", "discover", "wondered"}),
}

AUTO_TITLE_AUTHORS = ("B站英语候选", "B站候选", "B站英语游戏")

EXPLAIN_MARKERS = ("means", "for example", "listen and repeat", "grammar", "pronounce",
                   "phrase", "vocabulary", "语法", "音标", "发音", "讲解", "教程")
SHADOW_MARKERS = ("跟读", "影子", "shadow", "repeat", "模仿", "朗读")
CHUNK_MARKERS = ("单词", "短语", "phrase", "高频句", "每日一句")

_HTML_ESCAPE_RE = re.compile(r"&(amp|#x27|#39|quot|lt|gt);")


def _norm(text: str) -> str:
    s = html.unescape(html.unescape(text or ""))
    s = re.sub(r"\s+", " ", s).strip().lower()
    # "初中级/初中高" 是水平描述，不是「初中」
    return s.replace("初中级", "中级").replace("初中高", "中级")


def _hit(text: str, kw: str) -> bool:
    if kw.isascii():
        # 英文词：短词用词边界，长词允许词内匹配（如 "minecraft" 命中 "minecraft硬核"），但 "ai"/"app"/"game" 这类短词必须整词
        if len(kw) <= 3:
            return re.search(rf"(?<![a-z]){re.escape(kw)}(?![a-z])", text) is not None
        return kw in text
    return kw in text


def topic_from_title(title: str) -> list[tuple[str, float, list[str]]]:
    t = _norm(title)
    strong: dict[str, list[str]] = {}
    weak: dict[str, list[str]] = {}
    for topic, kws in TOPIC_STRONG.items():
        hits = [k for k in kws if _hit(t, k)]
        if hits:
            strong[topic] = hits
    if strong:
        ranked = sorted(strong.items(), key=lambda kv: (-(3 * len(kv[1]) + sum(len(k) for k in kv[1]) / 10), TOPICS.index(kv[0])))
        if "campus" in strong and any(m in t for m in VOCAB_LESSON_MARKERS):
            ranked = [("campus", strong["campus"])] + [r for r in ranked if r[0] != "campus"]
        best_score = len(ranked[0][1]) * 3 + sum(len(k) for k in ranked[0][1]) / 10
        out = [(ranked[0][0], best_score, ranked[0][1])]
        # 第二个题材只在同样命中强词（至少 1 个）且得分接近时补上；否则保持单标签
        if len(ranked) > 1:
            sc = len(ranked[1][1]) * 3 + sum(len(k) for k in ranked[1][1]) / 10
            if sc >= best_score - 1.5:
                out.append((ranked[1][0], sc, ranked[1][1]))
        return out
    for topic, kws in TOPIC_WEAK.items():
        if topic == "career":
            continue
        hits = [k for k in kws if _hit(t, k)]
        if hits:
            weak[topic] = hits
    if weak:
        ranked = sorted(weak.items(), key=lambda kv: (-len(kv[1]), TOPICS.index(kv[0])))
        return [(ranked[0][0], float(len(ranked[0][1])), ranked[0][1])]
    return []


def topic_from_tokens(top_tokens: list[str]) -> list[tuple[str, float, list[str]]]:
    toks = [t.lower() for t in top_tokens or []]
    ev: dict[str, list[str]] = {}
    for topic, vocab in TOKEN_TOPIC_EVIDENCE.items():
        hits = [t for t in toks if t in vocab]
        if len(hits) >= 2:
            ev[topic] = hits
    if not ev:
        return []
    ranked = sorted(ev.items(), key=lambda kv: (-len(kv[1]), TOPICS.index(kv[0])))
    return [(ranked[0][0], float(len(ranked[0][1])), ranked[0][1])]


def measured_level(m: dict, old_level: str | None) -> tuple[str | None, str, list[str]]:
    """返回 (新等级或 None=不改, level_status, reasons)。"""
    if not m or not m.get("ok"):
        return None, "unmeasured", [f"字幕不可用：{m.get('reason') if m else 'no_measure'}" if m else "无实测数据"]
    if m.get("function_rate", 1.0) < 0.12:
        return None, "unmeasured", [f"英文字幕可疑（虚词占比 {m.get('function_rate')}）"]
    reasons = [f"覆盖率 {m.get('coverage')}（score {m.get('score')}）", f"语速 {m.get('words_per_min')} wpm",
               f"均句长 {m.get('avg_words_per_cue')} 词", f"词型 {m.get('type_count')} / 词数 {m.get('word_count')}"]
    if m.get("a0"):
        return "A0", "measured", reasons + ["满足 A0 结构规则（短句/慢速/词型上限/60–600s）"]
    level = m.get("level") or old_level or "A2"
    wpm = m.get("words_per_min") or 0
    wpc = m.get("avg_words_per_cue") or 0
    cov = m.get("coverage") or 0
    wc = m.get("word_count") or 0
    # 短片（<300 词）：覆盖率方差大（反复念几个生词就能把分母拉低），改按结构定档：
    # 慢速/短句的短片最高到 B1，不判 C1/C2
    if wc < 300 and wpc <= 12 and (wpm <= 130):
        if cov >= 0.86:
            level = "A1"
        elif cov >= 0.70:
            level = "A2"
        elif cov >= 0.55:
            level = "B1"
        else:
            level = "B2"
        reasons.append(f"短片 {wc} 词，按结构定档 {level}")
    # 结构钳制：短句 + 慢速 + 覆盖率不低，实测受重复生词拖累的启蒙片不高于 A2
    elif wpc <= 5 and 0 < wpm <= 135 and cov >= 0.65 and LEVELS.index(level) > LEVELS.index("A2"):
        level = "A2"
        reasons.append("结构钳制：短句慢速，最高 A2")
    return level, "measured", reasons


def skill_from_title_and_metrics(title: str, m: dict | None, old: str | None) -> str | None:
    """技能标签只按标题里的明确字眼改；没有字眼证据就保留原值（不做语速/疑问句推断）。"""
    t = _norm(title)
    if any(k in t for k in SHADOW_MARKERS):
        return "shadowing"
    if any(k in t for k in CHUNK_MARKERS):
        return "chunks"
    if any(k in t for k in EXPLAIN_MARKERS):
        return "listening_explain"
    return old if old in ("oral_scene", "listening_explain", "shadowing", "chunks", "story_retell") else "oral_scene"


def is_series_like(it: dict) -> bool:
    if it.get("series_id") or it.get("package_id"):
        return True
    title = (it.get("title") or "").strip()
    # "bob:xxx" / "volka:xxx" 这类无标题系列集，题材沿用原值
    if re.match(r"^(bob|volka|ted|see & talk)\s*[:#]", title, flags=re.I):
        return True
    return False


def classify_item(it: dict, m: dict | None) -> dict:
    """返回该条目的新分类字段 + 理由。"""
    out: dict = {"id": it.get("id")}
    title = it.get("title") or ""
    if not m:
        m = {}
    if is_series_like(it):
        new_level, lvl_status, lvl_reasons = measured_level(m, it.get("level"))
        if new_level:
            out["level"] = new_level
        out["level_status"] = lvl_status
        out["level_reasons"] = lvl_reasons
        return out

    # level
    new_level, lvl_status, lvl_reasons = measured_level(m, it.get("level"))
    if new_level:
        out["level"] = new_level
    out["level_status"] = lvl_status
    out["level_reasons"] = lvl_reasons

    # topic
    auto_title = (it.get("author") or "") in AUTO_TITLE_AUTHORS
    if auto_title:
        # 自动拼标题里自带「影视/游戏/科技」模板词，不能当证据：只用字幕词证据；
        # 没有证据就保留原来的主题材（只留第 1 个），不把它冲进日常口语
        picks = topic_from_tokens(m.get("top_tokens") or [])
        if picks:
            out["topic_tags"] = [p[0] for p in picks]
            out["topic_source"] = "tokens"
            out["topic_reasons"] = [f"{p[0]}: {','.join(p[2][:5])}" for p in picks]
        else:
            cur = it.get("topic_tags") or ["daily_life"]
            out["topic_tags"] = [cur[0]]
            out["topic_source"] = "template"
            out["topic_reasons"] = [f"字幕无题材证据，保留模板主题材 {cur[0]}（删多余标签）"]
    else:
        picks = topic_from_title(title)
        if picks:
            out["topic_tags"] = [p[0] for p in picks]
            out["topic_source"] = "title"
            out["topic_reasons"] = [f"{p[0]}: {','.join(p[2][:5])}" for p in picks]
        else:
            out["topic_tags"] = ["daily_life"]
            out["topic_source"] = "fallback"
            out["topic_reasons"] = ["无强词命中，落日常口语"]

    # skill
    new_skill = skill_from_title_and_metrics(title, m, it.get("skill_tag"))
    out["skill_tag"] = new_skill
    return out


def build_plan(catalog: dict, measured: dict) -> list[dict]:
    items = catalog.get("items") or []
    meas_items = measured.get("items") or {}
    plan = []
    for it in items:
        m = meas_items.get(it.get("id")) or None
        ch = classify_item(it, m)
        ch["old"] = {
            "level": it.get("level"),
            "topic_tags": it.get("topic_tags"),
            "skill_tag": it.get("skill_tag"),
        }
        ch["changes"] = {
            k: (ch["old"].get(k), ch.get(k))
            for k in ("level", "topic_tags", "skill_tag")
            if k in ch and ch.get(k) != ch["old"].get(k)
        }
        plan.append(ch)
    return plan


def summarize(plan: list[dict]) -> dict:
    n = len(plan)
    lv_changed = sum(1 for p in plan if "level" in p["changes"])
    tp_changed = sum(1 for p in plan if "topic_tags" in p["changes"])
    sk_changed = sum(1 for p in plan if "skill_tag" in p["changes"])
    measured = sum(1 for p in plan if p.get("level_status") == "measured")
    levels_after = Counter((p.get("level") or p["old"]["level"]) for p in plan)
    topics_after = Counter(t for p in plan for t in (p.get("topic_tags") or p["old"]["topic_tags"] or []))
    prim_after = Counter((p.get("topic_tags") or p["old"]["topic_tags"] or ["—"])[0] for p in plan)
    levels_before = Counter(p["old"]["level"] for p in plan)
    return {
        "total": n,
        "level_measured": measured,
        "level_changed": lv_changed,
        "topic_changed": tp_changed,
        "skill_changed": sk_changed,
        "levels_before": dict(levels_before),
        "levels_after": dict(levels_after),
        "topic_primary_after": dict(prim_after),
        "topics_after": dict(topics_after),
    }


def apply_plan(catalog: dict, plan: list[dict]) -> dict:
    """把 plan 写回 catalog 副本（不落盘）。"""
    new_cat = copy.deepcopy(catalog)
    by_id = {p["id"]: p for p in plan}
    for it in new_cat.get("items") or []:
        p = by_id.get(it.get("id"))
        if not p:
            continue
        for k in ("level", "topic_tags", "skill_tag"):
            if k in p and p.get(k) is not None:
                it[k] = p[k]
        it["level_status"] = p.get("level_status", "unmeasured")
        if p.get("level_reasons"):
            it["level_reasons"] = p["level_reasons"]
        if p.get("topic_source"):
            it["topic_source"] = p["topic_source"]
        if p.get("topic_reasons"):
            it["topic_reasons"] = p["topic_reasons"]
    new_cat["generated_at"] = datetime.now(timezone.utc).isoformat()
    new_cat.setdefault("audit", {})["reclassified_at"] = new_cat["generated_at"]
    return new_cat


def self_check() -> int:
    cases = [
        ("SSS Alphabet Song", ["alphabet", "song"], ["campus"]),
        ("【中英双语字幕】BBC官方音标教程", [], ["campus"]),
        ("Learn English with Minecraft Hardcore #15 - Diamond Armor", ["minecraft"], ["gaming"]),
        ("【老友记中级跟读】Shadowing English Firends#1", ["friends"], ["film"]),
        ("情景英语口语：机场退税 Airport Tax Refund", [], ["travel"]),
        ("商务英语 : 打电话", [], ["workplace"]),
        ("【Ted-ED双语】How does ultrasound work?", [], ["tech"]),
        ("Let's Learn English! Topic: Taxes!", [], ["daily_life"]),
        ("Gaming English · Resident Evil 4 · 4K60帧", [], ["gaming"]),
        ("【TED-Ed】演奏乐器是如何让大脑获益的？", [], ["tech"]),
        ("英语发音语调讲解", [], ["campus"]),
        ("每日英语听写 Daily English Dictation 1-400", [], ["daily_life"]),
        ("恐怖游戏《The Guidelines : Hotel Napoli》直播实况全流程", [], ["gaming"]),
        ("《我的世界》英语课 #14：修建铁轨（地道慢速英语）", [], ["gaming"]),
        ("Zelda Breath of the Wild - All Cutscenes The Movie", [], ["gaming"]),
        ("【EnglishPod】英语口语听力阅读学习视频（365期全对话文本持续更新）", [], ["daily_life"]),
        ("Friends Song", [], ["daily_life"]),
        ("慢速英语 💬 | 初学者英语 | 快乐学英语", [], ["daily_life"]),
        ("【英语播客·初中级】沉浸式分级训练", [], ["daily_life"]),
        ("SSS英文早教儿歌 36 Old MacDonald", [], ["daily_life"]),
        ("旅游 单词速记", [], ["campus", "travel"]),
        ("David&#x27;s Greek Alphabet Song", [], ["campus"]),
        ("Practical English Listening - Everyday Conversations", [], ["daily_life"]),
    ]
    bad = 0
    for title, toks, want in cases:
        it = {"id": "t", "title": title, "author": "x", "skill_tag": "oral_scene", "topic_tags": ["daily_life"], "level": "A2"}
        m = {"ok": True, "coverage": 0.9, "score": 0.9, "words_per_min": 120, "avg_words_per_cue": 4,
             "type_count": 80, "word_count": 200, "function_rate": 0.35, "top_tokens": toks,
             "level": "A2", "a0": False, "question_cue_rate": 0.0}
        got = classify_item(it, m)
        if got.get("topic_tags") != want:
            bad += 1
            print("FAIL", title, "got", got.get("topic_tags"), "want", want, got.get("topic_reasons"))
    print("self_check cases", len(cases), "bad", bad)
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--measured", default="/tmp/measured_levels.json")
    ap.add_argument("--catalog", default=str(CATALOG))
    ap.add_argument("--out", default=str(OUT_DIR / "reclassify_plan.json"))
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--self-check", action="store_true")
    args = ap.parse_args()
    if args.self_check:
        return self_check()

    catalog_path = Path(args.catalog)
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    measured = json.loads(Path(args.measured).read_text(encoding="utf-8"))
    plan = build_plan(catalog, measured)
    summary = summarize(plan)
    report = {"generated_at": datetime.now(timezone.utc).isoformat(), "summary": summary, "plan": plan}

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, indent=1))

    if args.apply:
        new_cat = apply_plan(catalog, plan)
        tmp = catalog_path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(new_cat, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        tmp.replace(catalog_path)
        print("applied ->", catalog_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
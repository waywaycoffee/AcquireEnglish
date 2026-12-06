#!/usr/bin/env python3
"""Audit interest-loose KEEP videos with language/interest/dup/learning/duration rubric."""
from __future__ import annotations

import json
import re
from collections import Counter, defaultdict
from difflib import SequenceMatcher
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
WORK = REPO / "tools" / "video" / ".work" / "ingest"
OUT = REPO / "tools" / "video" / "out"

LATIN_RE = re.compile(r"[A-Za-z]")
HAN_RE = re.compile(r"[\u4e00-\u9fff]")

TOPIC_POS = {
    "travel": [
        "travel", "airport", "hotel", "flight", "sightseeing", "trip", "tour",
        "vacation", "passport", "luggage", "boarding", "subway", "destination",
        "backpack", "visa", "journey", "abroad", "city walk", "旅馆", "机场", "旅行", "旅游",
    ],
    "film": [
        "movie", "film", "cinema", "actor", "actress", "trailer", "director",
        "scene", "oscar", "script", "drama", "plot", "character", "影片", "电影",
        "追剧", "美剧", "英剧", "影视",
    ],
    "gaming": [
        "game", "gaming", "gameplay", "playthrough", "walkthrough", "steam",
        "xbox", "playstation", "nintendo", "rpg", "fps", "esport", "gamer",
        "boss", "level", "unlock", "攻略", "游戏", "通关", "实况",
    ],
    "campus": [
        "campus", "school", "college", "university", "student", "classroom",
        "dorm", "classmate", "professor", "homework", "exam", "campus life",
        "学校", "校园", "大学", "宿舍",
    ],
    "workplace": [
        "workplace", "office", "job", "interview", "meeting", "career", "boss",
        "colleague", "resume", "business english", "工作", "职场", "面试", "会议", "办公",
    ],
    "tech": [
        "tech", "technology", "software", "coding", "programming", "ai",
        "computer", "app", "gadget", "startup", "engineer", "科技", "编程", "软件", "人工智能",
    ],
    "daily_life": [
        "daily", "everyday", "routine", "vlog", "cooking", "shopping", "family",
        "morning", "habit", "lifestyle", "daily english", "日常", "生活", "做饭", "购物",
    ],
}

TOPIC_NEG_CROSS = {
    "travel": ["horror", "unlock all", "cheat", "mod menu", "jump scare"],
    "film": ["unlock", "cheat engine", "mod menu", "csgo", "valorant"],
    "gaming": [],
    "campus": ["horror game", "jump scare", "unlock all skins"],
    "workplace": ["horror", "unlock all", "anime amv"],
    "tech": ["horror movie full", "unlock skins"],
    "daily_life": ["unlock all", "cheat engine", "horror game"],
}

BAD_LEARNING = [
    r"unlock\s*all",
    r"cheat\s*engine",
    r"mod\s*menu",
    r"free\s*skins?",
    r"hack\s*tool",
    r"全集",
    r"合集\s*\d{2,}",
    r"\d{3,}集",
    r"1-\d{3}",
    r"第1-\d+",
    r"365\s*集",
    r"200集全",
    r"400集",
    r"听力干货\d+",
    r"dictation\s*1-",
    r"englishpod\s*365",
    r"鬼畜",
    r"meme\s*compilation",
    r"funny\s*moments\s*compilation",
]
BAD_RE = [re.compile(p, re.I) for p in BAD_LEARNING]
CJK_GLOSS = re.compile(r"(中文讲解|国语|全程中文|汉语解说|日语解说|韩语)")
SPOKEN_EN_TITLE = re.compile(
    r"(english|口语|听力|shadowing|speak|conversation|dialogue|podcast|talks?|lesson|esl|ielt)",
    re.I,
)
ZH_ONLY_TITLE = re.compile(r"^[^A-Za-z]*[\u4e00-\u9fff]{8,}[^A-Za-z]*$")

WEIGHTS = {
    "language": 0.35,
    "interest": 0.25,
    "learning": 0.15,
    "duration": 0.15,
    "duplication": 0.10,
}


def latin_ratio_text(text: str) -> float:
    latin = len(LATIN_RE.findall(text))
    han = len(HAN_RE.findall(text))
    letters = latin + han
    return latin / letters if letters else 0.0


def language_score(r: dict, sample: dict | None) -> tuple[float, str]:
    title = r.get("title") or ""
    sample = sample or {}
    if sample.get("ok") and int(sample.get("chars") or 0) >= 40:
        ratio = float(sample.get("latin_ratio") or 0)
        if ratio >= 0.85:
            return 9.5, f"EN softsub latin_ratio={ratio}"
        if ratio >= 0.70:
            return 8.0, f"EN softsub mostly EN ({ratio})"
        if ratio >= 0.55:
            return 6.0, f"EN softsub mixed ({ratio})"
        if ratio >= 0.35:
            return 3.5, f"EN softsub ZH-heavy ({ratio})"
        return 1.5, f"EN softsub not English ({ratio})"
    cl = str(r.get("content_language") or "").lower()
    langs = {str(x).lower() for x in (r.get("subtitle_langs") or [])}
    tr = latin_ratio_text(title)
    if CJK_GLOSS.search(title) and tr < 0.2:
        return 2.0, "CJK-gloss title, no EN transcript"
    if cl == "en" and SPOKEN_EN_TITLE.search(title):
        return 6.5, "content_language=en + spoken-EN title cues (no transcript)"
    if cl == "en":
        return 5.5, "content_language=en (no transcript)"
    if "en" in langs:
        return 5.0, "subtitle_langs has en but no readable sample"
    if ZH_ONLY_TITLE.match(title) or (tr < 0.15 and HAN_RE.search(title)):
        return 2.5, "ZH-dominant title, no EN evidence"
    if SPOKEN_EN_TITLE.search(title):
        return 5.0, "spoken-EN title cues only"
    return 4.0, "uncertain language (no EN softsub)"


def interest_fit(r: dict) -> tuple[float, str]:
    topic = r["topic"]
    title = (r.get("title") or "").lower()
    tags = " ".join(r.get("tags") or []).lower()
    blob = title + " " + tags
    pos = TOPIC_POS.get(topic, [])
    hits = sum(1 for k in pos if k.lower() in blob)
    neg = TOPIC_NEG_CROSS.get(topic, [])
    bad = sum(1 for k in neg if k.lower() in blob)
    other_hits = 0
    for t, ks in TOPIC_POS.items():
        if t == topic:
            continue
        other_hits = max(other_hits, sum(1 for k in ks if k.lower() in blob))
    score = 5.0
    reasons: list[str] = []
    if hits >= 2:
        score += 3
        reasons.append(f"topic hits={hits}")
    elif hits == 1:
        score += 1.5
        reasons.append("weak topic hit")
    else:
        score -= 2
        reasons.append("no topic keyword in title")
    if bad:
        score -= 3
        reasons.append(f"cross-bad={bad}")
    if other_hits >= 2 and hits == 0:
        score -= 2.5
        reasons.append(f"stronger other-topic signals ({other_hits})")
    tags_list = r.get("tags") or []
    if tags_list and topic not in tags_list and tags_list[0] != topic:
        score -= 1
        reasons.append(f"tag0={tags_list[0]}≠primary")
    return max(0.0, min(10.0, score)), "; ".join(reasons) or "neutral"


def learning_fit(r: dict) -> tuple[float, str]:
    title = r.get("title") or ""
    notes = r.get("notes") or ""
    blob = title + " " + notes
    score = 7.0
    reasons: list[str] = []
    for cre in BAD_RE:
        if cre.search(blob):
            score -= 2.5
            reasons.append(f"penalty:{cre.pattern[:24]}")
    if CJK_GLOSS.search(title):
        score -= 2
        reasons.append("CJK gloss")
    if SPOKEN_EN_TITLE.search(title):
        score += 1
        reasons.append("spoken-EN scaffolding cue")
    if re.search(r"(搞笑合集|名场面合集|高能名场面|整活)", title):
        score -= 2
        reasons.append("novelty dump")
    if re.search(
        r"(教程|精讲|跟读|shadowing|dialogue|conversation|lesson)", title, re.I
    ):
        score += 1.5
        reasons.append("tutor scaffolding")
    return max(0.0, min(10.0, score)), "; ".join(reasons) or "ok"


def duration_score(r: dict) -> tuple[float, str]:
    d = float(r.get("duration_sec") or 0)
    if d <= 0:
        return 5.0, "duration unknown"
    if d < 60:
        return 3.0, f"too short {d:.0f}s"
    if d <= 900:
        return 9.0, f"{d / 60:.0f}min good"
    if d <= 1800:
        return 8.0, f"{d / 60:.0f}min ok"
    if d <= 3600:
        return 6.0, f"{d / 60:.0f}min long"
    if d <= 7200:
        return 3.5, f"{d / 60:.0f}min anthology risk"
    if d <= 20000:
        return 2.0, f"{d / 3600:.1f}h mega dump"
    return 0.5, f"{d / 3600:.1f}h absurd anthology"


def dup_score(franchise_count: int, author_count: int) -> tuple[float, str]:
    score = 8.0
    reasons: list[str] = []
    if franchise_count >= 4:
        score -= 4
        reasons.append(f"franchise surplus n={franchise_count}")
    elif franchise_count >= 3:
        score -= 2.5
        reasons.append(f"franchise n={franchise_count}")
    elif franchise_count == 2:
        score -= 1
        reasons.append("pair near-dup")
    if author_count >= 8:
        score -= 2
        reasons.append(f"same author heavy n={author_count}")
    elif author_count >= 5:
        score -= 1
        reasons.append(f"same author n={author_count}")
    return max(0.0, min(10.0, score)), "; ".join(reasons) or "unique enough"


def decide(r: dict, scores: dict, flags: list[str], franchise_n: int) -> str:
    ls = scores["language"]
    i_s = scores["interest_fit"]
    le_s = scores["learning_fit"]
    d_s = scores["duration"]
    composite = scores["composite"]
    decision = "KEEP"
    title = r.get("title") or ""
    dur = float(r.get("duration_sec") or 0)

    if ls <= 3.0:
        decision = "DROP"
        flags.append("language_fail")
    if d_s <= 2.0 and (ls < 7 or any(x in title for x in ("全集", "合集", "1-"))):
        if decision == "KEEP":
            decision = "REPLACE"
        flags.append("mega_anthology")
    if i_s <= 3.5 and ls < 7:
        if decision == "KEEP":
            decision = "REPLACE"
        flags.append("interest_mismatch")
    if le_s <= 3.5:
        if decision == "KEEP":
            decision = "REPLACE"
        flags.append("learning_poor")
    if franchise_n >= 4 and composite < 7.5:
        if decision == "KEEP":
            decision = "REPLACE"
        flags.append("franchise_surplus")
    if composite < 4.5 and decision == "KEEP":
        decision = "REPLACE"
        flags.append("low_composite")
    if composite < 3.2:
        decision = "DROP"
        flags.append("very_low_composite")
    if dur >= 20000:
        decision = "DROP"
        flags.append("absurd_duration")
    if dur >= 7200 and ls < 6.5 and any(
        x in title for x in ("全集", "合集", "1-", "干货", "Dictation", "365")
    ):
        decision = "DROP"
        flags.append("anthology_dump")
    return decision


def main() -> int:
    rows = json.loads((WORK / "audit_keep_rows.json").read_text(encoding="utf-8"))
    en_samples = {}
    samples_path = WORK / "audit_en_samples.json"
    if samples_path.is_file():
        en_samples = json.loads(samples_path.read_text(encoding="utf-8"))

    by_author: dict[str, list[str]] = defaultdict(list)
    for r in rows:
        a = (r.get("author") or "").strip().lower()
        if a:
            by_author[a].append(r["id"])
        nt = re.sub(r"\s+", " ", (r.get("title") or "").lower())
        nt = re.sub(r"(第?\d+[-~到至]\d+集?|\d+集全|全集|1-\d+)", "", nt)
        nt = re.sub(r"[【】\[\]（）()]", " ", nt).strip()
        r["_norm_title"] = nt

    topic_groups: dict[str, list[dict]] = defaultdict(list)
    for r in rows:
        topic_groups[r["topic"]].append(r)

    franchise_of: dict[str, int] = {}
    for _topic, group in topic_groups.items():
        parent: dict[str, str] = {}

        def find(x: str) -> str:
            parent.setdefault(x, x)
            while parent[x] != x:
                parent[x] = parent[parent[x]]
                x = parent[x]
            return x

        def union(a: str, b: str) -> None:
            ra, rb = find(a), find(b)
            if ra != rb:
                parent[rb] = ra

        for i, a in enumerate(group):
            for b in group[i + 1 :]:
                na, nb = a["_norm_title"], b["_norm_title"]
                if not na or not nb:
                    continue
                if na == nb or SequenceMatcher(None, na[:80], nb[:80]).ratio() >= 0.82:
                    union(a["id"], b["id"])
                elif (
                    a.get("author")
                    and a.get("author") == b.get("author")
                    and SequenceMatcher(None, na[:60], nb[:60]).ratio() >= 0.7
                ):
                    union(a["id"], b["id"])
        clusters: dict[str, list[str]] = defaultdict(list)
        for r in group:
            clusters[find(r["id"])].append(r["id"])
        for ids in clusters.values():
            for iid in ids:
                franchise_of[iid] = len(ids)

    scored: list[dict] = []
    for r in rows:
        samp = en_samples.get(r["id"]) or {}
        ls, lr = language_score(r, samp)
        i_s, i_r = interest_fit(r)
        le_s, le_r = learning_fit(r)
        d_s, d_r = duration_score(r)
        author_n = len(
            by_author.get((r.get("author") or "").strip().lower(), [r["id"]])
        )
        du_s, du_r = dup_score(franchise_of.get(r["id"], 1), author_n)
        composite = (
            WEIGHTS["language"] * ls
            + WEIGHTS["interest"] * i_s
            + WEIGHTS["learning"] * le_s
            + WEIGHTS["duration"] * d_s
            + WEIGHTS["duplication"] * du_s
        )
        scores = {
            "language": round(ls, 2),
            "interest_fit": round(i_s, 2),
            "learning_fit": round(le_s, 2),
            "duration": round(d_s, 2),
            "duplication": round(du_s, 2),
            "composite": round(composite, 2),
        }
        flags: list[str] = []
        decision = decide(r, scores, flags, franchise_of.get(r["id"], 1))
        scored.append(
            {
                **{
                    k: r.get(k)
                    for k in [
                        "id",
                        "title",
                        "author",
                        "topic",
                        "level",
                        "duration_sec",
                        "content_language",
                        "external_id",
                        "en_rel",
                        "zh_rel",
                        "subtitle_langs",
                        "notes",
                        "watch_url",
                    ]
                },
                "scores": scores,
                "reasons": {
                    "language": lr,
                    "interest_fit": i_r,
                    "learning_fit": le_r,
                    "duration": d_r,
                    "duplication": du_r,
                    "decision_flags": flags,
                },
                "franchise_n": franchise_of.get(r["id"], 1),
                "decision": decision,
                "en_sample_ratio": samp.get("latin_ratio"),
            }
        )

    by_topic: dict[str, list[dict]] = defaultdict(list)
    for s in scored:
        by_topic[s["topic"]].append(s)
    for t, g in by_topic.items():
        g.sort(key=lambda x: (-x["scores"]["composite"], x.get("duration_sec") or 0))
        if t == "gaming" and len(g) > 28:
            for s in g[28:]:
                if s["decision"] == "KEEP":
                    s["decision"] = "REPLACE"
                    s["reasons"]["decision_flags"] = list(
                        s["reasons"]["decision_flags"]
                    ) + ["gaming_cap_trim"]

    dec = Counter(s["decision"] for s in scored)
    OUT.mkdir(parents=True, exist_ok=True)
    payload = {
        "generated_note": "Interest-loose KEEP audit; VEA aesthetics NOT used for ranking",
        "weights": WEIGHTS,
        "counts": dict(dec),
        "topic_keep": {
            t: sum(1 for s in by_topic[t] if s["decision"] == "KEEP")
            for t in sorted(by_topic)
        },
        "items": scored,
    }
    (OUT / "video_audit_scorecard.json").write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    lines = [
        "# Video audit scorecard (interest-loose KEEP)",
        "",
        f"- Rows scored: **{len(scored)}**",
        f"- Decision: KEEP={dec.get('KEEP', 0)} REPLACE={dec.get('REPLACE', 0)} DROP={dec.get('DROP', 0)}",
        (
            f"- Weights: language={WEIGHTS['language']}, interest={WEIGHTS['interest']}, "
            f"learning={WEIGHTS['learning']}, duration={WEIGHTS['duration']}, "
            f"duplication={WEIGHTS['duplication']}"
        ),
        "- Ranking note: content/language/interest rubric; VEA aesthetics-only excluded from main ranking.",
        "",
        "## Topic KEEP after decisions (before swaps)",
    ]
    for t in sorted(by_topic):
        k = sum(1 for s in by_topic[t] if s["decision"] == "KEEP")
        rp = sum(1 for s in by_topic[t] if s["decision"] == "REPLACE")
        dr = sum(1 for s in by_topic[t] if s["decision"] == "DROP")
        lines.append(f"- {t}: KEEP {k} / REPLACE {rp} / DROP {dr} (was {len(by_topic[t])})")
    lines.append("")
    lines.append("## Top DROP reasons")
    for k, v in Counter(
        f for s in scored if s["decision"] == "DROP" for f in s["reasons"]["decision_flags"]
    ).most_common(10):
        lines.append(f"- {k}: {v}")
    lines += [
        "",
        "## DROP list",
        "| composite | topic | duration | title | flags |",
        "|---:|---|---:|---|---|",
    ]
    for s in sorted(
        [x for x in scored if x["decision"] == "DROP"],
        key=lambda x: x["scores"]["composite"],
    ):
        title = (s["title"] or "").replace("|", "/")[:60]
        flags = ",".join(s["reasons"]["decision_flags"])
        dur = float(s.get("duration_sec") or 0)
        lines.append(
            f"| {s['scores']['composite']:.2f} | {s['topic']} | {dur / 3600:.1f}h | {title} | {flags} |"
        )
    lines += [
        "",
        "## REPLACE list (priority)",
        "| composite | topic | lang | interest | title | flags |",
        "|---:|---|---:|---:|---|---|",
    ]
    for s in sorted(
        [x for x in scored if x["decision"] == "REPLACE"],
        key=lambda x: x["scores"]["composite"],
    ):
        title = (s["title"] or "").replace("|", "/")[:55]
        flags = ",".join(s["reasons"]["decision_flags"])
        lines.append(
            f"| {s['scores']['composite']:.2f} | {s['topic']} | {s['scores']['language']:.1f} | "
            f"{s['scores']['interest_fit']:.1f} | {title} | {flags} |"
        )
    lines += [
        "",
        "## KEEP highlights (top 15 composite)",
        "| composite | topic | title |",
        "|---:|---|---|",
    ]
    for s in sorted(
        [x for x in scored if x["decision"] == "KEEP"],
        key=lambda x: -x["scores"]["composite"],
    )[:15]:
        title = (s["title"] or "").replace("|", "/")[:60]
        lines.append(f"| {s['scores']['composite']:.2f} | {s['topic']} | {title} |")
    (OUT / "video_audit_scorecard.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print(json.dumps({"counts": dict(dec), "topic_keep": payload["topic_keep"]}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

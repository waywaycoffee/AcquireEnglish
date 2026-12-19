#!/usr/bin/env python3
"""从 B 站搜索接口为供给较少的分类抓取候选（仅候选，不改目录）。

用法：python3 tools/video/crawl_thin_topics.py [--per-topic 20]
输出：tools/video/data/thin_topic_candidates_YYYYMMDD.json
"""
from __future__ import annotations

import argparse
import html
import json
import re
import time
import urllib.parse
import subprocess
import urllib.request
from collections import Counter
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CAT = ROOT / "services/api/data/video_classified_catalog.json"
OUT_DIR = ROOT / "tools/video/data"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"
HEADERS = {"User-Agent": UA, "Referer": "https://www.bilibili.com"}

QUERIES: dict[str, list[str]] = {
    "film": [
        "learn English with TV series clips",
        "movie clip English learning dialogue",
        "Friends English shadowing practice",
        "shadowing English movie scenes",
        "sitcom English listening practice short",
        "learn english with movies",
        "English movie clip listening practice",
        "film English conversation scene",
        "高频口语 电影片段 英文字幕",
        "老友记 英语 跟读 片段",
    ],
    "tech": [
        "TED-Ed science English short",
        "SciShow English learning",
        "how things work English explainer",
        "tech review English explanation",
        "AI explained English short",
        "science English listening practice",
        "technology English vocabulary",
        "computer science English explainer",
        "科技英语 科普 英文字幕",
        "Crash Course technology English",
    ],
    "travel": [
        "airport English conversation practice",
        "hotel English dialogue role play",
        "travel English sightseeing conversation",
        "asking for directions English travel",
        "At the restaurant English conversation",
        "booking a hotel English roleplay",
        "travel English listening practice",
        "customs immigration English dialogue",
        "旅游英语 情景对话 英文字幕",
        "English for traveling abroad",
    ],
    "workplace": [
        "business English meeting conversation",
        "office English dialogue practice",
        "job interview English speaking practice",
        "telephone English business conversation",
        "workplace small talk English",
        "presentation English speaking practice",
        "BEC business English listening short",
        "business English email phone conversation",
        "职场英语 对话 英文字幕",
        "office English conversation listening",
    ],
}

# 标题里有这些通常不是纯英语可播素材（中英讲解/合集/搬运噪音）
REJECT = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话|MMD|音MAD|手书|"
    r"全册|全套|课程|网课|培训班|网盘|PDF|资料|电子书|单词速记|背单词|"
    r"直播回放|录播|游戏实况|实况解说)",
    re.I,
)
EN_HINT = re.compile(
    r"(english|shadowing|conversation|dialogue|listening|speaking|learn english|"
    r"movie|film|sitcom|scene|clip|series|episode|"
    r"ted|ted-ed|crash course|scishow|science|tech|technology|ai|robot|"
    r"travel|airport|hotel|restaurant|direction|trip|vacation|"
    r"business|office|interview|meeting|workplace|presentation|"
    r"英语|英文|影子跟读|口语|听力|双语|电影|美剧|旅行|旅游|职场|商务|科技|科普)",
    re.I,
)
TOPIC_HINT: dict[str, re.Pattern] = {
    "film": re.compile(r"(movie|film|sitcom|scene|clip|series|episode|friends|美剧|电影|片段|影视)", re.I),
    "tech": re.compile(r"(ted|ted-ed|crash course|scishow|science|tech|technology|ai\b|robot|computer|科技|科普|技术)", re.I),
    "travel": re.compile(r"(travel|airport|hotel|restaurant|direction|customs|trip|vacation|flight|tourism|旅行|旅游|机场|酒店)", re.I),
    "workplace": re.compile(r"(business|office|interview|meeting|workplace|presentation|career|job|boss|colleague|职场|商务|面试|办公)", re.I),
}
HTML_TAG = re.compile(r"<[^>]+>")
_COOKIE: dict[str, str] = {"value": ""}


def _curl(url: str, *, cookie: str = "", timeout: int = 15) -> str:
    cmd = [
        "curl", "-sS", "-m", str(timeout), "-A", UA,
        "-H", "Referer: https://www.bilibili.com/",
        "-H", "Accept: application/json, text/plain, */*",
    ]
    if cookie:
        cmd.extend(["-H", f"Cookie: {cookie}"])
    cmd.append(url)
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.strip()[:200] or f"curl rc={proc.returncode}")
    return proc.stdout


def _refresh_cookie() -> str:
    """匿名 buvid3/buvid4，绕过 B 站搜索接口 412。"""
    body = _curl("https://api.bilibili.com/x/frontend/finger/spi")
    d = (json.loads(body) or {}).get("data") or {}
    cookie = f"buvid3={d.get('b_3', '')}; buvid4={d.get('b_4', '')}"
    _COOKIE["value"] = cookie
    return cookie


def get_json(url: str, timeout: int = 15, retries: int = 3) -> dict:
    last: Exception | None = None
    for attempt in range(retries):
        try:
            cookie = _COOKIE["value"] or _refresh_cookie()
            body = _curl(url, cookie=cookie, timeout=timeout)
            return json.loads(body)
        except Exception as exc:  # noqa: BLE001
            last = exc
            _COOKIE["value"] = ""
            time.sleep(6.0 + attempt * 6)
    raise last  # type: ignore[misc]


def parse_dur(raw) -> int:
    if isinstance(raw, (int, float)):
        return int(raw)
    s = str(raw or "").strip()
    if not s:
        return 0
    parts = s.split(":")
    try:
        if len(parts) == 2:
            return int(parts[0]) * 60 + int(parts[1])
        if len(parts) == 3:
            return int(parts[0]) * 3600 + int(parts[1]) * 60 + int(parts[2])
        return int(float(s))
    except Exception:
        return 0


def play_num(raw) -> int:
    if isinstance(raw, (int, float)):
        return int(raw)
    s = str(raw or "")
    m = re.search(r"([\d.]+)\s*万", s)
    if m:
        return int(float(m.group(1)) * 10000)
    m = re.search(r"\d+", s)
    return int(m.group()) if m else 0


def search(keyword: str, page: int = 1) -> list[dict]:
    url = "https://api.bilibili.com/x/web-interface/search/type?" + urllib.parse.urlencode(
        {"search_type": "video", "keyword": keyword, "page": page, "order": "click"}
    )
    data = get_json(url)
    if data.get("code") != 0:
        return []
    return list((data.get("data") or {}).get("result") or [])


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--per-topic", type=int, default=24)
    ap.add_argument("--out", type=Path, default=None)
    args = ap.parse_args()

    cat = json.loads(CAT.read_text(encoding="utf-8"))
    used = {str(x.get("external_id") or "").strip() for x in cat.get("items") or [] if x.get("external_id")}
    seen = set(used)
    out_path = args.out or OUT_DIR / f"thin_topic_candidates_{date.today().strftime('%Y%m%d')}.json"

    results: list[dict] = []
    per_topic: Counter = Counter()
    for topic, queries in QUERIES.items():
        for q in queries:
            if per_topic[topic] >= args.per_topic:
                break
            try:
                hits = search(q)
            except Exception as exc:
                print("search fail", topic, q, exc)
                continue
            for h in hits:
                bvid = str(h.get("bvid") or "").strip()
                title = html.unescape(HTML_TAG.sub("", str(h.get("title") or ""))).strip()
                if not bvid.startswith("BV") or bvid in seen:
                    continue
                if REJECT.search(title) or not EN_HINT.search(title):
                    continue
                if topic == "film" and not TOPIC_HINT[topic].search(title):
                    continue
                if topic == "tech" and not TOPIC_HINT[topic].search(title):
                    continue
                if topic == "travel" and not TOPIC_HINT[topic].search(title):
                    continue
                if topic == "workplace" and not TOPIC_HINT[topic].search(title):
                    continue
                dur = parse_dur(h.get("duration"))
                if dur and (dur < 60 or dur > 1800):
                    continue
                play = play_num(h.get("play"))
                if play and play < 1500:
                    continue
                seen.add(bvid)
                results.append({
                    "topic": topic,
                    "bvid": bvid,
                    "title": title,
                    "author": h.get("author") or "",
                    "duration_sec": dur,
                    "play": play,
                    "cover_url": h.get("pic") or None,
                    "query": q,
                    "description": html.unescape(HTML_TAG.sub("", str(h.get("description") or "")))[:300],
                })
                per_topic[topic] += 1
                if per_topic[topic] >= args.per_topic:
                    break
            time.sleep(3.6)
        print(topic, per_topic[topic], flush=True)

    # 补充详情：页数、精确时长、cid（校验有效性）
    kept: list[dict] = []
    for c in results:
        try:
            d = get_json(f"https://api.bilibili.com/x/web-interface/view?bvid={c['bvid']}")
            v = d.get("data") or {}
        except Exception as exc:
            print("view fail", c["bvid"], exc)
            continue
        if not v:
            continue
        pages = v.get("pages") or []
        if len(pages) > 12:
            continue
        dur = int(v.get("duration") or c.get("duration_sec") or 0)
        c.update({
            "title": html.unescape(str(v.get("title") or c["title"])),
            "author": ((v.get("owner") or {}).get("name") or c["author"] or "").strip(),
            "duration_sec": dur,
            "pages": len(pages),
            "cover_url": v.get("pic") or c.get("cover_url"),
        })
        kept.append(c)
        time.sleep(0.5)

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    payload = {"generated_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "items": kept}
    out_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("wrote", len(kept), "→", out_path)
    print("by topic", Counter(x["topic"] for x in kept))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

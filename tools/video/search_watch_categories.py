#!/usr/bin/env python3
"""Search Bilibili for 看看 categories. Writes candidates only.

Does not edit the catalog, upload subtitles, or enqueue GPU jobs.
Run on the API host so the Bilibili cookie in services/api/.env is used:

  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/video/search_watch_categories.py \
      --used /tmp/ae_used_bvids.json --out /tmp/watch_category_candidates.json
"""

from __future__ import annotations

import argparse
import asyncio
import json
import re
import sys
from pathlib import Path

# (看看类别, 搜索时偏向的级别, 搜索词)
# 级别只是搜索倾向，字幕出来之前不算数。
QUERIES: list[tuple[str, str, str]] = [
    ("旅行", "A2", "旅行英语 日常对话"),
    ("旅行", "A2", "旅游英语口语 机场"),
    ("旅行", "A1", "机场英语 入门 对话"),
    ("旅行", "B1", "hotel English conversation"),
    ("旅行", "A2", "travel English sightseeing dialogue"),
    ("旅行", "B1", "asking for directions English travel"),
    ("旅行", "A2", "海关英语 对话"),
    ("旅行", "C1", "travel vlog English"),
    ("游戏", "A2", "我的世界 英语课"),
    ("游戏", "A2", "Minecraft English for beginners"),
    ("游戏", "B1", "游戏英语 口语"),
    ("游戏", "A1", "minecraft easy english"),
    ("游戏", "B2", "gaming English conversation"),
    ("游戏", "A2", "英文游戏 学英语"),
    ("校园", "A2", "校园英语 日常"),
    ("校园", "A2", "留学英语 对话"),
    ("校园", "A1", "校园英语 入门"),
    ("校园", "B1", "university English conversation"),
    ("校园", "B1", "classroom English dialogue"),
    ("校园", "A2", "宿舍英语 对话"),
    ("职场", "B1", "商务英语 会议"),
    ("职场", "B1", "职场英语 对话"),
    ("职场", "A2", "面试英语 口语"),
    ("职场", "B2", "business English meeting conversation"),
    ("职场", "A2", "办公室英语 入门"),
    ("职场", "B1", "job interview English practice"),
    ("科技", "B1", "科技英语 科普"),
    ("科技", "B2", "TED-Ed science English"),
    ("科技", "A2", "科普英语 入门"),
    ("科技", "C1", "tech review English"),
    ("科技", "B1", "AI explained English short"),
    ("科技", "B2", "science news English listening"),
    ("日常", "A1", "日常英语 入门 对话"),
    ("日常", "A2", "生活英语 口语"),
    ("日常", "A2", "daily English conversation"),
    ("日常", "A1", "慢速英语 日常对话"),
    ("日常", "B1", "everyday English dialogue"),
    ("日常", "A2", "英语日常情景对话"),
    ("美剧", "B1", "美剧 学英语 片段"),
    ("美剧", "B1", "Friends English shadowing"),
    ("美剧", "A2", "movie clip English learning"),
    ("美剧", "B2", "英剧 英语 听力"),
    ("美剧", "B1", "sitcom English dialogue practice"),
    ("美剧", "A2", "影视英语 片段"),
    ("演讲", "B2", "TED 英语演讲"),
    ("演讲", "B1", "TED-Ed 英语"),
    ("演讲", "C1", "TED talk English listening"),
    ("演讲", "B2", "英语演讲 精听"),
    ("演讲", "B1", "public speaking English short"),
    ("口语", "A2", "英语口语 情景对话"),
    ("口语", "A1", "英语口语 入门 跟读"),
    ("口语", "B1", "oral English conversation practice"),
    ("口语", "A2", "影子跟读 英语对话"),
    ("口语", "B1", "speak English dialogue practice"),
    ("口语", "A2", "日常口语 对话练习"),
    ("考试", "B1", "雅思 英语 听力"),
    ("考试", "B2", "托福 英语 口语"),
    ("考试", "B1", "四六级 英语 听力"),
    ("考试", "A2", "考研英语 入门"),
    ("考试", "B2", "IELTS English listening practice"),
    ("考试", "B1", "TOEFL English speaking practice"),
    ("少儿", "A1", "少儿英语 动画"),
    ("少儿", "A0", "儿童英语 启蒙"),
    ("少儿", "A1", "kids English cartoon episode"),
    ("少儿", "A1", "幼儿英语 简单对话"),
    ("少儿", "A2", "少儿英语 日常对话"),
    ("动漫", "A2", "动漫 学英语"),
    ("动漫", "B1", "anime English learning"),
    ("动漫", "A2", "动漫英语 对话"),
    ("动漫", "B1", "日本动漫 英语配音 学英语"),
    ("动漫", "A2", "anime English shadowing"),
    ("校园", "A2", "校园英语 日常"),
    ("校园", "B1", "留学日常 英语"),
    ("校园", "A2", "校园英语 口语"),
    ("日常", "A2", "生活英语 口语"),
    ("日常", "A1", "日常口语 英语对话"),
    ("日常", "A2", "日常生活 英语"),
    ("日常", "A2", "daily english conversation"),
    ("科技", "B1", "科技英语 口语"),
    ("科技", "B1", "数码英语 评测"),
    ("科技", "B2", "编程 英语 入门"),
    ("职场", "B1", "商务英语 口语"),
    ("职场", "A2", "办公英语 对话"),
    ("旅行", "A2", "旅游英语 口语"),
    ("旅行", "A2", "旅行英语 对话"),
    ("美剧", "B1", "美剧 英语 片段"),
    ("美剧", "B1", "电影 英语 精听"),
    ("少儿", "A1", "少儿英语 启蒙"),
    ("少儿", "A1", "儿童英语 动画 英语"),
    ("少儿", "A0", "儿童英语 儿歌"),
    ("动漫", "A2", "动漫英语 口语"),
    ("动漫", "B1", "动漫 英语 跟读"),
    ("演讲", "B2", "TED演讲 英语"),
    ("演讲", "B1", "英语演讲 TED"),
    ("考试", "B1", "雅思英语 听力"),
    ("考试", "B2", "托福英语 口语"),
    ("口语", "A2", "英语口语 对话"),
    ("口语", "A1", "英语跟读 入门"),
    ("美剧", "B1", "美剧 英语 口语"),
    ("美剧", "B1", "美剧精讲 英语"),
    ("美剧", "A2", "老友记 英语 听力"),
    ("美剧", "B1", "英剧 英语 片段"),
    ("美剧", "B2", "电影 英语 精听 片段"),
    ("校园", "A2", "校园生活 英语"),
    ("校园", "A2", "校园英语 口语 对话"),
    ("校园", "B1", "大学校园 英语"),
    ("校园", "A2", "留学日常 英语口语"),
    ("校园", "B1", "campus life english"),
    ("科技", "B1", "科技英语"),
    ("科技", "B1", "数码 英语"),
    ("科技", "B2", "编程 英语"),
    ("科技", "B2", "tech review english"),
    ("科技", "B1", "science news english"),
    ("日常", "A2", "生活英语 对话"),
    ("日常", "A1", "日常口语 入门"),
    ("日常", "A2", "日常生活 英语 对话"),
    ("日常", "A2", "everyday english conversation"),
    ("演讲", "B1", "TED 英语"),
    ("演讲", "B2", "英语演讲 跟读"),
    ("演讲", "B1", "TED演讲 中英"),
    ("演讲", "C1", "ted talk english"),
    ("少儿", "A1", "少儿英语"),
    ("少儿", "A0", "儿童英语"),
    ("少儿", "A1", "少儿英语 口语"),
    ("少儿", "A1", "儿童英语 动画"),
    ("少儿", "A1", "少儿英语 儿歌"),
    ("少儿", "A2", "儿童英语 对话"),
    ("动漫", "A2", "动漫英语"),
    ("动漫", "B1", "动漫 英语"),
    ("动漫", "A2", "anime english"),
    ("动漫", "B1", "动漫 学英语 对话"),
    ("动漫", "A2", "英语配音 动漫"),
    ("校园", "A2", "校园英语 听力"),
    ("校园", "A2", "校园英语 情景"),
    ("校园", "B1", "学校生活 英语"),
    ("校园", "B1", "university life english"),
    ("校园", "A2", "student life english"),
    ("校园", "B1", "high school life english"),
    ("校园", "A2", "留学日常 英语"),
    ("校园", "A2", "校园日常 英语 对话"),
    ("科技", "B1", "科技 英语 听力"),
    ("科技", "B1", "数码产品 英语"),
    ("科技", "B2", "编程英语 入门"),
    ("科技", "B2", "artificial intelligence english"),
    ("少儿", "A1", "少儿英语 故事"),
    ("少儿", "A1", "儿童英语 故事"),
    ("少儿", "A1", "少儿英语 自然拼读"),
    ("少儿", "A0", "儿童英语 启蒙"),
    ("少儿", "A1", "少儿英语 动画片"),
    ("少儿", "A1", "儿童英语 磨耳朵"),
    ("动漫", "A2", "英语动漫"),
    ("动漫", "B1", "动漫 英语配音"),
    ("动漫", "A2", "anime english dub"),
    ("动漫", "A2", "看动漫学英语"),
    ("动漫", "B1", "动漫英语 听力"),
    ("动漫", "A2", "english anime"),
    ("动漫", "B1", "动漫片段 英语"),
    ("动漫", "A2", "动漫学英语"),
    ("动漫", "A2", "看动漫学英语"),
    ("动漫", "B1", "动漫 英语 配音"),
    ("动漫", "A2", "英语动漫 学英语"),
    ("动漫", "B1", "动漫英语 口语"),
    ("动漫", "A2", "动漫 中英 英语"),
    ("动漫", "B1", "anime english learning"),
    ("动漫", "A2", "动漫 跟读 英语"),
    ("动漫", "B1", "english anime episode"),
    ("动漫", "A2", "动漫 听力 英语"),
    ("动漫", "B1", "动漫英语 字幕"),
    ("动漫", "A2", "anime english sub"),
    ("动漫", "B1", "用动漫学英语"),
]

REJECT = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话解说|"
    r"MMD|音MAD|手书|翻唱纯享|看美剧学|逐句讲解影子跟读|"
    r"西班牙语|日语|法语|德语|韩语|西语|俄语|泰语|"
    r"教会你用AI|不会英语|不用英语|中文python|工具推荐|片单|剧推荐|我花\d|盘点)",
    re.I,
)
# Must look like an English-learning video, not just a topic hit.
ENGLISH = re.compile(
    r"(english|shadowing|conversation|dialogue|listening|"
    r"英语|英文|学英语|练英语|口语|听力|跟读|单词|美音|英音)",
    re.I,
)
# Same words the 看看 chip actually matches. A title that misses these
# never shows up under that chip.
CATEGORY_OK = {
    "旅行": re.compile(r"(旅行|旅游|出行\s*vlog|travel vlog|travel|airport|hotel|sightseeing|tourism|vacation|backpack)", re.I),
    "美剧": re.compile(r"(影视|电影|美剧|英剧|剧集|movie clip|film clip|tv series|sitcom|drama series|english movie)", re.I),
    "游戏": re.compile(r"(游戏|电竞|我的世界|minecraft|麦块|gameplay|gaming|esports|speedrun|walkthrough|let's play|mine craft)", re.I),
    "校园": re.compile(r"(校园|学校生活|留学日常|campus life|dorm|high school life|university life|student life)", re.I),
    "职场": re.compile(r"(职场|商务英语|办公英语|workplace|business english|office english|meeting english|interview english)", re.I),
    "科技": re.compile(r"(科技|数码|编程|tech review|robotics|computer science|artificial intelligence|software|gadget|science news)", re.I),
    "日常": re.compile(r"(日常生活|日常口语|生活英语|daily english|daily routine|morning routine|vlog english|everyday english)", re.I),
    "演讲": re.compile(r"(ted-ed|ted talk|\bted\b|演讲|keynote|public speaking|inspirational talk)", re.I),
    "口语": re.compile(r"(口语|跟读|情景对话|oral english|dialogue practice|conversation practice|shadowing|speak english)", re.I),
    "考试": re.compile(r"(雅思|托福|四六级|考研英语|考试|ielts|toefl|cet-4|cet-6|cet4|cet6|gre verbal)", re.I),
    "少儿": re.compile(r"(少儿|儿童)"),
    "动漫": re.compile(r"(动漫|anime)", re.I),
}

# How many new videos to keep per 看看 category. Gaps vs 100 as of the review sheet.
DEFAULT_NEED = {
    "旅行": 90,
    "美剧": 96,
    "游戏": 59,
    "校园": 94,
    "职场": 88,
    "科技": 96,
    "日常": 81,
    "演讲": 92,
    "口语": 70,
    "考试": 97,
    "少儿": 99,
    "动漫": 100,
}


def _fits(category: str, title: str) -> bool:
    if REJECT.search(title) or not ENGLISH.search(title):
        return False
    pattern = CATEGORY_OK.get(category)
    return bool(pattern and pattern.search(title))


def _api_root() -> Path:
    here = Path(__file__).resolve()
    candidates = [Path("/opt/acquireenglish/services/api")]
    try:
        candidates.insert(0, here.parents[2] / "services" / "api")
    except IndexError:
        pass
    for candidate in candidates:
        if (candidate / "app").is_dir():
            return candidate
    return candidates[0]


async def _view(client, bvid: str) -> dict | None:
    for attempt in range(3):
        try:
            response = await client.get(
                "https://api.bilibili.com/x/web-interface/view",
                params={"bvid": bvid},
            )
        except Exception as exc:  # noqa: BLE001
            print(f"view retry {bvid} {attempt + 1}: {exc}", flush=True)
            await asyncio.sleep(1.2 * (attempt + 1))
            continue
        if response.status_code != 200:
            await asyncio.sleep(0.8)
            continue
        payload = response.json()
        if not isinstance(payload, dict) or payload.get("code") != 0:
            return None
        data = payload.get("data")
        return data if isinstance(data, dict) else None
    return None


def _hits_from_payload(payload: dict, *, matched_tag: str):
    from app.bilibili_search import _extract_video_rows, parse_search_result_item

    hits = []
    if not isinstance(payload, dict) or payload.get("code") != 0:
        return hits
    for row in _extract_video_rows(payload):
        hit = parse_search_result_item(row, matched_tag=matched_tag)
        if hit is not None:
            hits.append(hit)
    return hits


async def _search_page(client, keyword: str, page: int, *, matched_tag: str, cookie: str | None):
    """WBI first, then the classic type search, then the app helper on page 1.

    WBI sometimes answers code 0 with only a risk voucher and no videos.
    """
    params = {
        "search_type": "video",
        "keyword": keyword.strip(),
        "page": page,
        "page_size": 20,
        "order": "totalrank",
    }
    # all/v2 still paginates when WBI answers with only a risk voucher.
    endpoints = [
        (
            "https://api.bilibili.com/x/web-interface/search/all/v2",
            {"keyword": keyword.strip(), "page": page},
        ),
        (
            "https://api.bilibili.com/x/web-interface/wbi/search/type",
            params,
        ),
        (
            "https://api.bilibili.com/x/web-interface/search/type",
            params,
        ),
    ]
    for url, query_params in endpoints:
        try:
            response = await client.get(url, params=query_params)
        except Exception as exc:  # noqa: BLE001
            print(f"search fail {keyword} p{page}: {exc}", flush=True)
            continue
        if response.status_code != 200:
            continue
        try:
            payload = response.json()
        except Exception:  # noqa: BLE001
            continue
        hits = _hits_from_payload(payload, matched_tag=matched_tag)
        if hits:
            return hits
    if page == 1:
        from app.bilibili_search import search_bilibili_videos

        try:
            return await search_bilibili_videos(
                keyword, matched_tag=matched_tag, cookie=cookie, limit=20
            )
        except Exception as exc:  # noqa: BLE001
            print(f"search fail {keyword}: {exc}", flush=True)
    return []


async def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--used", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--per-category", type=int, default=0)
    args = parser.parse_args()

    api = _api_root()
    sys.path.insert(0, str(api))
    import os

    os.chdir(api)
    from app.config import settings
    from app.link_import import _bilibili_headers
    import httpx

    used = set(json.loads(args.used.read_text(encoding="utf-8")))
    need = dict(DEFAULT_NEED)
    if args.per_category > 0:
        need = {k: args.per_category for k in need}
    cookie = (settings.bilibili_cookie or "").strip() or None
    out: list[dict] = []
    if args.out.exists():
        try:
            loaded = json.loads(args.out.read_text(encoding="utf-8"))
            if isinstance(loaded, list):
                out = [row for row in loaded if isinstance(row, dict)]
        except json.JSONDecodeError:
            out = []
    got: dict[str, int] = {k: 0 for k in need}
    seen = set(used)
    kept: list[dict] = []
    for row in out:
        bvid = str(row.get("bvid") or "")
        category = str(row.get("category") or "")
        title = str(row.get("title") or "")
        if bvid:
            seen.add(bvid)
        if category in got and _fits(category, title):
            got[category] += 1
            kept.append(row)
    out = kept

    def _save() -> None:
        args.out.write_text(
            json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )

    async with httpx.AsyncClient(
        timeout=httpx.Timeout(25.0, connect=10.0),
        follow_redirects=True,
        headers=_bilibili_headers(cookie),
    ) as client:
        for category, level, query in QUERIES:
            if got[category] >= need[category]:
                continue
            for page in range(1, 21):
                if got[category] >= need[category]:
                    break
                hits = await _search_page(
                    client, query, page, matched_tag=category, cookie=cookie
                )
                await asyncio.sleep(0.45)
                if not hits:
                    print(f"empty {category} p{page} {query}", flush=True)
                    break
                fresh = 0
                for hit in hits:
                    if got[category] >= need[category]:
                        break
                    bvid = str(hit.bvid or "").strip()
                    title = str(hit.title or "")
                    if not bvid.startswith("BV") or bvid in seen:
                        continue
                    fresh += 1
                    if not _fits(category, title):
                        continue
                    hinted = hit.duration_sec or 0
                    if hinted and (hinted < 45 or hinted > 40 * 60):
                        continue
                    data = await _view(client, bvid)
                    await asyncio.sleep(0.2)
                    pages: list = []
                    duration = int(hinted or 0)
                    real_title = title
                    author = hit.author or ""
                    cover = hit.cover_url
                    if data:
                        pages = data.get("pages") or []
                        duration = int(data.get("duration") or duration or 0)
                        real_title = str(data.get("title") or title)
                        author = ((data.get("owner") or {}).get("name") or author)
                        cover = data.get("pic") or cover
                        if len(pages) > 30:
                            continue
                    if duration and (duration < 45 or duration > 40 * 60):
                        continue
                    if not _fits(category, real_title):
                        continue
                    seen.add(bvid)
                    got[category] += 1
                    out.append(
                        {
                            "category": category,
                            "search_level": level,
                            "query": query,
                            "bvid": bvid,
                            "title": real_title,
                            "author": author,
                            "duration_sec": duration,
                            "pages": len(pages) or 1,
                            "cover_url": cover,
                            "watch_url": f"https://www.bilibili.com/video/{bvid}",
                            "level_status": "unconfirmed",
                        }
                    )
                    _save()
                    print(
                        f"{category} {got[category]}/{need[category]} {bvid} {real_title[:48]}",
                        flush=True,
                    )
                if fresh == 0:
                    break

    _save()
    print("COUNTS", json.dumps(got, ensure_ascii=False))
    print(f"wrote {len(out)} -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))

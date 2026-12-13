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
# 宽词放前面：按播放排序时，高播放高点赞的片子先出现。
QUERIES: list[tuple[str, str, str]] = [
    ("口语", "A2", "英语口语"),
    ("口语", "A1", "英语跟读"),
    ("考试", "B1", "雅思"),
    ("考试", "B2", "托福"),
    ("演讲", "B2", "TED"),
    ("演讲", "B1", "英语演讲"),
    ("日常", "A2", "日常英语"),
    ("日常", "A1", "生活英语"),
    ("旅行", "A2", "旅行英语"),
    ("旅行", "A2", "旅游英语"),
    ("美剧", "B1", "美剧学英语"),
    ("美剧", "B1", "老友记 英语"),
    ("动漫", "A2", "动漫学英语"),
    ("职场", "B1", "商务英语"),
    ("科技", "B1", "科技英语"),
    ("校园", "A2", "校园英语"),
    ("游戏", "B1", "游戏学英语"),
    # 少儿先搜热门卡通，不要用「少儿英语对话」把名额占满。
    ("少儿", "A1", "小猪佩奇 英语"),
    ("少儿", "A1", "小猪佩奇 英文版"),
    ("少儿", "A1", "Peppa Pig English"),
    ("少儿", "A1", "汪汪队立大功 英语"),
    ("少儿", "A1", "汪汪队 英文"),
    ("少儿", "A1", "Paw Patrol English"),
    ("少儿", "A1", "Wow English"),
    ("少儿", "A1", "布鲁伊 英语"),
    ("少儿", "A1", "Bluey English"),
    ("少儿", "A1", "海底小纵队 英语"),
    ("少儿", "A1", "小羊肖恩 英语"),
    ("少儿", "A1", "爱探险的朵拉 英语"),
    ("少儿", "A1", "Super Simple Songs"),
    ("少儿", "A0", "Cocomelon 英语"),
    ("少儿", "A1", "睡衣小英雄 英语"),
    # 游戏先搜 3A 和排行，我的世界单独限量。
    ("游戏", "B1", "适合学英语的游戏 排行"),
    ("游戏", "B1", "游戏学英语 排行榜"),
    ("游戏", "B1", "塞尔达 英语"),
    ("游戏", "B1", "塞尔达传说 英配"),
    ("游戏", "B1", "王国之泪 英语"),
    ("游戏", "B1", "艾尔登法环 英语"),
    ("游戏", "B1", "荒野大镖客 英语"),
    ("游戏", "B1", "生化危机 英语 游戏"),
    ("游戏", "A2", "星露谷物语 英语"),
    ("游戏", "A2", "动物森友会 英语"),
    ("游戏", "A2", "马里奥 英语 游戏"),
    ("游戏", "B1", "只狼 英语"),
    ("游戏", "B1", "巫师3 英语"),
    ("游戏", "B1", "霍格沃茨 英语"),
    ("游戏", "B1", "宝可梦 英语"),
    ("游戏", "B1", "怪物猎人 英语"),
    ("游戏", "A2", "双人成行 英语"),
    ("游戏", "B1", "最终幻想 英语"),
    ("游戏", "B1", "GTA 英语 游戏"),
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
    r"英语|英文|英配|学英语|练英语|口语|听力|跟读|单词|美音|英音)",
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
    "少儿": re.compile(r"(少儿|儿童|小猪佩奇|粉红猪小妹|peppa|汪汪队|paw patrol|wow\s*english|布鲁伊|bluey|海底小纵队|octonauts|小羊肖恩|shaun the sheep|爱探险的朵拉|dora the explorer|super simple songs|cocomelon|睡衣小英雄)", re.I),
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


FOLLOW = re.compile(
    r"(volka|bob the canadian|learn english with bob|bob canadian)",
    re.I,
)
COMPILATION = re.compile(r"(合集|全集|全\s*\d+\s*集|共\s*\d+\s*集|\d+\s*集全|打包|系列合集)")
MINECRAFT = re.compile(r"(我的世界|minecraft|麦块|mine craft)", re.I)
KIDS_SHOWS: list[tuple[str, re.Pattern[str]]] = [
    ("peppa", re.compile(r"(小猪佩奇|粉红猪小妹|peppa)", re.I)),
    ("paw", re.compile(r"(汪汪队|paw patrol)", re.I)),
    ("wow", re.compile(r"wow\s*english", re.I)),
    ("bluey", re.compile(r"(布鲁伊|bluey)", re.I)),
    ("octonauts", re.compile(r"(海底小纵队|octonauts)", re.I)),
    ("shaun", re.compile(r"(小羊肖恩|shaun the sheep)", re.I)),
    ("dora", re.compile(r"(爱探险的朵拉|dora the explorer)", re.I)),
    ("sss", re.compile(r"super simple songs", re.I)),
    ("cocomelon", re.compile(r"(cocomelon|可可瓜)", re.I)),
    ("pjmasks", re.compile(r"(睡衣小英雄|pj masks)", re.I)),
]
AAA_GAMES: list[tuple[str, re.Pattern[str]]] = [
    ("zelda", re.compile(r"(塞尔达|旷野之息|王国之泪|zelda|tears of the kingdom|breath of the wild)", re.I)),
    ("elden", re.compile(r"(艾尔登法环|elden ring)", re.I)),
    ("rdr", re.compile(r"(荒野大镖客|red dead)", re.I)),
    ("re", re.compile(r"(生化危机|resident evil)", re.I)),
    ("stardew", re.compile(r"(星露谷|stardew)", re.I)),
    ("ac", re.compile(r"(动物森友会|animal crossing|集合啦)", re.I)),
    ("mario", re.compile(r"(马里奥|\bmario\b)", re.I)),
    ("sekiro", re.compile(r"(只狼|sekiro)", re.I)),
    ("witcher", re.compile(r"(巫师\s*3|the witcher)", re.I)),
    ("hogwarts", re.compile(r"(霍格沃茨|hogwarts)", re.I)),
    ("gta", re.compile(r"(\bgta\b|侠盗猎车)", re.I)),
    ("pokemon", re.compile(r"(宝可梦|pokemon)", re.I)),
    ("hunter", re.compile(r"(怪物猎人|monster hunter)", re.I)),
    ("ff", re.compile(r"(最终幻想|final fantasy)", re.I)),
    ("ittakes", re.compile(r"(双人成行|it takes two)", re.I)),
]
# 我的世界和泛泛的「玩游戏学英语」不能再占满整个游戏类。
MC_CAP = 12
GENERIC_GAME_CAP = 15
GENERIC_KIDS_CAP = 8
AUTHOR_CAP = 8
SHOW_CAP = 8
# 播放不到 1 万、点赞不到 1000 的不进片单。
MIN_PLAY = 10_000
MIN_LIKE = 1_000


def _show_key(title: str, table: list[tuple[str, re.Pattern[str]]]) -> str:
    for key, pattern in table:
        if pattern.search(title):
            return key
    return ""


def _kind(category: str, title: str, author: str = "") -> str:
    """Why this title belongs in the category, or empty when it should be dropped.

    Named cartoons and 3A games outrank generic lessons. Compilations do not
    count, except a named kids show that only exists on Bilibili as one pack.
    Volka / Bob stay out of these quotas.
    """
    blob = f"{title} {author}"
    if FOLLOW.search(blob) or REJECT.search(title):
        return ""
    kids_show = _show_key(title, KIDS_SHOWS) if category == "少儿" else ""
    if category == "少儿" and kids_show:
        # 讲佩奇、给佩奇打分、挑战背完，都不是这部卡通本身。
        if re.search(r"(为什么|不适合|请停止|相当于|吐槽|挑战\s*\d+\s*天|背完|推荐|排行|解析|测评)", title):
            return ""
        if not re.search(r"(英文版|英配|第\s*\d+|episode|season|季|字幕|english)", title, re.I):
            return ""
        return "show"
    if not ENGLISH.search(title):
        return ""
    if COMPILATION.search(title):
        return ""
    if category == "游戏":
        if MINECRAFT.search(title):
            return "mc"
        if _show_key(title, AAA_GAMES):
            return "aaa"
        pattern = CATEGORY_OK["游戏"]
        return "generic" if pattern.search(title) else ""
    if category == "少儿":
        pattern = CATEGORY_OK["少儿"]
        return "generic" if pattern.search(title) else ""
    pattern = CATEGORY_OK.get(category)
    if pattern and pattern.search(title):
        return "generic"
    return ""


def _fits(category: str, title: str, author: str = "") -> bool:
    return bool(_kind(category, title, author))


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


def _play_count(row: dict) -> int:
    raw = row.get("play")
    if raw is None and isinstance(row.get("stat"), dict):
        raw = row["stat"].get("view")
    if raw is None:
        raw = row.get("view")
    if isinstance(raw, str):
        text = raw.replace(",", "").strip()
        if text.endswith("万"):
            try:
                return int(float(text[:-1]) * 10000)
            except ValueError:
                return 0
        raw = text
    try:
        return int(raw or 0)
    except (TypeError, ValueError):
        return 0


def _hits_from_payload(payload: dict, *, matched_tag: str):
    from app.bilibili_search import _extract_video_rows, parse_search_result_item

    hits = []
    if not isinstance(payload, dict) or payload.get("code") != 0:
        return hits
    for row in _extract_video_rows(payload):
        hit = parse_search_result_item(row, matched_tag=matched_tag)
        if hit is not None:
            hits.append((_play_count(row), _like_count(row), hit))
    hits.sort(key=lambda item: item[0], reverse=True)
    return hits


def _like_count(row: dict) -> int:
    raw = row.get("like")
    if raw is None and isinstance(row.get("stat"), dict):
        raw = row["stat"].get("like")
    try:
        return int(raw or 0)
    except (TypeError, ValueError):
        return 0


def _engagement(play: int, like: int) -> int:
    """播放量为主，点赞量放大后一起比。点赞通常远小于播放。"""
    return int(play or 0) + int(like or 0) * 40


def _hot_enough(play: int, like: int) -> bool:
    return int(play or 0) >= MIN_PLAY and int(like or 0) >= MIN_LIKE


def _stat_pair(data: dict | None, play_hint: int = 0) -> tuple[int, int]:
    stat = data.get("stat") if isinstance(data, dict) and isinstance(data.get("stat"), dict) else {}
    view = int(stat.get("view") or play_hint or 0)
    like = int(stat.get("like") or 0)
    return view, like


async def _search_page(
    client,
    keyword: str,
    page: int,
    *,
    matched_tag: str,
    cookie: str | None,
    order: str = "click",
):
    """WBI first, then the classic type search, then the app helper on page 1.

    WBI sometimes answers code 0 with only a risk voucher and no videos.
    """
    params = {
        "search_type": "video",
        "keyword": keyword.strip(),
        "page": page,
        "page_size": 20,
        "order": order,
    }
    # all/v2 still paginates when WBI answers with only a risk voucher.
    endpoints = [
        (
            "https://api.bilibili.com/x/web-interface/search/all/v2",
            {"keyword": keyword.strip(), "page": page, "order": order},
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
            found = await search_bilibili_videos(
                keyword, matched_tag=matched_tag, cookie=cookie, limit=20
            )
            return [(0, 0, hit) for hit in found]
        except Exception as exc:  # noqa: BLE001
            print(f"search fail {keyword}: {exc}", flush=True)
    return []


async def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--used", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--per-category", type=int, default=0)
    parser.add_argument(
        "--popular",
        action="store_true",
        help="只留播放≥1万且点赞≥1000的片子，并按播放和点赞重选",
    )
    parser.add_argument("--pages", type=int, default=0)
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
    counts = {
        "mc": 0,
        "generic_game": 0,
        "generic_kids": 0,
        "author": {},
        "show": {},
    }

    def _room(category: str, kind: str, title: str, author: str) -> bool:
        if kind == "mc" and counts["mc"] >= MC_CAP:
            return False
        if category == "游戏" and kind == "generic" and counts["generic_game"] >= GENERIC_GAME_CAP:
            return False
        if category == "少儿" and kind == "generic" and counts["generic_kids"] >= GENERIC_KIDS_CAP:
            return False
        author_key = (category, author.strip().lower())
        if author.strip() and counts["author"].get(author_key, 0) >= AUTHOR_CAP:
            return False
        show = ""
        if category == "少儿":
            show = _show_key(title, KIDS_SHOWS)
        elif kind == "aaa":
            show = _show_key(title, AAA_GAMES)
        elif kind == "mc":
            show = "minecraft"
        if show and counts["show"].get((category, show), 0) >= SHOW_CAP:
            return False
        return True

    def _take(category: str, kind: str, title: str, author: str) -> None:
        if kind == "mc":
            counts["mc"] += 1
        elif category == "游戏" and kind == "generic":
            counts["generic_game"] += 1
        elif category == "少儿" and kind == "generic":
            counts["generic_kids"] += 1
        author_key = (category, author.strip().lower())
        if author.strip():
            counts["author"][author_key] = counts["author"].get(author_key, 0) + 1
        show = ""
        if category == "少儿":
            show = _show_key(title, KIDS_SHOWS)
        elif kind == "aaa":
            show = _show_key(title, AAA_GAMES)
        elif kind == "mc":
            show = "minecraft"
        if show:
            counts["show"][(category, show)] = counts["show"].get((category, show), 0) + 1

    kind_rank = {"show": 0, "aaa": 0, "generic": 1, "mc": 2}
    ranked_rows = []
    for row in out:
        category = str(row.get("category") or "")
        title = str(row.get("title") or "")
        author = str(row.get("author") or "")
        kind = _kind(category, title, author)
        if category not in got or not kind:
            continue
        if args.popular and not _hot_enough(int(row.get("play") or 0), int(row.get("like") or 0)):
            continue
        ranked_rows.append((
            -_engagement(row.get("play"), row.get("like")),
            kind_rank.get(kind, 9),
            row,
            kind,
        ))
    ranked_rows.sort(key=lambda item: (item[0], item[1]))
    kept: list[dict] = []
    for _, _, row, kind in ranked_rows:
        category = str(row.get("category") or "")
        title = str(row.get("title") or "")
        author = str(row.get("author") or "")
        bvid = str(row.get("bvid") or "")
        if args.popular:
            # 作者上限和名额留到搜完，按播放和点赞一起重排。
            if bvid:
                seen.add(bvid)
            row["pick"] = kind
            kept.append(row)
            continue
        if got[category] >= need[category] or not _room(category, kind, title, author):
            continue
        if bvid:
            seen.add(bvid)
        got[category] += 1
        _take(category, kind, title, author)
        row["pick"] = kind
        kept.append(row)
    out = kept
    if args.popular:
        print(f"kept hot {len(out)}", flush=True)

    def _save() -> None:
        args.out.write_text(
            json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )

    page_limit = args.pages or (5 if args.popular else 20)
    pool_extra: list[dict] = []
    extra_n: dict[str, int] = {k: 0 for k in need}

    async with httpx.AsyncClient(
        timeout=httpx.Timeout(25.0, connect=10.0),
        follow_redirects=True,
        headers=_bilibili_headers(cookie),
    ) as client:
        if args.popular:
            print(f"backfill stats {len(out)}", flush=True)
            for i, row in enumerate(out):
                if row.get("like") is not None and int(row.get("play") or 0) > 0:
                    continue
                data = await _view(client, str(row.get("bvid") or ""))
                await asyncio.sleep(0.12)
                views, likes = _stat_pair(data, int(row.get("play") or 0))
                row["play"] = views
                row["like"] = likes
                if i % 50 == 0:
                    _save()
                    print(f"stats {i} play={views} like={likes}", flush=True)
            _save()

        seen_queries: set[tuple[str, str]] = set()
        for category, level, query in QUERIES:
            query_key = (category, query.strip().lower())
            if query_key in seen_queries:
                continue
            seen_queries.add(query_key)
            if got[category] >= need[category] and not args.popular:
                continue
            if not args.popular:
                capped_show = _show_key(query, KIDS_SHOWS) or _show_key(query, AAA_GAMES)
                if capped_show and counts["show"].get((category, capped_show), 0) >= SHOW_CAP:
                    continue
                if category == "游戏" and MINECRAFT.search(query) and counts["mc"] >= MC_CAP:
                    continue
            cold_pages = 0
            for page in range(1, page_limit + 1):
                if got[category] >= need[category] and not args.popular:
                    break
                hits = await _search_page(
                    client, query, page, matched_tag=category, cookie=cookie
                )
                await asyncio.sleep(0.35)
                if not hits:
                    print(f"empty {category} p{page} {query}", flush=True)
                    break
                if args.popular:
                    # 播放排序不稳定，连续两页都没有过万播放再停。
                    page_has_play = any(int(play or 0) >= MIN_PLAY for play, _like, _hit in hits)
                    if page_has_play:
                        cold_pages = 0
                    else:
                        cold_pages += 1
                        if cold_pages >= 2:
                            print(f"cold {category} p{page} {query}", flush=True)
                            break
                fresh = 0
                for play, like_hint, hit in hits:
                    if got[category] >= need[category] and not args.popular:
                        break
                    play_n = int(play or 0)
                    like_n = int(like_hint or 0)
                    if args.popular and play_n < MIN_PLAY:
                        continue
                    if args.popular and like_n > 0 and like_n < MIN_LIKE:
                        continue
                    bvid = str(hit.bvid or "").strip()
                    title = str(hit.title or "")
                    if not bvid.startswith("BV") or bvid in seen:
                        continue
                    fresh += 1
                    early_kind = _kind(category, title, hit.author or "")
                    if not early_kind:
                        continue
                    replacing = args.popular and got[category] >= need[category]
                    if not args.popular and not _room(category, early_kind, title, hit.author or ""):
                        continue
                    if replacing and play_n > 0:
                        worst_play = min(
                            (
                                int(row.get("play") or 0)
                                for row in out
                                if row.get("category") == category
                            ),
                            default=0,
                        )
                        if play_n < MIN_PLAY or play_n <= worst_play:
                            continue
                    hinted = hit.duration_sec or 0
                    if hinted and (hinted < 45 or hinted > 40 * 60):
                        continue
                    pages: list = []
                    duration = int(hinted or 0)
                    real_title = title
                    author = hit.author or ""
                    cover = hit.cover_url
                    # 播放、点赞、时长在搜索结果里已经有。过线的片子不再逐条打开，避免查看接口拖死。
                    use_search_stats = (
                        args.popular
                        and play_n >= MIN_PLAY
                        and like_n >= MIN_LIKE
                        and duration > 0
                    )
                    if use_search_stats:
                        views, likes = play_n, like_n
                        data = None
                    else:
                        data = await _view(client, bvid)
                        await asyncio.sleep(0.2)
                        views, likes = _stat_pair(data, play_n)
                        if data is None and like_n > 0:
                            likes = like_n
                    if data:
                        pages = data.get("pages") or []
                        duration = int(data.get("duration") or duration or 0)
                        real_title = str(data.get("title") or title)
                        author = ((data.get("owner") or {}).get("name") or author)
                        cover = data.get("pic") or cover
                    kind = _kind(category, real_title, author)
                    if not kind:
                        continue
                    if args.popular and not _hot_enough(views, likes):
                        continue
                    # 合集不占名额。热门卡通经常只有一整包，那种保留。
                    if kind != "show" and len(pages) > 3:
                        continue
                    if duration and (duration < 45 or duration > 40 * 60):
                        continue
                    row_out = {
                        "category": category,
                        "search_level": level,
                        "query": query,
                        "bvid": bvid,
                        "title": real_title,
                        "author": author,
                        "duration_sec": duration,
                        "pages": len(pages) or 1,
                        "play": views,
                        "like": likes,
                        "pick": kind,
                        "cover_url": cover,
                        "watch_url": f"https://www.bilibili.com/video/{bvid}",
                        "level_status": "unconfirmed",
                    }
                    if args.popular:
                        seen.add(bvid)
                        pool_extra.append(row_out)
                        same = [row for row in pool_extra if row.get("category") == category]
                        if len(same) > 120:
                            same.sort(
                                key=lambda row: _engagement(row.get("play"), row.get("like")),
                                reverse=True,
                            )
                            drop = {id(row) for row in same[120:]}
                            pool_extra[:] = [row for row in pool_extra if id(row) not in drop]
                        extra_n[category] = sum(
                            1 for row in pool_extra if row.get("category") == category
                        )
                        print(
                            f"hot {category} {extra_n[category]} play={views} like={likes} {real_title[:40]}",
                            flush=True,
                        )
                        continue
                    if replacing:
                        worst = min(
                            (
                                _engagement(row.get("play"), row.get("like"))
                                for row in out
                                if row.get("category") == category
                            ),
                            default=0,
                        )
                        if _engagement(views, likes) <= worst:
                            continue
                        seen.add(bvid)
                        pool_extra.append(row_out)
                        same = [row for row in pool_extra if row.get("category") == category]
                        if len(same) > 40:
                            same.sort(
                                key=lambda row: _engagement(row.get("play"), row.get("like")),
                                reverse=True,
                            )
                            drop = {id(row) for row in same[40:]}
                            pool_extra[:] = [row for row in pool_extra if id(row) not in drop]
                        extra_n[category] = sum(1 for row in pool_extra if row.get("category") == category)
                        print(
                            f"better {category} play={views} like={likes} {real_title[:40]}",
                            flush=True,
                        )
                        continue
                    if not _room(category, kind, real_title, author):
                        continue
                    seen.add(bvid)
                    got[category] += 1
                    _take(category, kind, real_title, author)
                    out.append(row_out)
                    _save()
                    print(
                        f"{category} {got[category]}/{need[category]} {bvid} {real_title[:48]}",
                        flush=True,
                    )
                if fresh == 0 and not args.popular:
                    break

    if args.popular:
        print(f"reselect extras {len(pool_extra)} kept {len(out)}", flush=True)
        pool = out + pool_extra
        counts["mc"] = 0
        counts["generic_game"] = 0
        counts["generic_kids"] = 0
        counts["author"] = {}
        counts["show"] = {}
        for key in got:
            got[key] = 0
        ranked = []
        for row in pool:
            category = str(row.get("category") or "")
            title = str(row.get("title") or "")
            author = str(row.get("author") or "")
            kind = _kind(category, title, author)
            if category not in got or not kind:
                continue
            if not _hot_enough(int(row.get("play") or 0), int(row.get("like") or 0)):
                continue
            ranked.append(
                (
                    -_engagement(row.get("play"), row.get("like")),
                    kind_rank.get(kind, 9),
                    row,
                    kind,
                )
            )
        ranked.sort(key=lambda item: (item[0], item[1]))
        kept = []
        seen_keep: set[str] = set()
        for _, _, row, kind in ranked:
            category = str(row.get("category") or "")
            title = str(row.get("title") or "")
            author = str(row.get("author") or "")
            bvid = str(row.get("bvid") or "")
            if bvid in seen_keep:
                continue
            if got[category] >= need[category] or not _room(category, kind, title, author):
                continue
            seen_keep.add(bvid)
            got[category] += 1
            _take(category, kind, title, author)
            row["pick"] = kind
            kept.append(row)
        out = kept

    _save()
    print("COUNTS", json.dumps(got, ensure_ascii=False))
    print(f"wrote {len(out)} -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))

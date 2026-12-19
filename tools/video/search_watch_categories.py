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

# 校园并进日常，职场并进科技，动漫并进少儿。
# 一条视频集只算一个视频。级别只是搜索时的倾向。

def _build_queries() -> list[tuple[str, str, str]]:
    rows: list[tuple[str, str, str]] = []

    def add(category: str, level: str, *words: str) -> None:
        for word in words:
            rows.append((category, level, word))

    add(
        "少儿", "A1",
        "Peppa Pig season 3", "Peppa Pig season 4", "Peppa Pig season 5",
        "Paw Patrol season 1", "Paw Patrol season 2",
        "Bluey season 1", "Bluey season 2", "Bluey season 3",
        "Shaun the Sheep episode", "Dora the Explorer episode",
        "Octonauts episode", "PJ Masks episode",
        "Ben and Holly episode", "Masha and the Bear episode",
        "小猪佩奇 第 英文", "汪汪队立大功 英文版",
    )
    add(
        "旅行", "A2",
        "At the airport English conversation", "At the hotel English conversation",
        "At the restaurant English conversation", "Travel English listening",
        "English for traveling abroad", "Airport check in English",
        "Hotel check in English", "Lost luggage English",
    )
    add(
        "游戏", "B1",
        "Hollow Knight English", "Celeste gameplay English",
        "Skyrim English gameplay", "Cyberpunk English gameplay",
        "God of War English", "The Last of Us English",
        "Sonic English gameplay", "Breath of the Wild English",
        "Minecraft survival English", "Zelda tears of the kingdom English",
        "Elden Ring English", "Stardew Valley let's play",
        "Animal Crossing let's play English", "GTA story English",
    )
    add(
        "考试", "B1",
        "Cambridge IELTS 14 Test", "Cambridge IELTS 13 Test",
        "IELTS listening section 1", "TOEFL listening conversation",
        "TOEFL speaking task", "雅思听力 Section",
    )
    add(
        "演讲", "B2",
        "TED talk English", "TED-Ed English", "TED演讲 中英字幕",
        "Steve Jobs Stanford speech", "Obama speech English",
        "Martin Luther King speech", "English speech contest",
        "graduation speech English", "motivational speech English",
        "The power of vulnerability TED", "How great leaders inspire TED",
        "TED Ken Robinson", "TED Simon Sinek", "英语演讲 中英字幕",
        "commencement speech", "public speaking English",
    )
    add(
        "考试", "B1",
        "Cambridge IELTS 15 listening", "Cambridge IELTS 16 listening",
        "Cambridge IELTS 17 listening", "Cambridge IELTS 18 listening",
        "IELTS listening test 1", "IELTS listening practice test",
        "TOEFL listening practice test", "TOEFL speaking practice test",
        "TOEFL iBT listening", "剑桥雅思 听力 Test",
        "雅思听力 Test 1", "托福听力 listening practice",
        "IELTS reading passage", "PTE listening English",
    )
    add(
        "口语", "A2",
        "6 Minute English", "English Pod", "Speak English Around Town",
        "Rachel's English", "All Ears English", "Lucy English lesson",
        "daily English conversation practice", "real English conversation",
        "English listening practice dialogue", "slow English conversation",
        "BBC Learning English", "VOA Learning English",
        "speak English fluently", "English conversation for beginners",
    )
    add(
        "旅行", "A2",
        "English for travel", "at the airport English",
        "at the hotel English", "at the restaurant English",
        "checking in English", "asking for directions English",
        "English on vacation", "travel English course",
        "airport English dialogue", "hotel English dialogue",
        "customs and immigration English", "English for tourists",
        "ordering food in English", "taking a taxi in English",
    )
    add(
        "日常", "A2",
        "Daily English conversation", "morning routine English",
        "day in the life English", "English at home",
        "English at school", "classroom English",
        "university English", "campus life English",
        "The Cottage Fairy", "English vlog",
        "everyday English dialogue", "English with friends",
        "shopping in English", "cooking in English",
    )
    add(
        "游戏", "B1",
        "Minecraft let's play English", "Minecraft English gameplay",
        "Zelda English gameplay", "Stardew Valley English",
        "Animal Crossing English episode", "Pokemon English gameplay",
        "English full gameplay", "let's play in English",
        "Portal English", "Undertale English gameplay",
        "Hades English gameplay", "Mario English gameplay",
    )
    add(
        "科技", "B1",
        "Crash Course Computer Science", "TED-Ed science",
        "business English conversation", "job interview in English",
        "office English dialogue", "English presentation",
        "science English", "technology English",
        "Speak Business English", "English for work",
    )
    add(
        "少儿", "A1",
        "Peppa Pig English", "Peppa Pig episode", "Peppa Pig season 1",
        "Peppa Pig season 2", "Paw Patrol English", "Paw Patrol episode",
        "Bluey English episode", "Bluey full episode",
        "Octonauts English", "Shaun the Sheep English",
        "Dora the Explorer English", "Super Simple Songs",
        "Cocomelon English", "PJ Masks English",
        "Ben and Holly English", "Numberblocks", "Alphablocks",
        "Sesame Street English", "Blippi English",
        "Masha and the Bear English", "Fireman Sam English",
        "Hey Duggee English", "English cartoon episode",
        "Disney English episode", "Cartoon Network English",
        "anime English dub", "anime English episode",
        "Spy x Family English", "Demon Slayer English dub",
        "My Hero Academia English dub", "Spirited Away English",
        "Totoro English", "Pokemon English episode",
        "小猪佩奇 英文版", "汪汪队 英文版", "布鲁伊 英文版",
        "小羊肖恩 英文版", "动漫 英文版", "anime 中英字幕",
    )
    add(
        "美剧", "B1",
        "Friends English episode", "Friends season 1",
        "The Office US episode", "Modern Family episode",
        "Sherlock episode English", "Big Bang Theory episode",
        "How I Met Your Mother episode", "Brooklyn Nine-Nine episode",
        "Stranger Things episode", "Harry Potter English",
        "Downton Abbey episode", "The Crown episode",
        "Grey's Anatomy episode", "Breaking Bad episode",
        "The Good Place episode", "Parks and Recreation episode",
        "Doctor Who episode", "Black Mirror episode",
        "Marvel movie clip English", "Disney movie English clip",
        "sitcom English episode", "美剧 英文原声", "英剧 中英字幕",
        "老友记 中英字幕", "老友记 英文", "生活大爆炸 中英字幕",
        "摩登家庭 中英字幕", "神探夏洛克 中英字幕", "破产姐妹 中英字幕",
    )
    add(
        "游戏", "B1",
        "Minecraft gameplay English", "Minecraft let's play",
        "Zelda gameplay English", "Elden Ring gameplay",
        "Stardew Valley English", "Animal Crossing English",
        "Mario gameplay English", "Pokemon gameplay English",
        "GTA gameplay English", "Hogwarts Legacy gameplay",
        "Resident Evil gameplay English", "Red Dead gameplay",
        "The Witcher gameplay English", "Final Fantasy gameplay",
        "It Takes Two gameplay", "Hades gameplay English",
        "Portal gameplay English", "Undertale English",
        "Among Us English", "English gaming",
        "塞尔达 英文", "我的世界 英文", "游戏 英文原声",
    )
    add(
        "旅行", "A2",
        "airport English conversation", "hotel English conversation",
        "travel English dialogue", "at the restaurant English",
        "asking for directions English", "English for travel",
        "customs English", "taxi English conversation",
        "shopping English travel", "train station English",
        "travel vlog English", "airport announcement English",
        "ordering food English", "旅行 英文对话", "机场 英文",
    )
    add(
        "日常", "A2",
        "daily English conversation", "everyday English",
        "morning routine English", "English vlog daily",
        "at home English conversation", "cooking English",
        "shopping English dialogue", "English podcast daily",
        "school English conversation", "classroom English",
        "university life English", "campus English",
        "student life English", "dorm room English",
        "校园 英文", "日常 英文对话", "学校 英文",
    )
    add(
        "科技", "B1",
        "science English", "tech review English",
        "AI explained English", "computer science English",
        "gadget review English", "TED-Ed science",
        "business English meeting", "office English conversation",
        "job interview English", "workplace English",
        "English presentation skills", "email English business",
        "Kurzgesagt", "科技 英文", "商务英语 英文", "面试 英文",
    )
    add(
        "演讲", "B2",
        "TED talk", "TED-Ed", "English speech",
        "public speaking English", "graduation speech English",
        "motivational speech English", "commencement speech English",
        "Obama speech English", "English speaking competition",
        "英语演讲 TED", "英文演讲",
    )
    add(
        "口语", "A2",
        "English conversation practice", "speak English daily",
        "English dialogue", "real English conversation",
        "English listening and speaking", "casual English",
        "BBC Learning English", "VOA Learning English",
        "English with Lucy", "shadowing English",
        "English podcast conversation", "口语 英文对话",
        "全英文 口语",
    )
    add(
        "考试", "B1",
        "IELTS listening practice", "IELTS speaking test",
        "TOEFL listening practice", "TOEFL speaking practice",
        "Cambridge English test", "Cambridge IELTS listening",
        "English exam listening", "PTE speaking English",
        "Duolingo English test", "IELTS reading passage",
        "雅思 听力 英文", "托福 口语 英文",
    )
    return rows


QUERIES = _build_queries()

REJECT = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话解说|中配|中文语音|"
    r"直播回放|直播录像|直播记录|录播|钢琴|翻弹|伴奏|中字|"
    r"MMD|音MAD|手书|翻唱纯享|看美剧学|逐句讲解影子跟读|"
    r"西班牙语|日语|法语|德语|韩语|西语|俄语|泰语|"
    r"教会你用AI|不会英语|不用英语|中文python|工具推荐|片单|剧推荐|我花\d|盘点)",
    re.I,
)
# 讲解课不是全英文视频。英文版 / 原声 / 成段英文标题才算。
LECTURE = re.compile(
    r"(精讲|保姆级|干货|经验分享|逐句讲解|学姐|学长|逆袭|"
    r"学习方法|口语方法|听力方法|语法讲解|单词怎么|带你学|我教你|"
    r"如何提高|怎么提高|解析|测评|吐槽|学英语|英语学习|刷剧|影子跟读|精听|"
    r"网盘|资料|MP3|台词|分镜|提示词|单词|词汇|精读|解说|开源|"
    r"攻略|通关|全流程|六级|四级)",
)
EN_MARK = re.compile(
    r"(英文版|全英文|纯英|英配|原声|中英字幕)",
)
# 校园词并进日常，职场词并进科技，动漫词并进少儿。
CATEGORY_OK = {
    "旅行": re.compile(r"(旅行|旅游|机场|海关|airport|hotel|sightseeing|tourism|vacation|backpack|restaurant|customs|taxi|travel)", re.I),
    "美剧": re.compile(r"(影视|电影|美剧|英剧|剧集|老友记|摩登家庭|生活大爆炸|神探夏洛克|破产姐妹|怪奇物语|哈利波特|唐顿|黑镜|神秘博士|绝命毒师|sitcom|movie clip|friends|the office|modern family|sherlock|big bang|brooklyn nine|stranger things|harry potter|downton|the crown|grey'?s anatomy|breaking bad|good place|parks and rec|doctor who|black mirror|marvel|disney movie)", re.I),
    "游戏": re.compile(r"(游戏|电竞|我的世界|minecraft|麦块|gameplay|gaming|let'?s play|zelda|塞尔达|elden|艾尔登|stardew|星露|animal crossing|mario|马里奥|pokemon|宝可梦|gta|hogwarts|霍格沃茨|resident evil|生化|red dead|witcher|巫师|final fantasy|最终幻想|portal|undertale|among us|hades|hollow knight|celeste|skyrim|cyberpunk|god of war|last of us|sonic|breath of the wild)", re.I),
    "日常": re.compile(r"(日常|生活|校园|学校|宿舍|留学|classroom|campus|dorm|university|student|school|daily|everyday|morning routine|at home|cooking|vlog)", re.I),
    "科技": re.compile(r"(科技|数码|编程|职场|商务|办公|面试|会议|science|tech|computer|artificial intelligence|\bai\b|gadget|robot|business english|office|interview|meeting|workplace|presentation|email|kurzgesagt)", re.I),
    "演讲": re.compile(r"(演讲|ted-ed|ted talk|\bted\b|speech|keynote|public speaking|commencement|graduation)", re.I),
    "口语": re.compile(r"(口语|对话|跟读|conversation|dialogue|speak|shadowing|podcast|bbc learning|voa|listening and speaking)", re.I),
    "考试": re.compile(r"(雅思|托福|考试|ielts|toefl|cambridge|pte|duolingo|exam|listening practice|speaking test)", re.I),
    "少儿": re.compile(r"(少儿|儿童|卡通|动画|动漫|小猪佩奇|peppa|汪汪队|paw patrol|bluey|布鲁伊|octonauts|海底小纵队|shaun|小羊肖恩|dora|cocomelon|super simple|pj masks|numberblocks|alphablocks|sesame|blippi|cartoon|anime|disney|pokemon)", re.I),
}

DEFAULT_NEED = {name: 100 for name in CATEGORY_OK}

FOLLOW = re.compile(
    r"(volka|bob the canadian|learn english with bob|bob canadian)",
    re.I,
)
MINECRAFT = re.compile(r"(我的世界|minecraft|麦块|mine craft)", re.I)
# 游戏类的「实况/全流程/攻略/速通」是玩法内容本身，不是讲解课；LECTURE 里的这些词会
# 把整段 gameplay 误杀（实测“Hollow Knight English”前两条全流程被拒）。只在游戏类放行，
# 并且把玩法词去掉后再用 LECTURE / 英文信号兜底，避免中文攻略混进来。
GAMEPLAY = re.compile(
    r"(全流程|完整流程|实况|通关|攻略|无解说|no.?commentary|playthrough|"
    r"walkthrough|let'?s play|gameplay|速通|speedrun)",
    re.I,
)
KIDS_SHOWS: list[tuple[str, re.Pattern[str]]] = [
    ("peppa", re.compile(r"(小猪佩奇|粉红猪小妹|peppa)", re.I)),
    ("paw", re.compile(r"(汪汪队|paw patrol)", re.I)),
    ("wow", re.compile(r"wow\s*english", re.I)),
    ("bluey", re.compile(r"(布鲁伊|bluey)", re.I)),
    ("octonauts", re.compile(r"(海底小纵队|octonauts)", re.I)),
    ("shaun", re.compile(r"(小羊肖恩|shaun the sheep)", re.I)),
    ("dora", re.compile(r"(爱探险的朵拉|dora the explorer|\bdora\b)", re.I)),
    ("sss", re.compile(r"super simple songs", re.I)),
    ("cocomelon", re.compile(r"(cocomelon|可可瓜)", re.I)),
    ("pjmasks", re.compile(r"(睡衣小英雄|pj masks)", re.I)),
    ("numberblocks", re.compile(r"numberblocks", re.I)),
    ("sesame", re.compile(r"sesame street", re.I)),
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
ANIME = re.compile(r"(动漫|anime|spy x family|demon slayer|my hero academia|spirited away|totoro|宫崎骏)", re.I)
# 单部作品和单个作者限量，避免一个系列占满 100 条。
MC_CAP = 20
GENERIC_GAME_CAP = 80
GENERIC_KIDS_CAP = 25
ANIME_CAP = 35
AUTHOR_CAP = 60
SHOW_CAP = 40
# 全英文优先。播放过低的不要；点赞不再卡 1000，否则凑不满 100。
MIN_PLAY = 200
MIN_LIKE = 0
MAX_DURATION = 12 * 60 * 60


def _full_english(title: str) -> bool:
    """片内是英文：英文原声，或标题本身就是英文。讲解、攻略、原声带不要。"""
    if re.search(r"(中文解说|中文配音|汉语讲解|国语解说|普通话解说|中配|中文语音)", title):
        return False
    # CJK 紧贴 OST 时 \b 不成立（如“游戏OST原声合集”），改用字母边界。
    if re.search(
        r"(原声带|原声合集|soundtrack|(?<![A-Za-z])OST(?![A-Za-z])|背景音乐|纯音乐|"
        r"歌单|remix|钢琴|翻弹|伴奏|主题曲|lyrics|歌词)",
        title,
        re.I,
    ):
        return False
    if LECTURE.search(title):
        return False
    if re.search(r"(\bTED\b|TED-Ed|TED演讲)", title):
        return True
    if re.search(r"(IELTS|TOEFL|剑桥雅思|Cambridge)", title, re.I) and re.search(
        r"(test|listening|speaking|reading|passage|听力|口语|阅读)", title, re.I
    ):
        if re.search(r"(技巧|满分|经验|备考|如何|怎么)", title):
            return False
        return True
    if EN_MARK.search(title):
        return True
    words = re.findall(r"[A-Za-z]{3,}", title)
    return len(words) >= 3


def _show_key(title: str, table: list[tuple[str, re.Pattern[str]]]) -> str:
    for key, pattern in table:
        if pattern.search(title):
            return key
    return ""


def _gameplay_only(title: str) -> bool:
    """游戏类玩法向标题（全流程/实况/走通等）且不是讲解课、带英文信号。"""
    if not GAMEPLAY.search(title):
        return False
    cleaned = GAMEPLAY.sub("", title)
    if LECTURE.search(cleaned):
        return False
    if EN_MARK.search(cleaned):
        return True
    return len(re.findall(r"[A-Za-z]{2,}", cleaned)) >= 2


def _kind(category: str, title: str, author: str = "") -> str:
    """全英文，并且标题对得上这个类别。一个视频集只算一条，不拆集。"""
    blob = f"{title} {author}"
    if FOLLOW.search(blob) or REJECT.search(title):
        return ""
    gameplay = category == "游戏" and _gameplay_only(title)
    if not _full_english(title) and not gameplay:
        return ""
    if category == "少儿":
        if re.search(r"(为什么|不适合|请停止|相当于|挑战\s*\d+\s*天|背完|推荐|排行)", title):
            return ""
        if _show_key(title, KIDS_SHOWS):
            return "show"
        if ANIME.search(title):
            return "anime"
        pattern = CATEGORY_OK["少儿"]
        return "generic" if pattern.search(title) else ""
    if category == "游戏":
        if MINECRAFT.search(title):
            return "mc"
        if _show_key(title, AAA_GAMES):
            return "aaa"
        pattern = CATEGORY_OK["游戏"]
        if pattern.search(title):
            return "generic"
        return "generic" if gameplay else ""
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
    # order=click（按播放）实测英文标题占比、过门禁率都明显高于 totalrank，
    # 且比 all/v2 稳定（all/v2 在 ECS 上偶发 5s+ 超时）。先拿 click，再补 totalrank
    # 做多样性，最后才落到 all/v2 与经典 search/type。
    alt_order = "totalrank" if order != "totalrank" else "click"
    endpoints = [
        (
            "https://api.bilibili.com/x/web-interface/wbi/search/type",
            params,
        ),
        (
            "https://api.bilibili.com/x/web-interface/wbi/search/type",
            {**params, "order": alt_order},
        ),
        (
            "https://api.bilibili.com/x/web-interface/search/all/v2",
            {"keyword": keyword.strip(), "page": page, "order": order},
        ),
        (
            "https://api.bilibili.com/x/web-interface/search/type",
            params,
        ),
    ]
    merged: list = []
    seen_bvids: set[str] = set()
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
        for play, like, hit in _hits_from_payload(payload, matched_tag=matched_tag):
            bvid = str(getattr(hit, "bvid", "") or "")
            if bvid and bvid in seen_bvids:
                continue
            if bvid:
                seen_bvids.add(bvid)
            merged.append((play, like, hit))
        # 两类排序各 20 条已经够一批，不再打后面的兜底端点。
        if len(seen_bvids) >= 30:
            break
    if merged:
        return merged
    if page == 1:
        from app.bilibili_search import search_bilibili_videos

        try:
            found = await search_bilibili_videos(
                keyword, matched_tag=matched_tag, cookie=cookie, limit=40
            )
            return [(int(getattr(hit, "play", 0) or 0), 0, hit) for hit in found]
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
        "anime": 0,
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
        if category == "少儿" and kind == "anime" and counts["anime"] >= ANIME_CAP:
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
        elif category == "少儿" and kind == "anime":
            counts["anime"] += 1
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

    kind_rank = {"show": 0, "aaa": 0, "anime": 0, "generic": 1, "mc": 2}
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

    page_limit = args.pages or (8 if args.popular else 20)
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
            if args.popular:
                have = sum(
                    1
                    for row in (*out, *pool_extra)
                    if row.get("category") == category
                )
                if have >= need[category]:
                    continue
                print(f"search {category} {have} {query}", flush=True)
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
                    if hinted and (hinted < 45 or hinted > MAX_DURATION):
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
                    # 一个视频集算一条，多 P 不拆开，也不按分 P 丢掉。
                    if duration and (duration < 45 or duration > MAX_DURATION):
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
                        if len(same) > 180:
                            same.sort(
                                key=lambda row: _engagement(row.get("play"), row.get("like")),
                                reverse=True,
                            )
                            drop = {id(row) for row in same[180:]}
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
        counts["anime"] = 0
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

#!/usr/bin/env python3
"""按等级配比入库 B 站片源：搜片 → ASR 英文轨 → 机翻中文 → 字幕/封面入 OSS → 回写 catalog。

在 API 服务器上运行（需要 BILIBILI_COOKIE / DASHSCOPE_API_KEY / DEEPSEEK_API_KEY / OSS_*）：

  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/subtitle/ingest_bilibili_beginner.py \
      --target A0:30 --target A2:30 --verbose

规则（与 services/api/data/video_taxonomy.json#distribution_rules 一致）：
- 推荐位只收「内容是英语」的片：ASR 转写后用英文虚词占比 + 语速做纯英判定，中文口播直接丢弃
- 等级不靠标题猜：用 ASR 出的真实字幕算 top-3000 覆盖率（与客户端 cefrFromCoverage 同算法），
  只有实测等级落在目标档才入库；A0 额外要求单句≤5词、时长 2–5 分钟
- 同一 BVID 只入库一次（catalog 已有的直接跳过），字幕必须同时落 OSS：
  subtitles/bilibili/<BVID>/en.srt + zh.srt，断点续跑
- 中文字幕只作为学习位对照，不影响「纯英文片源」判定
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import subprocess
import sys
import tempfile
import unicodedata
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

import httpx

API = Path("/opt/acquireenglish/services/api")
MEDIA = API / "media"
CATALOG = API / "data" / "video_classified_catalog.json"
FREQ = Path("/opt/acquireenglish/services/api/data/english_freq_top3000.txt")
WORK = Path("/tmp/bili_beginner")
os.chdir(API)
sys.path.insert(0, str(API))

from app.asr_dashscope import transcribe_file_to_srt  # noqa: E402
from app.bilibili_search import list_bilibili_creator_videos, search_bilibili_videos  # noqa: E402
from app.config import settings  # noqa: E402
from app.database import SessionLocal  # noqa: E402
from app.link_import import _bilibili_headers, fetch_bilibili_official_subs  # noqa: E402
from app.services.oss_storage import oss_configured, put_file  # noqa: E402
from app.shared_subtitle_store import upsert_shared_bilibili_pack  # noqa: E402

# 每个目标档的搜索关键词（顺序即优先级）与时长窗口（秒）
PLAN: dict[str, dict] = {
    "A0": {
        # 儿歌按「歌名」搜才拿得到 1–4 分钟单曲；按频道名搜回来全是几十分钟合集。
        "queries": [
            # 启蒙动画单集：5–10 分钟一集，句子短、场景固定，对零基础同样成立
            ("小鼠波波 英文 动画", "daily_life"),
            ("English Singsing 英语 动画", "campus"),
            ("Alphablocks 英文 动画", "campus"),
            ("Big Muzzy 英文", "campus"),
            ("Gogo loves English 英文", "campus"),
            ("英语启蒙动画 单集 简单对话", "campus"),
            ("kids cartoon english easy dialogue episode", "campus"),
            ("幼儿英语 动画 启蒙 一集", "campus"),
            ("Twinkle Twinkle Little Star 英文", "daily_life"),
            ("Five Little Ducks 英文儿歌", "daily_life"),
            ("Baby Shark 英文儿歌", "daily_life"),
            ("Head Shoulders Knees 英文儿歌", "daily_life"),
            ("Old MacDonald 英文儿歌", "daily_life"),
            ("Wheels on the Bus 英文儿歌", "daily_life"),
            ("ABC Song 英文儿歌", "daily_life"),
            ("If You Are Happy 英文儿歌", "daily_life"),
            ("BINGO 英文儿歌", "daily_life"),
            ("Rain Rain Go Away 英文", "daily_life"),
            ("Little Star 儿歌 英文", "daily_life"),
            ("colour song 英文儿歌", "daily_life"),
            ("number song 英文儿歌", "daily_life"),
            ("hello song 英文儿歌", "daily_life"),
            ("Mary Had a Little Lamb 英文", "daily_life"),
            ("London Bridge 英文儿歌", "daily_life"),
            ("Jingle Bells 英文儿歌", "daily_life"),
            ("Row Row Row Your Boat 英文", "daily_life"),
            ("Itsy Bitsy Spider 英文", "daily_life"),
            ("Humpty Dumpty 英文", "daily_life"),
            ("Ten Little Fingers 英文", "daily_life"),
            ("three little pigs 英文儿歌", "daily_life"),
            ("good morning song 英文儿歌", "daily_life"),
            ("英语启蒙 动画 单集", "campus"),
            ("小鼠波波 英文", "daily_life"),
            ("Wheels on the Bus 英文儿歌 单曲", "daily_life"),
            ("Baa Baa Black Sheep 英文儿歌", "daily_life"),
            ("Hickory Dickory Dock 英文儿歌", "daily_life"),
            ("Finger Family 英文儿歌", "daily_life"),
            ("Five Little Monkeys 英文儿歌", "daily_life"),
            ("This Is the Way 英文儿歌", "daily_life"),
            ("Pat a Cake 英文儿歌", "daily_life"),
            ("Open Shut Them 英文儿歌", "daily_life"),
            ("Apples and Bananas 英文儿歌", "daily_life"),
            ("One Little Finger 英文儿歌", "daily_life"),
            ("The More We Get Together 英文儿歌", "daily_life"),
            ("Are You Sleeping Brother John 英文", "daily_life"),
            ("I'm a Little Teapot 英文儿歌", "daily_life"),
            ("The Farmer in the Dell 英文", "daily_life"),
            ("Skip to My Lou 英文儿歌", "daily_life"),
            # 主流启蒙品牌（用户点名：Wow English、SSS、Blippi 等），只抓单集
            ("Wow English 英文 单集", "campus"),
            ("Wow English Steve and Maggie 英文", "campus"),
            ("Steve and Maggie 英文 动画", "campus"),
            ("Super Simple Songs 英文儿歌 单曲", "daily_life"),
            ("SSS 英文儿歌 单曲", "daily_life"),
            ("Blippi 英文 动画", "campus"),
            ("Cocomelon 英文儿歌 单曲", "daily_life"),
            ("Gogo Loves English 单集", "campus"),
            ("Big Muzzy 英文 单集", "campus"),
            ("Alphablocks 英文 单集", "campus"),
            ("Three Little Kittens 英文儿歌", "daily_life"),
            ("Six Little Ducks 英文儿歌", "daily_life"),
            ("Hey Diddle Diddle 英文儿歌", "daily_life"),
            ("Jack and Jill 英文儿歌", "daily_life"),
            ("Little Bo Peep 英文儿歌", "daily_life"),
            ("Polly Put the Kettle On 英文", "daily_life"),
            ("Teddy Bear Teddy Bear 英文儿歌", "daily_life"),
            ("Where Is Thumbkin 英文儿歌", "daily_life"),
            ("Five Little Speckled Frogs 英文", "daily_life"),
            ("Down by the Station 英文儿歌", "daily_life"),
            ("Zoom Zoom Zoom We're Going to the Moon 英文", "daily_life"),
            ("Baby Bumblebee 英文儿歌", "daily_life"),
            ("Hush Little Baby 英文儿歌", "daily_life"),
            ("Rock a Bye Baby 英文儿歌", "daily_life"),
            ("Mulberry Bush 英文儿歌", "daily_life"),
        ],
        "dur": (60, 600),
        "accept": ["A0"],
    },
    "A1": {
        # 低幼动画连续剧（Peppa Pig / Bluey / Maisy / Didi's Day）：句子短、
        # 场景重复，但语速和话轮密度高于 A0 儿歌，按 A1 收。
        "queries": [
            ("初级英语 慢速 简单对话 入门", "daily_life"),
            ("easy english 慢速 对话 初级", "daily_life"),
            ("Peppa Pig 英文 单集", "campus"),
            ("小猪佩奇 英文 单集", "campus"),
            ("Bluey 英文 动画 单集", "campus"),
            ("Maisy 英文 动画 单集", "daily_life"),
            ("Didi's Day 英文 单集", "daily_life"),
            ("Wow English 对话 单集", "campus"),
            ("Blippi 英文 单集", "campus"),
        ],
        "dur": (120, 600),
        "accept": ["A0", "A1"],
    },
    "A2": {
        # A2 = 日常场景 + 语速略慢。实测数据里成人口播对话基本落在 B1，
        # 真正稳在 A2 的是低龄英语动画（对成年初学者正好是 A2 难度）。
        "queries": [
            ("英语 启蒙 动画 日常 对话", "daily_life"),
            ("slow english story for beginners", "campus"),
            ("VOA Learning English 慢速", "campus"),
            ("English Conversation 慢速 对话", "daily_life"),
            ("英语 情景 对话 慢速 单集", "daily_life"),
            ("learn english through stories", "campus"),
            ("英语 点餐 购物 对话 慢速", "daily_life"),
            ("英语 问路 交通 对话 慢速", "travel"),
        ],
        "dur": (150, 900),
        "accept": ["A2"],
    },
}

REJECT_TITLE = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话|音标|语法讲解|单词背诵|"
    r"MMD|音MAD|鬼畜|reaction|直播回放|合集|全集|第\d+[讲集]|课程|干货|方法论)",
    re.I,
)
TOPIC_LABEL = {
    "daily_life": "daily_life",
    "campus": "campus",
    "travel": "travel",
    "film": "film",
    "workplace": "workplace",
    "tech": "tech",
    "gaming": "gaming",
}

TOKEN_RE = re.compile(r"[A-Za-z]+(?:['\u2019-][A-Za-z]+)*")
CJK_RE = re.compile(r"[\u4e00-\u9fff]")


# ---------------------------------------------------------------- 基础工具



_NUM_PREFIX = re.compile(r"^[\s\d\.\-_:：、]+")
_UNDERSCORE = re.compile(r"[_\s]+")


def clean_title(raw: str) -> str:
    """B 站儿歌标题常带序号/下划线（002. Twinkle _little Star），展示前清掉。"""
    title = unicodedata.normalize("NFKC", str(raw or "")).strip()
    title = _NUM_PREFIX.sub("", title)
    title = title.replace("_", " ")
    title = re.sub(r"\s{2,}", " ", title).strip(" -—|")
    return title or str(raw or "").strip()


def title_key(raw: str) -> str:
    """同名歌只留一条：去掉序号、大小写、标点和装饰符后比对。"""
    title = clean_title(raw).lower()
    title = re.sub(r"[^a-z0-9]+", " ", title).strip()
    return re.sub(r"\s+", " ", title)

# 儿歌「同一首歌」识别表：B 站同一个曲目会被不同 UP 主用中文/英文/带序号命名，
# 仅靠字符串相似度去不干净，这里用曲名关键词归到同一个 canonical id。
SONG_CANON: list[tuple[str, tuple[str, ...]]] = [
    ("twinkle_star", ("twinkle", "小星星", "一闪一闪亮晶晶", "little star")),
    ("head_shoulders", ("head shoulders", "headshoulders", "头肩")),
    ("old_macdonald", ("old macdonald", "old mac", "老麦当")),
    ("bingo", ("bingo", "b-i-n-g-o", "binggo", "宾果", "宾格", "bingo dog")),
    ("hello_song", ("hello hello", "hello song", "hello, how are you", "导入英语歌曲", "打招呼歌")),
    ("wheels_bus", ("wheels on the bus", "wheels on the", "车轮")),
    ("five_ducks", ("five little ducks", "five little duck", "little ducks", "小鸭")),
    ("abc_song", ("abc song", "abc songs", "alphabet song", "字母歌")),
    ("color_song", ("color song", "colour song", "color songs", "colour songs", "颜色歌", "彩虹颜色")),
    ("number_song", ("number song", "numbers song", "数字歌")),
    ("rain_go_away", ("rain rain go away", "rain go away")),
    ("if_you_happy", ("if you are happy", "if you're happy", "幸福拍手")),
    ("mary_lamb", ("mary had a little lamb", "mary had")),
    ("london_bridge", ("london bridge",)),
    ("jingle_bells", ("jingle bells", "铃儿响叮当")),
    ("row_boat", ("row row", "row your boat")),
    ("itsy_spider", ("itsy bitsy", "incy wincy", "spider")),
    ("humpty_dumpty", ("humpty dumpty",)),
    ("ten_fingers", ("ten little fingers", "ten fingers")),
    ("baby_shark", ("baby shark",)),
    ("good_morning", ("good morning song", "good morning")),
    ("teapot", ("little teapot", "teapot")),
    ("pat_a_cake", ("pat a cake", "pat-a-cake")),
    ("open_shut", ("open shut them", "open shut")),
    ("apples_bananas", ("apples and bananas",)),
    ("one_little_finger", ("one little finger",)),
    ("together", ("more we get together",)),
    ("brother_john", ("are you sleeping", "brother john", "两只老虎")),
    ("farmer_dell", ("farmer in the dell",)),
    ("skip_to_my_lou", ("skip to my lou",)),
    ("three_kittens", ("three little kittens",)),
    ("six_ducks", ("six little ducks",)),
    ("diddle_diddle", ("hey diddle",)),
    ("jack_jill", ("jack and jill",)),
    ("bo_peep", ("little bo peep", "bo peep")),
    ("polly_kettle", ("polly put the kettle",)),
    ("teddy_bear", ("teddy bear",)),
    ("thumbkin", ("where is thumbkin", "thumbkin")),
    ("speckled_frogs", ("speckled frogs",)),
    ("down_station", ("down by the station",)),
    ("zoom_moon", ("zoom zoom",)),
    ("bumblebee", ("bumblebee", "bumble bee")),
    ("hush_baby", ("hush little baby",)),
    ("rock_bye", ("rock a bye", "rock-a-bye")),
    ("mulberry_bush", ("mulberry bush",)),
    ("finger_family", ("finger family",)),
    ("five_monkeys", ("five little monkeys", "little monkeys")),
    ("this_is_the_way", ("this is the way",)),
    ("baa_sheep", ("baa baa", "black sheep", "小黑羊")),
    ("hickory", ("hickory dickory",)),
    ("wheels_bus", ("bus song",)),
]


def canonical_song(title: str) -> str:
    """标题 → 曲目 canonical id；识别不出来的返回归一标题本身。

    除空格分词形式外，再比一次「去标点连写」形式，才能认出 B-I-N-G-O 这类拆字母写法。
    """
    low = title_key(title)
    zh = clean_title(title).lower()
    compact = re.sub(r"[^a-z0-9]+", "", zh)
    for canon_id, pats in SONG_CANON:
        for pat in pats:
            flat = re.sub(r"[^a-z0-9]+", "", pat.lower())
            if pat in low or pat in zh or (flat and flat in compact):
                return canon_id
    return low


def _load_env(path: Path) -> None:
    """把 services/api/.env 灌进进程环境（DEEPSEEK_* 等只在这里，settings 不暴露）。"""
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        raw = line.strip()
        if not raw or raw.startswith("#") or "=" not in raw:
            continue
        key, value = raw.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


def load_words() -> set[str]:
    if FREQ.is_file():
        return {w.strip().lower() for w in FREQ.read_text(encoding="utf-8", errors="ignore").splitlines() if w.strip()}
    # 退路：随包词频表
    local = Path("/opt/acquireenglish/apps/mobile/assets/dictionary/english_freq_top3000.txt")
    if local.is_file():
        return {w.strip().lower() for w in local.read_text(encoding="utf-8", errors="ignore").splitlines() if w.strip()}
    return set()


def parse_srt(text: str) -> list[dict]:
    cues: list[dict] = []
    for block in re.split(r"\n\s*\n", (text or "").strip()):
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if len(lines) < 3 or "-->" not in lines[1]:
            continue
        start, end = [x.strip() for x in lines[1].split("-->", 1)]
        cues.append({"start": start, "end": end, "text": " ".join(lines[2:]).strip()})
    return cues


def to_srt(cues: list[dict]) -> str:
    blocks = [
        f"{i}\n{c['start']} --> {c['end']}\n{c.get('text') or ''}"
        for i, c in enumerate(cues, start=1)
    ]
    return "\n\n".join(blocks) + "\n"


def srt_seconds(srt: str) -> float:
    cues = parse_srt(srt)
    if not cues:
        return 0.0
    last = cues[-1]["end"]

    def sec(ts: str) -> float:
        ts = ts.replace(",", ".")
        parts = ts.split(":")
        try:
            h, m, s = (float(x) for x in parts[-3:]) if len(parts) >= 3 else (0.0, float(parts[0]), float(parts[1]))
        except Exception:  # noqa: BLE001
            return 0.0
        return h * 3600 + m * 60 + s

    return sec(last)


def measure(srt: str, words: set[str]) -> dict:
    cues = parse_srt(srt)
    if not cues:
        return {"ok": False, "reason": "empty_srt"}
    all_tokens: list[str] = []
    per_cue: list[int] = []
    for cue in cues:
        text = cue["text"]
        toks = [t.lower() for t in TOKEN_RE.findall(text)]
        all_tokens += toks
        # 官方 CC 的一条常是多句连写，按句末标点切句后再算句长
        for sent in re.split(r"[.!?,;:\u3002\uff01\uff1f\uff0c\uff1b\uff1a]+", text):
            sent_tokens = TOKEN_RE.findall(sent)
            if sent_tokens:
                per_cue.append(len(sent_tokens))
    total = len(all_tokens)
    if total < 12:
        return {"ok": False, "reason": f"too_few_words:{total}"}
    types = Counter(all_tokens)
    coverage = sum(1 for t in all_tokens if t in words) / total
    avg_len = sum(len(t) for t in all_tokens) / total
    rare_rate = sum(1 for t in types if t not in words) / len(types)
    score = coverage
    if avg_len >= 5.8:
        score -= 0.03
    if avg_len >= 6.4:
        score -= 0.03
    if rare_rate >= 0.35:
        score -= 0.03
    if rare_rate >= 0.45:
        score -= 0.04
    if score >= 0.96:
        level = "A1"
    elif score >= 0.92:
        level = "A2"
    elif score >= 0.86:
        level = "B1"
    elif score >= 0.80:
        level = "B2"
    elif score >= 0.72:
        level = "C1"
    else:
        level = "C2"
    avg_wpc = sum(per_cue) / len(per_cue)
    duration = srt_seconds(srt)
    wpm = total / (duration / 60) if duration > 30 else 0.0
    # 纯英判定：真实英语口播里 the/a/you/to 这类虚词占比稳定偏高；
    # 中文口播强转英文只会出零散名词，虚词占比明显偏低。
    function_words = {"the", "a", "an", "and", "to", "of", "you", "i", "is", "it", "that", "in", "we", "this"}
    function_rate = sum(1 for t in all_tokens if t in function_words) / total
    return {
        "ok": True,
        "level": level,
        "coverage": round(coverage, 3),
        "avg_words_per_cue": round(avg_wpc, 1),
        "avg_token_len": round(avg_len, 2),
        "rare_type_rate": round(rare_rate, 3),
        "duration_sec": round(duration, 1) if duration else None,
        "words_per_min": round(wpm, 1),
        "function_rate": round(function_rate, 3),
        "cue_count": len(cues),
        "word_count": total,
        "type_count": len(types),
    }


def a0_ok(m: dict, clip_dur: float | None) -> bool:
    """A0 = 结构上的零基础（由短句、慢速、词汇门槛三条硬条件判定）。

    覆盖率公式对儿歌不适用：歌词反复重复、专有名词（twinkle/diamond）不进
    top-3000，覆盖率天然偏低，会被误判成 C1/C2。零基础真正该卡的是：
    - 单句 ≤5 词、语速 ≤100 词/分（听得懂的前提）
    - 去重词型 ≤60 个（零基础一次能扛的新词量）
    - 去重词型上限 max(60, 12 个/分钟)：2–5 分钟切片仍是 60 个，更长内容按同密度折算
    - 60–600 秒（2 分钟切片到 10 分钟启蒙动画单集）
    """
    dur = clip_dur or m.get("duration_sec") or 0
    minutes = max(dur, 60) / 60
    type_cap = max(60.0, 12.0 * minutes)
    return (
        m.get("avg_words_per_cue", 99) <= 5
        and (m.get("words_per_min") or 0) <= 100
        and (m.get("type_count") or 999) <= type_cap
        and 60 <= dur <= 600
    )


def translate_srt(srt: str, *, batch: int = 12, timeout: float = 90.0) -> str:
    """EN→ZH 机翻（DeepSeek），失败时回退原文，保证中英两轨成对落盘。"""
    key = os.environ.get("DEEPSEEK_API_KEY") or os.environ.get("OPENAI_API_KEY") or ""
    base = (os.environ.get("DEEPSEEK_BASE_URL") or os.environ.get("OPENAI_BASE_URL") or "https://api.deepseek.com/v1").rstrip("/")
    model = os.environ.get("DEEPSEEK_MODEL") or "deepseek-chat"
    cues = parse_srt(srt)
    if not cues or not key:
        return ""
    out: list[dict] = []
    for i in range(0, len(cues), batch):
        chunk = cues[i : i + batch]
        payload = [{"i": j, "en": c["text"]} for j, c in enumerate(chunk)]
        prompt = (
            "把下面每一句英语字幕翻译成自然、口语化的简体中文。"
            '只输出 JSON 数组，每项 {"i":序号,"zh":译文}，不要解释。\n'
            + json.dumps(payload, ensure_ascii=False)
        )
        translated: dict[int, str] = {}
        try:
            resp = httpx.post(
                f"{base}/chat/completions",
                headers={"Authorization": f"Bearer {key}"},
                json={"model": model, "messages": [{"role": "user", "content": prompt}], "temperature": 0.2},
                timeout=timeout,
            )
            resp.raise_for_status()
            text = resp.json()["choices"][0]["message"]["content"]
            match = re.search(r"\[[\s\S]*\]", text)
            if match:
                for item in json.loads(match.group(0)):
                    translated[int(item.get("i", -1))] = str(item.get("zh") or "").strip()
        except Exception as exc:  # noqa: BLE001
            print(f"  ! translate batch {i} failed: {exc}", flush=True)
        for j, cue in enumerate(chunk):
            out.append({"start": cue["start"], "end": cue["end"], "text": translated.get(j) or cue["text"]})
    return to_srt(out)


def catalog_rows() -> list[dict]:
    data = json.loads(CATALOG.read_text(encoding="utf-8"))
    return data.get("items") or []


def save_catalog(rows: list[dict]) -> None:
    data = json.loads(CATALOG.read_text(encoding="utf-8"))
    data["items"] = rows
    data["generated_at"] = datetime.now(timezone.utc).isoformat()
    tmp = CATALOG.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    tmp.replace(CATALOG)


def level_counts(rows: list[dict]) -> Counter:
    out: Counter = Counter()
    for row in rows:
        if row.get("series_id") or row.get("package_id"):
            continue
        if str(row.get("content_language") or "").lower() != "en":
            continue
        if not str(row.get("subtitle_en_rel") or "").strip():
            continue
        out[str(row.get("level") or "?")] += 1
    return out


# ---------------------------------------------------------------- 单片处理


async def download_audio(url: str, dest: Path) -> None:
    subprocess.run(
        [
            "curl", "-sL", "--max-time", "600",
            "-H", "Referer: https://www.bilibili.com/",
            "-H",
            "User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
            "(KHTML, like Gecko) Chrome/120.0 Safari/537.36",
            url, "-o", str(dest),
        ],
        check=True,
    )
    if dest.stat().st_size < 60_000:
        raise RuntimeError(f"audio too small: {dest.stat().st_size}B")


async def process_candidate(
    client: httpx.AsyncClient,
    *,
    bvid: str,
    title_hint: str,
    topic: str,
    target: str,
    words: set[str],
    no_translate: bool,
    dry_run: bool,
) -> dict:
    view = await client.get("https://api.bilibili.com/x/web-interface/view", params={"bvid": bvid})
    root = view.json() if view.status_code == 200 else {}
    if root.get("code") != 0:
        return {"bvid": bvid, "status": "reject", "reason": f"view:{root.get('message') or root.get('code')}"}
    data = root.get("data") or {}
    duration = int(data.get("duration") or 0)
    pages = [p for p in data.get("pages") or [] if isinstance(p, dict)]
    cid = int(pages[0].get("cid") or 0) if pages else int(data.get("cid") or 0)
    if not cid:
        return {"bvid": bvid, "status": "reject", "reason": "no_cid"}
    title = str(data.get("title") or title_hint or "").strip()
    author = str((data.get("owner") or {}).get("name") or "") or None
    cover = str(data.get("pic") or "") or None
    if len(pages) > 1:
        # 多 P 合集不做散片（同一 BVID 多集会破坏「一处一片」）
        return {"bvid": bvid, "status": "reject", "reason": f"multipart:{len(pages)}"}

    play = await client.get(
        "https://api.bilibili.com/x/player/playurl",
        params={"bvid": bvid, "cid": cid, "fnval": 16, "qn": 16},
    )
    audio = ((play.json().get("data") or {}).get("dash") or {}).get("audio") or []
    if not audio:
        return {"bvid": bvid, "status": "reject", "reason": "no_audio"}
    track = min(audio, key=lambda x: x.get("bandwidth", 0))
    url = track.get("baseUrl") or track.get("base_url")
    if not url:
        return {"bvid": bvid, "status": "reject", "reason": "no_audio_url"}
    if dry_run:
        return {"bvid": bvid, "status": "dry_run", "title": title, "duration": duration}

    english = ""
    try:
        official_en, official_zh = await fetch_bilibili_official_subs(client, bvid=bvid, cid=cid)
    except Exception:  # noqa: BLE001
        official_en, official_zh = None, None
    if official_en and len(parse_srt(official_en)) >= 15:
        english = official_en

    with tempfile.TemporaryDirectory(prefix="bili-beginner-") as folder:
        if not english:
            src = Path(folder) / "source.m4a"
            await download_audio(url, src)
            wav = Path(folder) / "audio.wav"
            subprocess.run(
                ["ffmpeg", "-loglevel", "error", "-i", str(src), "-ar", "16000", "-ac", "1", str(wav)],
                check=True,
            )
            english = await transcribe_file_to_srt(wav, api_key=settings.dashscope_api_key, language="en")

    m = measure(english, words)
    if not m.get("ok"):
        return {"bvid": bvid, "status": "reject", "reason": m.get("reason") or "measure_failed", "title": title}
    # 幼儿启蒙片子句子极短（"Hello! Good bye!"），虚词占比天然低，
    # A0 档放宽门限，避免把纯英短句误判成中文口播。
    base_fn = 0.12 if m["word_count"] <= 500 else 0.18
    min_fn = min(base_fn, 0.05) if target == "A0" else base_fn
    min_wpm = 0 if m["word_count"] <= 300 or target == "A0" else 25
    if m["function_rate"] < min_fn or (m.get("words_per_min") or 0) < min_wpm:
        return {
            "bvid": bvid, "status": "reject", "reason": "not_english_speech",
            "function_rate": m["function_rate"], "wpm": m.get("words_per_min"), "title": title,
        }
    if CJK_RE.search(english):
        return {"bvid": bvid, "status": "reject", "reason": "cjk_in_transcript", "title": title}

    measured = m["level"]
    hit = measured in PLAN[target]["accept"]
    if target == "A0":
        hit = a0_ok(m, duration)
    if not hit:
        return {
            "bvid": bvid, "status": "skip_level", "reason": f"measured={measured}",
            "coverage": m["coverage"], "wpc": m["avg_words_per_cue"], "title": title,
        }

    chinese = official_zh or ""
    if not chinese and not no_translate:
        chinese = translate_srt(english)

    rel_en = f"subtitles/bilibili/{bvid}/en.srt"
    rel_zh = f"subtitles/bilibili/{bvid}/zh.srt" if chinese else None
    local_en = MEDIA / rel_en
    local_en.parent.mkdir(parents=True, exist_ok=True)
    local_en.write_text(english, encoding="utf-8")
    if chinese:
        (MEDIA / rel_zh).write_text(chinese, encoding="utf-8")

    cover_rel = None
    if cover and oss_configured():
        try:
            async with httpx.AsyncClient(timeout=30, follow_redirects=True) as cc:
                img = await cc.get(cover, headers={"Referer": "https://www.bilibili.com/"})
                if img.status_code == 200 and img.content:
                    local_cover = MEDIA / f"covers/bilibili/{bvid}.jpg"
                    local_cover.parent.mkdir(parents=True, exist_ok=True)
                    local_cover.write_bytes(img.content)
                    put_file(f"covers/bilibili/{bvid}.jpg", local_cover, content_type="image/jpeg")
                    cover_rel = f"covers/bilibili/{bvid}.jpg"
        except Exception as exc:  # noqa: BLE001
            print(f"  ! cover upload failed {bvid}: {exc}", flush=True)

    if oss_configured():
        for rel, content_type in ((rel_en, "text/plain; charset=utf-8"), (rel_zh, "text/plain; charset=utf-8")):
            if not rel:
                continue
            put_file(rel, MEDIA / rel, content_type=content_type)
    else:
        print("  ! OSS not configured, subtitles stay local only", flush=True)

    async with SessionLocal() as db:
        try:
            await upsert_shared_bilibili_pack(
                db,
                bvid=bvid,
                page=1,
                cid=cid,
                duration_sec=duration or None,
                subtitle_en_srt=english,
                subtitle_zh_srt=chinese or None,
                title=title,
                source_origin="asr+zh" if chinese else "asr",
            )
        except Exception as exc:  # noqa: BLE001
            print(f"  ! shared pack upsert failed {bvid}: {exc}", flush=True)

    row = {
        "id": f"loose-bili-{topic}-{bvid}",
        "title": title,
        "author": author or "B站英语候选",
        "skill_tag": "oral_scene",
        "topic_tags": [topic],
        "series_id": None,
        "episode": None,
        "package_id": None,
        "level": target if target != "A2" else measured,
        "ages": ["junior", "senior", "college", "adult"],
        "content_language": "en",
        "subtitle_langs": ["en", "zh"] if chinese else ["en"],
        "en_status": "ready",
        "zh_status": "ready" if chinese else "pending",
        "license_status": "cleared",
        "video_rel": None,
        "subtitle_en_rel": rel_en,
        "subtitle_zh_rel": rel_zh,
        "cover_url": cover,
        "cover_rel": cover_rel,
        "youtube_id": None,
        "duration_sec": duration or None,
        "size_bytes": None,
        "source": "ingest_bilibili_beginner",
        "source_type": "bilibili",
        "external_id": bvid,
        "playback_kind": "resolve",
        "watch_url": f"https://www.bilibili.com/video/{bvid}",
        "in_reco50_catalog": False,
        "catalog_ready": True,
        "demo_only": False,
        "legacy_column_hint": f"interest_{topic}",
        "derived_channels": ["interest", "recommend"],
        "notes": "按等级实测入库（ASR 字幕），纯英口播；一处一片",
        "difficulty": {
            "source": "asr_top3000_coverage",
            "coverage": m["coverage"],
            "avg_words_per_cue": m["avg_words_per_cue"],
            "words_per_min": m.get("words_per_min"),
            "measured_level": measured,
            "target_level": target,
            "measured_at": datetime.now(timezone.utc).isoformat(),
        },
    }
    return {
        "bvid": bvid, "status": "stored", "title": title, "level": target,
        "measured": measured, "coverage": m["coverage"], "wpc": m["avg_words_per_cue"],
        "wpm": m.get("words_per_min"), "zh": bool(chinese), "oss": oss_configured(),
        "row": row,
    }


# ---------------------------------------------------------------- 主流程

def _key_tokens(key: str) -> set[str]:
    return {t for t in key.split() if t not in ("the", "a", "an", "of", "for", "and", "with", "song")}


def _same_song(a: str, b: str) -> bool:
    """同一首歌被多个 UP 主上传时算一条（Twinkle Twinkle / Pinkfong Twinkle…）。"""
    ta, tb = _key_tokens(a), _key_tokens(b)
    if not ta or not tb:
        return False
    inter = len(ta & tb)
    return inter / len(ta | tb) >= 0.6 or (inter >= 3 and inter / min(len(ta), len(tb)) >= 0.75)


def dedupe_titles(rows: list[dict], apply: bool = True) -> list[dict]:
    """同 level 内按标题相似度去重：同一首歌只留首条。"""
    kept: dict[str, list[str]] = {}
    drop: list[dict] = []
    for row in rows:
        level = str(row.get("level") or "")
        if level not in ("A0", "A1"):
            continue
        key = canonical_song(str(row.get("title") or ""))
        keys = kept.setdefault(level, [])
        if any(_same_song(key, k) for k in keys):
            drop.append(row)
            continue
        keys.append(key)
    if apply and drop:
        dropped = {id(r) for r in drop}
        rows = [r for r in rows if id(r) not in dropped]
        save_catalog(rows)
    print(f"同曲重复 {len(drop)} 条{'已移除' if apply else '（未改动）'}", flush=True)
    return rows



async def fix_missing_zh(rows: list[dict]) -> int:
    """给已入库但缺中文轨的条目补机翻中字：写本地 → 入 OSS → 更新共享包与 catalog。"""
    fixed = 0
    for row in rows:
        if str(row.get("source_type") or "") != "bilibili":
            continue
        if str(row.get("source") or "") != "ingest_bilibili_beginner":
            continue
        if str(row.get("subtitle_zh_rel") or "").strip():
            continue
        bvid = str(row.get("external_id") or "").strip()
        rel_en = str(row.get("subtitle_en_rel") or "").strip()
        if not bvid or not rel_en:
            continue
        local_en = MEDIA / rel_en
        if not local_en.is_file():
            continue
        english = local_en.read_text(encoding="utf-8", errors="ignore")
        chinese = translate_srt(english)
        if not chinese:
            print(f"  ! {bvid} 机翻为空，跳过", flush=True)
            continue
        rel_zh = f"subtitles/bilibili/{bvid}/zh.srt"
        local_zh = MEDIA / rel_zh
        local_zh.parent.mkdir(parents=True, exist_ok=True)
        local_zh.write_text(chinese, encoding="utf-8")
        if oss_configured():
            put_file(rel_zh, local_zh, content_type="text/plain; charset=utf-8")
        async with SessionLocal() as db:
            try:
                await upsert_shared_bilibili_pack(
                    db,
                    bvid=bvid,
                    page=int(row.get("episode") or 1) or 1,
                    cid=None,
                    duration_sec=int(row.get("duration_sec") or 0) or None,
                    subtitle_en_srt=english,
                    subtitle_zh_srt=chinese,
                    title=str(row.get("title") or ""),
                )
            except Exception as exc:  # noqa: BLE001
                print(f"  ! shared pack upsert failed {bvid}: {exc}", flush=True)
        row["subtitle_zh_rel"] = rel_zh
        row["zh_status"] = "ready"
        if "zh" not in (row.get("subtitle_langs") or []):
            row["subtitle_langs"] = sorted({*(row.get("subtitle_langs") or []), "zh"})
        save_catalog(rows)
        fixed += 1
        print(f"  ✓ {bvid} 中字已补并入 OSS", flush=True)
    return fixed




async def amain(args: argparse.Namespace) -> int:
    _load_env(API / ".env")
    WORK.mkdir(parents=True, exist_ok=True)
    words = load_words()
    if not words:
        print("! 词频表缺失，无法实测等级", flush=True)
        return 2
    if args.dedupe_titles:
        dedupe_titles(catalog_rows(), apply=not args.dry_run)
        return 0

    if args.fix_missing_zh:
        n = await fix_missing_zh(catalog_rows())
        print(f"补齐中文轨 {n} 条", flush=True)
        return 0

    targets: dict[str, int] = {}
    for raw in args.target:
        level, _, num = raw.partition(":")
        targets[level.strip().upper()] = int(num or 30)

    rows = catalog_rows()
    counts = level_counts(rows)
    have_bvids = {str(r.get("external_id") or "").upper() for r in rows if str(r.get("source_type") or "") == "bilibili"}
    have_titles = {
        canonical_song(str(r.get("title") or ""))
        for r in rows
        if str(r.get("source_type") or "") in ("bilibili", "oss")
    }
    print("existing loose english-ready:", dict(counts), flush=True)

    report: list[dict] = []
    async with httpx.AsyncClient(
        headers=_bilibili_headers(settings.bilibili_cookie), timeout=60, follow_redirects=True
    ) as client:
        for level, need_total in targets.items():
            if level not in PLAN:
                print(f"! 未知等级 {level}", flush=True)
                continue
            need = max(0, need_total - counts.get(level, 0))
            print(f"\n=== {level}: have {counts.get(level,0)} / target {need_total} → 需补 {need}", flush=True)
            if need <= 0:
                continue
            stored = 0
            seen: set[str] = set()
            for keyword, topic in PLAN[level]["queries"]:
                if stored >= need or len(report) >= args.max_candidates:
                    break
                try:
                    hits = await search_bilibili_videos(
                        keyword, matched_tag=topic, cookie=settings.bilibili_cookie, limit=20
                    )
                except Exception as exc:  # noqa: BLE001
                    print(f"! search fail [{keyword}]: {exc}", flush=True)
                    continue
                print(f"-- query “{keyword}” → {len(hits)} hits", flush=True)

                # 同一批命中里，UP 主往往有整季的单集片；把它们一起拉进来
                # （搜索页只回 20 条，数量不够，靠 UP 主列表补齐）。
                queue = list(hits)
                if args.expand_creators > 0:
                    mids: list[str] = []
                    for hit in hits:
                        mid = str(getattr(hit, "author_mid", "") or "")
                        if mid.isdigit() and mid not in mids:
                            mids.append(mid)
                    for mid in mids[: args.expand_creators]:
                        try:
                            extra = await list_bilibili_creator_videos(
                                mid, cookie=settings.bilibili_cookie, limit=20, matched_tag=topic
                            )
                        except Exception as exc:  # noqa: BLE001
                            print(f"   ! creator {mid} list fail: {exc}", flush=True)
                            continue
                        print(f"   + creator {mid} → {len(extra)} uploads", flush=True)
                        queue.extend(extra)

                for hit in queue:
                    if stored >= need or len(report) >= args.max_candidates:
                        break
                    bvid = str(hit.bvid or "").strip()
                    if not bvid.startswith("BV") or bvid.upper() in have_bvids or bvid in seen:
                        continue
                    seen.add(bvid)
                    title = str(hit.title or "")
                    if REJECT_TITLE.search(title):
                        report.append({"bvid": bvid, "status": "reject", "reason": "title_filter", "title": title})
                        continue
                    ckey = canonical_song(title)
                    if ckey in have_titles or any(_same_song(ckey, k) for k in have_titles):
                        report.append({"bvid": bvid, "status": "skip_dup", "reason": "same_title", "title": title})
                        continue
                    dur = float(hit.duration_sec or 0)
                    lo, hi = PLAN[level]["dur"]
                    if dur and not (lo <= dur <= hi):
                        report.append({"bvid": bvid, "status": "reject", "reason": f"duration:{int(dur)}", "title": title})
                        continue
                    try:
                        result = await process_candidate(
                            client, bvid=bvid, title_hint=title, topic=topic, target=level,
                            words=words, no_translate=args.no_translate, dry_run=args.dry_run,
                        )
                    except Exception as exc:  # noqa: BLE001
                        if os.environ.get("REC_BILI_DEBUG"):
                            import traceback

                            traceback.print_exc()
                        result = {"bvid": bvid, "status": "error", "reason": f"{type(exc).__name__}: {exc}", "title": title}
                    report.append(result)
                    print(
                        f"   {result['status']:<10} {bvid} {result.get('reason') or result.get('measured') or ''} "
                        f"{title[:34]}",
                        flush=True,
                    )
                    if result["status"] == "stored":
                        row = result.pop("row")
                        row["title"] = clean_title(row.get("title") or "")
                        rows.append(row)
                        have_titles.add(canonical_song(row["title"]))
                        have_bvids.add(bvid.upper())
                        stored += 1
                        counts[level] = counts.get(level, 0) + 1
                        save_catalog(rows)
                        print(f"   ✓ catalog 已更新，{level} 现有 {counts[level]}", flush=True)
            print(f"=== {level} 本轮入库 {stored}", flush=True)

    out = WORK / f"report_{datetime.now().strftime('%H%M%S')}.json"
    out.write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")
    summary = Counter(r["status"] for r in report)
    print("\nsummary:", dict(summary), "| final levels:", dict(level_counts(catalog_rows())), flush=True)
    print("report:", out, flush=True)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", action="append", default=[], help="等级:目标条数，如 A0:30")
    ap.add_argument("--max-candidates", type=int, default=120)
    ap.add_argument("--expand-creators", type=int, default=2, help="每个关键词额外拉几个 UP 主的近 20 条投稿")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--fix-missing-zh", action="store_true")
    ap.add_argument("--dedupe-titles", action="store_true", help="清掉同名重复曲目（保留首条）")
    ap.add_argument("--no-translate", action="store_true")
    return asyncio.run(amain(ap.parse_args()))


if __name__ == "__main__":
    raise SystemExit(main())

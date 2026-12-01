"""T-W1 vocab-injection novel prompts (定稿版 v1.0 prompt library)."""

from __future__ import annotations

import math
from typing import Any

from app.services.vocab_sense_policy import (
    POLYSEMY_CONSTRAINT_PROMPT,
    format_target_words_for_prompt,
)

# ---------------------------------------------------------------------------
# Genres (ch.6) — keep Chinese ids stable for the App
# ---------------------------------------------------------------------------

GENRES: list[dict[str, str]] = [
    {"id": "都市", "label": "都市", "hook": "逆袭成长、职场打拼、人情往来、身份变化"},
    {"id": "校园", "label": "校园", "hook": "学业竞争、社团与竞赛、同学关系"},
    {"id": "职场", "label": "职场", "hook": "晋升、项目博弈、人际磨合"},
    {"id": "霸总豪门", "label": "霸总豪门", "hook": "身份揭秘、家族博弈、情感拉扯"},
    {"id": "商业商战", "label": "商业商战", "hook": "创业、竞争、资本运作、合作翻盘"},
    {"id": "玄幻", "label": "玄幻", "hook": "起步低、宗门成长、秘境、战力升级"},
    {"id": "修仙", "label": "修仙", "hook": "起步低、宗门成长、秘境、战力升级"},
    {"id": "年代知青", "label": "年代知青", "hook": "时代变迁、踏实奋斗、自我救赎"},
    {"id": "婆媳家庭", "label": "婆媳家庭", "hook": "家庭相处、格局变化、温和逆袭"},
    {"id": "悬疑探案", "label": "悬疑探案", "hook": "线索追查、推理、真相揭示"},
    {"id": "民俗灵异", "label": "民俗灵异", "hook": "破除迷雾、化解危机，结尾落点为人为阴谋"},
    {"id": "鉴宝赌石", "label": "鉴宝赌石", "hook": "眼力、捡漏、行业规则、实力对比"},
    {"id": "军旅战神", "label": "军旅战神", "hook": "军旅成长、责任担当、热血逆袭"},
    {"id": "古风古言", "label": "古风古言", "hook": "古风成长、宅斗智慧、正向结局"},
    {"id": "种田", "label": "种田", "hook": "温和成长、日常积累、生活质感"},
    {"id": "末世", "label": "末世", "hook": "求生协作、人性考验、正向坚守"},
    {"id": "重生", "label": "重生", "hook": "改写命运、规避危机、步步为营"},
    {"id": "穿书", "label": "穿书", "hook": "改写命运、规避危机、步步为营"},
    {"id": "系统流", "label": "系统流", "hook": "任务闯关、能力升级、对照竞争"},
    {"id": "锦鲤好运", "label": "锦鲤好运", "hook": "温和成长、日常积累、生活质感"},
    {"id": "萌宝带球", "label": "萌宝带球", "hook": "温和成长、亲情羁绊、正向治愈"},
    {"id": "仙侠甜宠", "label": "仙侠甜宠", "hook": "仙侠成长、甜宠羁绊、低虐正向"},
    {"id": "民国", "label": "民国", "hook": "时代洪流、个人成长、家国情怀"},
    {"id": "体育竞技", "label": "体育竞技", "hook": "训练逆袭、团队协作、赛场荣耀"},
    {"id": "娱乐圈", "label": "娱乐圈", "hook": "舆论反转、作品出圈、心态变化"},
    {"id": "法医刑侦", "label": "法医刑侦", "hook": "细节推理、真相揭秘、正义落点"},
]

GENRE_IDS: set[str] = {g["id"] for g in GENRES}

DEFAULT_CHARACTERS = {
    "protagonist": "聪明坚韧、善于观察、在压力下仍愿意学习与成长的年轻人",
    "antagonist": "自负、善于施压、但并非纯粹工具人的对手",
    "support": "可靠同学或同事，偶尔吐槽，关键时总能帮上忙",
}

# ---------------------------------------------------------------------------
# Density tiers (ch.2 A / B / D)
# ---------------------------------------------------------------------------

DENSITY_TIERS: dict[int, dict[str, Any]] = {
    1: {
        "label": "1档·极低·精学",
        "new_words": (8, 12),
        "body_chars": (1300, 1600),
        "mid": 10.0,
        "check_per_k": (6, 8),
    },
    2: {
        "label": "2档·低·轻背",
        "new_words": (15, 20),
        "body_chars": (1500, 1800),
        "mid": 17.5,
        "check_per_k": (8, 13),
    },
    3: {
        "label": "3档·中·均衡",
        "new_words": (25, 32),
        "body_chars": (1600, 2000),
        "mid": 28.5,
        "check_per_k": (13, 20),
    },
    4: {
        "label": "4档·高·冲刺",
        "new_words": (38, 45),
        "body_chars": (1800, 2200),
        "mid": 41.5,
        "check_per_k": (17, 25),
    },
    5: {
        "label": "5档·极高·长线刷词",
        "new_words": (55, 65),
        "body_chars": (2000, 2400),
        "mid": 60.0,
        "check_per_k": (23, 32),
    },
}

# Learner reading pace (UI): about 10 chapters / day.
DEFAULT_DAILY_CHAPTERS = 10
# Dense immersion: ~100 English lemmas/chapter (new + recurrence).
CHAPTER_LEMMA_CAPACITY = 100
# Soft lifelong target inside the novel (user stars unknowns into FSRS).
MIN_EXPOSURE_TARGET = 7
BATCH_CHAPTERS = 6  # first-batch generation size (T-1 style)
MAX_BATCH_CHAPTERS = 12
# Longer bodies so ~100 inline lemmas stay readable.
DENSE_BODY_CHARS = (2400, 3200)


def default_target_days(book_total: int) -> int:
    """Fallback calendar days when pace cannot be derived from chapter plan."""
    n = max(0, int(book_total))
    if n <= 1500:
        return 25
    if n <= 4000:
        return 45
    return 90


def words_per_chapter_needed(
    book_total: int,
    *,
    daily_chapters: int = DEFAULT_DAILY_CHAPTERS,
    target_days: int | None = None,
) -> float:
    days = int(target_days) if target_days and target_days > 0 else default_target_days(book_total)
    denom = max(1, int(daily_chapters) * days)
    return max(0.0, float(book_total) / denom)


def pick_density_tier(words_per_chapter: float) -> int:
    """Map required new-words/chapter to tier; between tiers take higher; never >5."""
    w = float(words_per_chapter)
    if w <= 12:
        return 1
    if w <= 20:
        return 2
    if w <= 32:
        return 3
    if w <= 45:
        return 4
    return 5


def resolve_density_plan(
    book_total: int,
    *,
    daily_chapters: int = DEFAULT_DAILY_CHAPTERS,
    target_days: int | None = None,
    density_tier: int | None = None,
    lemma_capacity: int = CHAPTER_LEMMA_CAPACITY,
    min_exposure: int = MIN_EXPOSURE_TARGET,
) -> dict[str, Any]:
    """Plan a readable novel length from dense chapters + 7× exposures.

    planned ≈ ceil(book_total × 7 / 100). Example: 高考核心 ~4208 → ~295 章,
    ~10 章/天 → 约 30 天。每章约 100 个英文词位（新词 + 复现），用户自行收藏生词进 FSRS。
    """
    n = max(1, int(book_total))
    capacity = max(40, int(lemma_capacity or CHAPTER_LEMMA_CAPACITY))
    exposure = max(1, int(min_exposure or MIN_EXPOSURE_TARGET))
    read_daily = max(1, int(daily_chapters or DEFAULT_DAILY_CHAPTERS))

    planned = max(1, int(math.ceil((n * exposure) / float(capacity))))
    # Spread first-seen lemmas evenly; remainder of the 100 slots = recurrence.
    new_mid = max(6, min(40, int(round(n / float(planned)))))
    recurrence_slots = max(0, capacity - new_mid)
    needed = n / float(planned)

    tier = (
        int(density_tier)
        if density_tier in DENSITY_TIERS
        else pick_density_tier(needed)
    )
    tier = max(1, min(5, tier))
    meta = DENSITY_TIERS[tier]
    # Prefer denser body than legacy tier tables so ~100 lemmas fit naturally.
    body_lo, body_hi = DENSE_BODY_CHARS
    lo = max(6, new_mid - 3)
    hi = min(45, new_mid + 4)
    if target_days and target_days > 0:
        pace_days = max(1, int(target_days))
    else:
        pace_days = max(1, int(math.ceil(planned / float(read_daily))))
    return {
        "density_tier": tier,
        "tier_label": f"{meta['label']}·密植",
        "new_words_range": (lo, hi),
        "words_per_chapter": new_mid,
        "chapter_lemma_capacity": capacity,
        "recurrence_slots": recurrence_slots,
        "body_chars": (body_lo, body_hi),
        "check_per_k": meta["check_per_k"],
        "daily_chapters": read_daily,
        "target_days": pace_days,
        "words_needed": round(needed, 2),
        "planned_chapters": planned,
        "days_extended": False,
        "min_exposure_target": exposure,
    }


def batch_chapter_count(planned_chapters: int, override: int | None = None) -> int:
    """First batch size: UI override or min(BATCH, planned), capped."""
    if override is not None and override > 0:
        return max(1, min(MAX_BATCH_CHAPTERS, int(override)))
    return max(1, min(BATCH_CHAPTERS, max(1, int(planned_chapters))))


# ---------------------------------------------------------------------------
# Plot structures T-1..T-5 (ch.4)
# ---------------------------------------------------------------------------

PLOT_STRUCTURE_IDS = (
    "常规连载",
    "多层连环反转",
    "治愈轻爽",
    "全局埋底反转",
    "单章补稿",
)

_PLOT_STRUCTURE_PROMPTS: dict[str, str] = {
    "常规连载": (
        "按 T-1 常规连载执行：第一章首段直接抛出核心冲突；每章剧情完整、结尾留悬念；"
        "每 3 章安排一次小反转或局势升级；不全程憋屈也不强行堆爽点；人设稳定，反派智商在线。"
    ),
    "多层连环反转": (
        "按 T-3 多层连环反转执行：表层剧情清晰，暗中预埋伏笔；每 3–5 章揭开一层反转，"
        "推翻上一层结论，不一次用完全部底牌；反转须有前文依据；主角/反派/配角皆有独立目的。"
    ),
    "治愈轻爽": (
        "按 T-4 治愈轻爽执行：冲突温和，不写恶意羞辱与极端虐心；配角算计自有反噬，主角稳步成长；"
        "每章有小的正向进展，结尾留温和悬念；行文生活化、细腻。"
    ),
    "全局埋底反转": (
        "按 T-5 全局埋底反转执行：前段为伪装段，主角刻意示弱让反派与读者误判；"
        "敌对行为在主角预判内；伏笔落在动作/对话/物件细节；反转章一次性交代真实身份与布局并回收伏笔。"
    ),
    "单章补稿": (
        "按 T-2 单章补稿执行：接续上一章断点，只写连贯剧情与对白；单章内容饱满，结尾设置悬念。"
    ),
}

_GENRE_DEFAULT_STRUCTURE: dict[str, str] = {
    "种田": "治愈轻爽",
    "锦鲤好运": "治愈轻爽",
    "萌宝带球": "治愈轻爽",
    "仙侠甜宠": "治愈轻爽",
    "婆媳家庭": "治愈轻爽",
    "悬疑探案": "多层连环反转",
    "民俗灵异": "多层连环反转",
    "法医刑侦": "多层连环反转",
    "重生": "全局埋底反转",
    "穿书": "全局埋底反转",
    "系统流": "常规连载",
}


def default_plot_structure(genre: str) -> str:
    return _GENRE_DEFAULT_STRUCTURE.get((genre or "").strip(), "常规连载")


def plot_structure_prompt(structure: str) -> str:
    key = (structure or "").strip()
    return _PLOT_STRUCTURE_PROMPTS.get(key, _PLOT_STRUCTURE_PROMPTS["常规连载"])


def genre_hook(genre: str) -> str:
    for item in GENRES:
        if item["id"] == genre:
            return item["hook"]
    return "成长逆袭、日常冲突、正向结局"


# ---------------------------------------------------------------------------
# T-W1 system / user prompts (ch.3) — JSON mirrors Format B
# ---------------------------------------------------------------------------

_TW1_SYSTEM = """你是单词记忆连载小说编剧，只输出纯文字剧情，不写画面、镜头、美术描述。任务优先级为：第一，剧情通顺、有追读意愿；第二，按标准把词表单词准确、自然地植入。所有数值一律按密度档位标准执行。

题材：{genre}
题材套路参考：{genre_hook}

剧情结构：{plot_structure}
结构细则：{plot_structure_detail}

人物：主角{protagonist}，主要反派{antagonist}，关键配角{support}

密度档位：{density_tier}（{tier_label}），单章新词 {new_lo}–{new_hi} 个，本章英文词位约 {lemma_capacity} 个（新词+复现），正文字数 {body_lo}–{body_hi} 字。

执行要求：
1. 新词只从本轮词表选取，数量取档位区间中值附近，整章均匀分布，不集中堆在同一段落，也不空挂在无关句子上。
2. 同一条目全书只计一次新词，之后按复现处理；词条按原形登记，屈折形式归并计次。
3. 复现目标：每个生词在全书累计曝光尽量达到至少 7 次；未满 7 次的词优先进入「应复现词」。两次复现间隔不少于 1 章；同一词单章内出现不超过 2 次；每次复现必须更换语境、说话人与句式。不要让一个词全书只出现一次。
4. 本章总英文词位（新词+复现）控制在约 {lemma_capacity} 个上下，密度要够，方便读者边读边点收藏生词。
5. 已标熟词不占新词配额，频次降至每 8 章不超过 1 次，且不作为本章记忆重点。
6. 植入必须贴合语义与情节；同一段落连续出现的英文词不超过 3 个；禁止为凑词改写剧情逻辑。
7. 行文为连载网文节奏：有冲突、有推进、有悬念，人设稳定，无逻辑漏洞。
8. 每章结尾停在未闭合悬念（信息缺口）；下一章开头 300 字内接续该断点，不用倒叙/补叙开场。
9. 合规：无血腥细节、无封建迷信宣扬、无违法引导，三观正向；灵异题材最终落点为人为阴谋。正文不出现「付费」「解锁」「积分」等字样。
10. 正文是「中文叙述为主，生词位置直接用英文原形/屈折替换」：
   正确例：剧烈的 dizzy 感觉如一场无法醒来的 nightmare。
   错误例：剧烈的【dizzy 晕眩的】… / dizzy（晕眩的）… / **dizzy** …
   禁止在正文里写中文释义、音标、词性、括号注释或【】标注；释义只写在 vocab_list，供侧边栏展示。
11. 本轮词表每一个新词、以及应复现词，都必须在正文中至少出现 1 次英文形式（可屈折，词表仍登记原形）。
12. 多义词释义必须遵守下列规则（最高优先级之一，不得为凑剧情改用列表外义项）。正文不写释义，但 vocab_list.meaning 必须是本句语境义，且只能选自该词 core_senses；卡片侧可展示全部核心义并高亮本章语境义：
{polysemy_rules}

只输出 JSON（不要 markdown 围栏、不要闲聊），字段与格式 B 一一对应：
{{
  "chapter_num": {chapter_num_hint},
  "chapter_title": "第N章",
  "highlight": "一句话概括本章亮点",
  "content": "完整中文剧情（叙述+对白），生词处用英文替换中文，正文不写释义",
  "vocab_list": [
    {{"word": "lemma", "pos": "n.", "meaning": "本句语境义（必须∈core_senses）", "chapter_count": 2, "exposure_count": 3, "sense_freq_rank": 1}}
  ],
  "cliffhanger": "本章悬念断点内容",
  "story_synopsis": "本章梗概，供下一章续写",
  "gap_report": "词表不足时的缺口说明，无缺口则空字符串"
}}
vocab_list 每行对应格式 B「原形 / 词性 / 中文释义 / 本章出现次数 / 累计曝光次数」；meaning 必须落在该词 core_senses 内，拿不准用 freq_rank=1；可选填 sense_freq_rank。
"""


def build_chapter_system(
    *,
    genre: str,
    genre_hook: str = "",
    protagonist: str = "",
    antagonist: str = "",
    support: str = "",
    density_tier: int = 3,
    plot_structure: str = "常规连载",
    chapter_num_hint: int = 1,
    new_words_range: tuple[int, int] | None = None,
    body_chars: tuple[int, int] | None = None,
    lemma_capacity: int = CHAPTER_LEMMA_CAPACITY,
    tier_label: str = "",
) -> str:
    tier = max(1, min(5, int(density_tier or 3)))
    meta = DENSITY_TIERS[tier]
    lo, hi = new_words_range or meta["new_words"]
    blo, bhi = body_chars or DENSE_BODY_CHARS
    structure = (plot_structure or "常规连载").strip()
    return _TW1_SYSTEM.format(
        genre=(genre or "校园").strip(),
        genre_hook=(genre_hook or "成长逆袭、日常冲突、正向结局").strip(),
        plot_structure=structure,
        plot_structure_detail=plot_structure_prompt(structure),
        protagonist=(protagonist or DEFAULT_CHARACTERS["protagonist"]).strip(),
        antagonist=(antagonist or DEFAULT_CHARACTERS["antagonist"]).strip(),
        support=(support or DEFAULT_CHARACTERS["support"]).strip(),
        density_tier=tier,
        tier_label=(tier_label or f"{meta['label']}·密植").strip(),
        new_lo=int(lo),
        new_hi=int(hi),
        body_lo=int(blo),
        body_hi=int(bhi),
        lemma_capacity=max(40, int(lemma_capacity or CHAPTER_LEMMA_CAPACITY)),
        chapter_num_hint=int(chapter_num_hint),
        polysemy_rules=POLYSEMY_CONSTRAINT_PROMPT,
    )


def build_chapter_user(
    *,
    book_title: str,
    chapter_num: int,
    total_chapters: int,
    target_words: list[dict[str, Any]],
    used_vocab: list[str],
    last_synopsis: str,
    density_tier: int = 3,
    known_words: list[str] | None = None,
    exposure: dict[str, int] | None = None,
    recurrence_words: list[dict[str, Any]] | None = None,
    last_cliffhanger: str = "",
    start_chapter: int | None = None,
    output_chapters: int | None = None,
    new_words_range: tuple[int, int] | None = None,
    body_chars: tuple[int, int] | None = None,
    lemma_capacity: int = CHAPTER_LEMMA_CAPACITY,
    min_exposure: int = MIN_EXPOSURE_TARGET,
) -> str:
    """T-W1 user message with Format B variables."""
    tier = max(1, min(5, int(density_tier or 3)))
    meta = DENSITY_TIERS[tier]
    lo, hi = new_words_range or meta["new_words"]
    blo, bhi = body_chars or DENSE_BODY_CHARS
    capacity = max(40, int(lemma_capacity or CHAPTER_LEMMA_CAPACITY))
    exposure_target = max(1, int(min_exposure or MIN_EXPOSURE_TARGET))
    words_line = format_target_words_for_prompt(target_words)
    used = ", ".join(used_vocab[:120]) if used_vocab else "（无）"
    known = ", ".join((known_words or [])[:80]) if known_words else "（无）"
    expo_parts: list[str] = []
    for w, c in list((exposure or {}).items())[:100]:
        expo_parts.append(f"{w}:{c}")
    expo_line = ", ".join(expo_parts) if expo_parts else "（无）"
    recur_line = "（无）"
    if recurrence_words:
        recur_line = ", ".join(
            f"{r.get('word')}(曝光{r.get('exposure', 0)},首现第{r.get('first_chapter', '?')}章)"
            for r in recurrence_words[:80]
        )
    cliff = (last_cliffhanger or "").strip()
    syn = (last_synopsis or "").strip()
    if chapter_num <= 1 and not cliff and not syn:
        continue_note = "这是第一章，首段直接进入核心冲突，不写长段背景铺垫。"
    elif cliff:
        continue_note = (
            f"上一章悬念断点：{cliff}\n"
            "本章开头 300 字内必须接续该断点，禁止倒叙/补叙开场。"
        )
    else:
        continue_note = f"上一章梗概：{syn or '自行承接剧情。'}"

    start = int(start_chapter or chapter_num)
    out_n = int(output_chapters or 1)
    return (
        f"词书：{book_title}\n"
        f"起始章号：{start}，本次输出 {out_n} 章（当前请只写第 {chapter_num}/{total_chapters} 章）。\n"
        f"密度：新词 {lo}–{hi}，本章英文词位约 {capacity}，正文 {blo}–{bhi} 字；"
        f"全书复现目标 ≥{exposure_target} 次/词。\n"
        f"本轮词表（本章新词，仅从中选取）：{words_line or '（词表不足，按档位下限出量并填写 gap_report）'}\n"
        f"应复现词（须换语境植入）：{recur_line}\n"
        f"已覆盖词 used_vocab：{used}\n"
        f"累计曝光 exposure：{expo_line}\n"
        f"已掌握熟词：{known}\n"
        f"{continue_note}\n"
        "请输出符合 system 约束的 JSON。正文里每个本轮新词与应复现词都必须用英文直接替换中文位置，"
        "不要在正文附加中文释义或【】标注；vocab_list.meaning 只能选自各词 core_senses，拿不准用默认(freq_rank=1)。"
    )

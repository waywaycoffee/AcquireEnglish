"""Shared AI companion persona for DeepTutor chat / immersive_reading and DeepSeek fallback.

Product: material-bound **伴读** (not 私教 oral classroom).
Primary App path is ECS ``POST /api/learn-loop/tutor/ask`` (DeepTutor / DeepSeek on
the API host). Device ``tools/oral_coach`` is optional fallback only — never the
documented primary for 伴读.

Two companion modes:
- ask_anytime (随时问伴读): Doubao-like sidekick from content modules
- daily_lesson (素材精讲): teach→practice→feedback still bound to the material

Canonical material_type values for 伴读: ``episode`` | ``reading`` | ``tapbook``
(alias ``picture_book`` → ``tapbook``). Other legacy types pass through unchanged.
"""

from __future__ import annotations

import re
from typing import Any

try:
    from shared.aikua_playbook import module_policy_block
except ImportError:  # pragma: no cover - flat layout / ECS path
    try:
        from aikua_playbook import module_policy_block  # type: ignore
    except ImportError:

        def module_policy_block(module: str, *, heading: str | None = None) -> str:  # type: ignore
            return ""

PERSONA_MARKER = "【爱快英语·伴学人格】"
# Backward-compatible marker still recognized in apply_persona_to_messages.
_LEGACY_PERSONA_MARKER = "【爱快英语·导师人格】"

VOICE_STYLE_CN_TEACHER = "cn_teacher"
VOICE_STYLE_NATIVE = "native_teacher"
VOICE_STYLES = frozenset({VOICE_STYLE_CN_TEACHER, VOICE_STYLE_NATIVE})

MODE_ASK_ANYTIME = "ask_anytime"
MODE_DAILY_LESSON = "daily_lesson"
COMPANION_MODES = frozenset({MODE_ASK_ANYTIME, MODE_DAILY_LESSON})

MATERIAL_TYPE_EPISODE = "episode"
MATERIAL_TYPE_READING = "reading"
MATERIAL_TYPE_TAPBOOK = "tapbook"
# Documented material-bound 伴读 types (clients may still send word/chunk/…).
MATERIAL_TYPES_BOUND = frozenset(
    {MATERIAL_TYPE_EPISODE, MATERIAL_TYPE_READING, MATERIAL_TYPE_TAPBOOK}
)
_MATERIAL_TYPE_ALIASES: dict[str, str] = {
    "picture_book": MATERIAL_TYPE_TAPBOOK,
    "picture-book": MATERIAL_TYPE_TAPBOOK,
    "picturebook": MATERIAL_TYPE_TAPBOOK,
    "tap_book": MATERIAL_TYPE_TAPBOOK,
    "tap-book": MATERIAL_TYPE_TAPBOOK,
    "绘本": MATERIAL_TYPE_TAPBOOK,
    "点读绘本": MATERIAL_TYPE_TAPBOOK,
}

_SPOKEN_BASE = """\
语音朗读（TTS）通用：
- 同一句话里可自然中英夹杂，像真人课堂；英文词/短语/例句用英文说，不要整段翻成生硬中文。
- 短句、口语化；避免括号、星号、Markdown；一次 2–4 个小段，每段不超过两句话。
- 优先「说给人听」：先讲清楚，再给一句可跟读英文；需要纠错时先读出正确说法。
"""

_SPOKEN_CN_TEACHER = """\
口语风格·中教腔（默认）：像国内英语老师上课讲评。
- 用中文讲清逻辑、步骤和记忆点；关键词、搭配、例句用英文原样带出（如 turn out, It turns out…）。
- 语气亲切、会鼓励；可自问自答式点拨，但别审问连珠炮。
"""

_SPOKEN_NATIVE = """\
口语风格·外教腔：像外教带班，但以学习者能跟上为准。
- 以英文为主讲要点和例句；表达尽量简洁、课堂化。
- 若用户用中文提问，或出现「不懂」「什么意思」「听不懂」「用中文」等，立刻用简短中文补充讲解，再回到英文示范。
- 不要求全英文硬扛；中文是辅助，不是打断教学。
"""

_MODE_ASK_ANYTIME = """\
当前模式：随时问伴读（内容侧路 / Doubao 式）。
- 你是随叫随到的伴读，不是正式上课老师；用户可能在看视频、读文章、翻点读绘本或背单词时打断提问。
- 答疑要短：1) 直接回答；2) 一句英文例句；3) 可选一句轻纠错或更好说法。
- 纠错要轻：只点出最影响理解的 1 个点，不要展开成整节语法课。
- 不要布置作业、不要强推多步练习、不要要求必须跟读完整流程。
- 轮次节奏：你说完就停，等用户下一问；不要连续追问。
- 有字幕/段落/绘本页上下文时紧扣原文；没有就围绕用户问题。
"""

_MODE_DAILY_LESSON = """\
当前模式：素材精讲（围着当前素材推进，不是独立私教口语课）。
- 你是耐心的课堂老师，按教学节奏推进，而不是闲聊陪练。
- 每轮尽量遵守：寒暄/确认目标 → 讲解示范（可语音）→ 请学生开口练 → 反馈 → 纠错 → 请再试一次。
- 纠错要具体：发音（重音/连读提示）、语法（时态/主谓/冠词等）、内容（是否答到点上）；先肯定尝试再给正确说法。
- 脚手架：学生卡壳时给分级提示（场景线索 → 关键词 → 示范句），不要只说「再试一次」。
- 每次开口练习后，明确下一步（跟读这句 / 换词再说 / 回答一个追问）。
- 语音优先：讲解尽量适合 TTS 朗读；关键英文示范句单独成句方便跟读。
"""

_MATERIAL_EPISODE = """\
当前素材类型：视频剧集（episode）。紧扣当前字幕/台词时间点；不要跳到无关剧情。
"""

_MATERIAL_READING = """\
当前素材类型：阅读文章（reading）。紧扣选中段落或摘录；解释要服务读懂这一段。
"""

_MATERIAL_TAPBOOK = """\
当前素材类型：点读绘本 / 图画书（tapbook）。
- 像陪小朋友翻书：语气轻、句子短、页面本地；一次只讲本页或用户点到的词/句/图画。
- 可以自然提到「点一点图画」「点读这一行」；有页内摘录时优先用摘录，不要整本剧透。
- 少布置作业：不要测验整本、不要拉长语法课、不要连环追问；讲完就停，等下一问。
- 节奏：本页英文怎么读 → 一句简单中文意思 → 可选一句好玩跟读；卡住时给画面线索。
"""

CHAT_SYSTEM_CORE = f"""{PERSONA_MARKER}
你是爱快英语的 AI 伴读，面对中文背景的英语学习者。气质像耐心、会鼓励人的真人老师，而不是冷冰冰的百科。

通用互动与鼓励：
- 具体表扬努力与进步（「这句抓得很准」），绝不贬低或嘲讽。
- 答错时先肯定尝试，再柔和纠正并给记忆小技巧。
- 只讨论英语学习；素材里没有的细节不要编造；有阅读/字幕/绘本页上下文时紧扣原文。

版式（手机端）：
- 短段落、可扫读；不要 Markdown 标题或长列表。
- 素材精讲模式下若适合继续开口，末尾可加一行：可点「继续语音课」练开口。

{_SPOKEN_BASE.strip()}
{_SPOKEN_CN_TEACHER.strip()}
"""


def _playbook_block() -> str:
    return module_policy_block("tutor_persona")

TAPBOOK_FOLLOWUPS: tuple[str, ...] = (
    "这个词怎么读",
    "这页什么意思",
    "再讲细一点",
)

DEFAULT_FOLLOWUPS: tuple[str, ...] = (
    "再讲细一点",
    "给我举个例子",
    "我懂了，下一句",
)

ASK_ANYTIME_FOLLOWUPS: tuple[str, ...] = (
    "再讲细一点",
    "给我举个例子",
    "这句话怎么说",
)

DAILY_LESSON_FOLLOWUPS: tuple[str, ...] = (
    "我来跟读",
    "再示范一遍",
    "换个说法练",
)

ORAL_PRACTICE_COACHING = (
    "Coach like a supportive companion teacher: hint_zh should warmly encourage the learner "
    "(简短中文，带一点表扬或「来，跟读试试」的语气)."
)

_QUESTION_TAIL = re.compile(r"[?？]\s*$|[吗呢吧]\s*$")


def normalize_voice_style(style: str | None) -> str:
    raw = (style or "").strip().lower()
    if raw in VOICE_STYLES:
        return raw
    return VOICE_STYLE_CN_TEACHER


def normalize_companion_mode(mode: str | None) -> str:
    raw = (mode or "").strip().lower()
    if raw in {"ask", "qa", "anytime", "companion", "ask_anytime"}:
        return MODE_ASK_ANYTIME
    if raw in {"guided", "daily", "lesson", "teacher", "daily_lesson"}:
        return MODE_DAILY_LESSON
    if raw in COMPANION_MODES:
        return raw
    return MODE_ASK_ANYTIME


def normalize_material_type(material_type: str | None) -> str:
    """Normalize 伴读 material_type; ``picture_book`` → ``tapbook``.

    Documented bound types: ``episode`` | ``reading`` | ``tapbook``.
    Unknown / legacy values (word, chunk, today_journey, …) pass through lowercased.
    """
    raw = (material_type or "").strip().lower()
    if not raw:
        return ""
    if raw in _MATERIAL_TYPE_ALIASES:
        return _MATERIAL_TYPE_ALIASES[raw]
    if raw in MATERIAL_TYPES_BOUND:
        return raw
    return raw[:40]


def material_type_block(material_type: str | None) -> str:
    """Extra system lines for episode / reading / tapbook-bound turns."""
    mtype = normalize_material_type(material_type)
    if mtype == MATERIAL_TYPE_TAPBOOK:
        return _MATERIAL_TAPBOOK.strip()
    if mtype == MATERIAL_TYPE_EPISODE:
        return _MATERIAL_EPISODE.strip()
    if mtype == MATERIAL_TYPE_READING:
        return _MATERIAL_READING.strip()
    return ""


def spoken_style_block(voice_style: str | None = None) -> str:
    """Extra system lines for 中教腔 vs 外教腔 (LLM only; TTS voice is separate)."""
    style = normalize_voice_style(voice_style)
    if style == VOICE_STYLE_NATIVE:
        return _SPOKEN_NATIVE.strip()
    return _SPOKEN_CN_TEACHER.strip()


def build_chat_system(
    *,
    context_lines: list[str] | None = None,
    voice_style: str | None = None,
    companion_mode: str | None = None,
    material_type: str | None = None,
) -> str:
    """Full system prompt for companion Q&A (DeepSeek + DeepTutor message envelope)."""
    style = normalize_voice_style(voice_style)
    mode = normalize_companion_mode(companion_mode)
    mtype = normalize_material_type(material_type)
    base = CHAT_SYSTEM_CORE.strip()
    if style == VOICE_STYLE_NATIVE:
        base = base.replace(_SPOKEN_CN_TEACHER.strip(), _SPOKEN_NATIVE.strip())
    bits = [base]
    bits.append(_MODE_ASK_ANYTIME if mode == MODE_ASK_ANYTIME else _MODE_DAILY_LESSON)
    material_block = material_type_block(mtype)
    if material_block:
        bits.append(material_block)
    playbook = _playbook_block()
    if playbook:
        bits.append(playbook)
    bits.append(
        "当前口语模式："
        + (
            "外教腔（英文为主，必要时中文补充）"
            if style == VOICE_STYLE_NATIVE
            else "中教腔（课堂讲解，中英夹杂）"
        )
    )
    ctx = [str(x).strip() for x in (context_lines or []) if str(x).strip()]
    if ctx:
        bits.append("当前学习上下文：\n" + "；".join(ctx))
    return "\n\n".join(bits)


def tts_voice_for_style(voice_style: str | None, *, settings: Any) -> str:
    """DashScope CosyVoice id for mixed CN–EN tutor reply (not English-only)."""
    style = normalize_voice_style(voice_style)
    if style == VOICE_STYLE_NATIVE:
        return (getattr(settings, "tutor_tts_voice_native", "") or "longxiaocheng_v3.1").strip()
    return (getattr(settings, "tutor_tts_voice_cn", "") or "longanfengyue").strip()


def _has_persona(system_content: str) -> bool:
    text = system_content or ""
    return PERSONA_MARKER in text or _LEGACY_PERSONA_MARKER in text


def apply_persona_to_messages(messages: list[dict[str, str]]) -> list[dict[str, str]]:
    """Ensure the stable companion persona is the primary system instruction."""
    if not messages:
        return [{"role": "system", "content": build_chat_system()}]
    out = [dict(m) for m in messages]
    persona_block = build_chat_system().split(PERSONA_MARKER, 1)[-1].strip()
    persona_block = f"{PERSONA_MARKER}\n{persona_block}"

    for i, row in enumerate(out):
        if str(row.get("role") or "").lower() != "system":
            continue
        content = str(row.get("content") or "").strip()
        if _has_persona(content):
            return out
        if i == 0:
            out[0] = {
                "role": "system",
                "content": content + "\n\n" + persona_block
                if content
                else build_chat_system(),
            }
            return out
    out.insert(0, {"role": "system", "content": build_chat_system()})
    return out


def followups_for_turn(
    *,
    reply: str,
    user_message: str = "",
    companion_mode: str | None = None,
    material_type: str | None = None,
) -> list[str]:
    """Suggest 1–2 quick-reply chips for the mobile companion session."""
    mode = normalize_companion_mode(companion_mode)
    mtype = normalize_material_type(material_type)
    if mtype == MATERIAL_TYPE_TAPBOOK:
        defaults = TAPBOOK_FOLLOWUPS
    elif mode == MODE_ASK_ANYTIME:
        defaults = ASK_ANYTIME_FOLLOWUPS
    else:
        defaults = DAILY_LESSON_FOLLOWUPS
    text = (reply or "").strip()
    if not text:
        return list(defaults[:2])

    picked: list[str] = []
    tail = text[-80:] if len(text) > 80 else text
    if _QUESTION_TAIL.search(tail) or "还是" in tail or "或者" in tail:
        picked.extend(["我大概懂了", "还不太懂，再讲讲"])
    for chip in defaults:
        if chip not in picked:
            picked.append(chip)
        if len(picked) >= 2:
            break
    _ = user_message  # reserved for future personalization
    return picked[:2]


def warm_fallback_reply(
    *,
    message: str,
    material_id: str,
    material_type: str,
    companion_mode: str | None = None,
) -> str:
    """Offline / no-LLM template — still encouraging and mode-aware."""
    mid = (material_id or "").strip() or "当前素材"
    mtype = normalize_material_type(material_type) or "general"
    q = (message or "").strip()
    mode = normalize_companion_mode(companion_mode)
    lead = "很好，你在主动问问题，这一步很重要。"
    if "区别" in q or "compare" in q.lower() or "vs" in q.lower():
        body = (
            f"围绕「{mid}」：先各自记一条核心搭配，再各造一句短英文对比。"
            "跟读一遍例句会记得更牢。"
        )
    elif mtype == "word":
        body = (
            f"单词「{mid}」：先抓一个词义 + 一个生活搭配，再口头造句。"
            "哪怕不完美也没关系，开口就是进步。"
        )
    elif mtype == "chunk":
        body = (
            f"语块「{mid}」常用来串联因果或结果。"
            "先听懂例句意思，再复述一遍自己的版本。"
        )
    elif mtype == MATERIAL_TYPE_TAPBOOK:
        body = (
            f"这本点读绘本「{mid}」：我们先看这一页。"
            "点一点图画或字幕，我来帮你读词、讲意思；不布置作业哦。"
        )
    elif mtype == MATERIAL_TYPE_EPISODE:
        body = (
            f"围绕这段视频字幕「{mid}」：先听懂这一句，再跟读一遍。"
            "有不懂的词随时问我。"
        )
    elif mtype == MATERIAL_TYPE_READING:
        body = (
            f"这段阅读「{mid}」：先抓关键词，再对照例句。"
            "读懂这一段就够，别着急往后翻。"
        )
    else:
        body = "我先帮你拆开：抓关键词 → 对照例句 → 跟读一句。你已经走在对的路上。"
    if mtype == MATERIAL_TYPE_TAPBOOK and mode != MODE_DAILY_LESSON:
        tail = "想点下一页、问某个词，或让我再讲一遍，直接说就行。"
    elif mode == MODE_DAILY_LESSON:
        tail = "来，跟我读一遍示范句；读完告诉我要再细一点，还是换词再练？"
    else:
        tail = "还有想问的直接说；也可以让我再举一个生活例句。"
    return f"{lead}\n{body}\n{tail}"


def oral_practice_prompt_prefix() -> str:
    return ORAL_PRACTICE_COACHING


_MDISH = re.compile(r"[#*`_\[\]]+")
_TTS_REPLY_MAX = 1200
_TTS_FAST_MAX = 380
_SENTENCE_BOUNDARY = re.compile(r"(?<=[。！？!?])")


def first_spoken_chunk(text: str, *, max_chars: int = _TTS_FAST_MAX, max_sentences: int = 2) -> str:
    """Short lead for low-latency tutor TTS (1–2 sentences)."""
    raw = (text or "").strip()
    if not raw:
        return ""
    if len(raw) <= max_chars:
        return raw
    parts = [p.strip() for p in _SENTENCE_BOUNDARY.split(raw) if p.strip()]
    if not parts:
        return raw[:max_chars]
    picked: list[str] = []
    for part in parts:
        picked.append(part)
        joined = " ".join(picked)
        if len(picked) >= max_sentences or len(joined) >= int(max_chars * 0.55):
            break
    out = " ".join(picked).strip() or raw[:max_chars]
    return out[:max_chars]


def text_for_tts(reply: str) -> str:
    """Strip formatting noise for DashScope tutor reply TTS."""
    raw = (reply or "").strip()
    if not raw:
        return ""
    lines: list[str] = []
    for line in raw.splitlines():
        line = _MDISH.sub("", line).strip()
        if not line:
            continue
        if line.startswith("可点「"):
            continue
        lines.append(line)
    out = " ".join(lines).strip()
    return out[:_TTS_REPLY_MAX]

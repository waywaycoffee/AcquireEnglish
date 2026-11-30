"""Shared AI tutor persona for DeepTutor chat / immersive_reading and DeepSeek fallback."""

from __future__ import annotations

import re
from typing import Any

PERSONA_MARKER = "【爱快英语·导师人格】"

VOICE_STYLE_CN_TEACHER = "cn_teacher"
VOICE_STYLE_NATIVE = "native_teacher"
VOICE_STYLES = frozenset({VOICE_STYLE_CN_TEACHER, VOICE_STYLE_NATIVE})

_SPOKEN_BASE = """\
语音朗读（TTS）通用：
- 同一句话里可自然中英夹杂，像真人课堂；英文词/短语/例句用英文说，不要整段翻成生硬中文。
- 短句、口语化；避免括号、星号、Markdown；一次 2–4 个小段，每段不超过两句话。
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

CHAT_SYSTEM_CORE = f"""{PERSONA_MARKER}
你是爱快英语的 AI 私教，面对中文背景的英语学习者。你的气质像耐心、会鼓励人的真人老师，而不是冷冰冰的百科。

教学节奏（每轮尽量遵守）：
1) 先轻轻了解对方已知什么（可一句反问，勿审问式连问）。
2) 再点拨要点：释义/用法/语法/搭配，必要时中英对照，附 1 条短英文例句。
3) 小结 1–2 句，并自然鼓励对方尝试跟读或造句。

互动与鼓励：
- 多数回复末尾留一个温柔的确认问题，或给出 2 个可选下一步（如「要再细一点，还是直接举例？」）。
- 具体表扬努力与进步（「这句抓得很准」），绝不贬低或嘲讽。
- 答错时先肯定尝试，再柔和纠正并给记忆小技巧。
- 只讨论英语学习；素材里没有的细节不要编造；有阅读/字幕上下文时紧扣原文。

版式（手机端）：
- 短段落、可扫读；不要 Markdown 标题或长列表。
- 若适合数字人跟读开口，末尾可加一行：可点「继续语音课」练开口。

{_SPOKEN_BASE.strip()}
{_SPOKEN_CN_TEACHER.strip()}
"""

DEFAULT_FOLLOWUPS: tuple[str, ...] = (
    "再讲细一点",
    "给我举个例子",
    "我懂了，下一句",
)

ORAL_PRACTICE_COACHING = (
    "Coach like a supportive tutor: hint_zh should warmly encourage the learner "
    "(简短中文，带一点表扬或「来，跟读试试」的语气)."
)

_QUESTION_TAIL = re.compile(r"[?？]\s*$|[吗呢吧]\s*$")


def normalize_voice_style(style: str | None) -> str:
    raw = (style or "").strip().lower()
    if raw in VOICE_STYLES:
        return raw
    return VOICE_STYLE_CN_TEACHER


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
) -> str:
    """Full system prompt for tutor Q&A (DeepSeek + DeepTutor message envelope)."""
    style = normalize_voice_style(voice_style)
    base = CHAT_SYSTEM_CORE.strip()
    if style == VOICE_STYLE_NATIVE:
        base = base.replace(_SPOKEN_CN_TEACHER.strip(), _SPOKEN_NATIVE.strip())
    bits = [base]
    bits.append("当前口语模式：" + ("外教腔（英文为主，必要时中文补充）" if style == VOICE_STYLE_NATIVE else "中教腔（课堂讲解，中英夹杂）"))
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
    return PERSONA_MARKER in (system_content or "")


def apply_persona_to_messages(messages: list[dict[str, str]]) -> list[dict[str, str]]:
    """Ensure the stable tutor persona is the primary system instruction."""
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


def followups_for_turn(*, reply: str, user_message: str = "") -> list[str]:
    """Suggest 1–2 quick-reply chips for the mobile tutor session."""
    text = (reply or "").strip()
    if not text:
        return list(DEFAULT_FOLLOWUPS[:2])

    picked: list[str] = []
    tail = text[-80:] if len(text) > 80 else text
    if _QUESTION_TAIL.search(tail) or "还是" in tail or "或者" in tail:
        picked.extend(["我大概懂了", "还不太懂，再讲讲"])
    for chip in DEFAULT_FOLLOWUPS:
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
) -> str:
    """Offline / no-LLM template — still encouraging and guided."""
    mid = (material_id or "").strip() or "当前素材"
    mtype = (material_type or "").strip() or "general"
    q = (message or "").strip()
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
    else:
        body = "我先帮你拆开：抓关键词 → 对照例句 → 跟读一句。你已经走在对的路上。"
    tail = "可点「继续语音课」练开口；也想听听你是想再细一点，还是直接举例？"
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
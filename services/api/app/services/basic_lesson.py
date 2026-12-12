"""每天一节课基础课：DeepTutor / DeepSeek / local → scene JSON → 数字人节点脚本."""

from __future__ import annotations

import json
import asyncio
import logging
import re
import uuid
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any

import httpx

from app.config import settings
from app.services import basic_lesson_store as store
from app.services import tutor_local_model
from app.services.llm_env import resolve_deepseek

log = logging.getLogger(__name__)

# Teacher hooks / scene titles: short emphasis only (not long filler).
_HOOK_MAX_CHARS = 24
_HOOK_MAX_WORDS_EN = 8


def shorten_hook_title(raw: str, *, fallback: str = "") -> str:
    """Clamp lesson/scene titles to a short hook for on-screen display."""
    text = re.sub(r"\s+", " ", (raw or "").strip())
    if not text:
        return (fallback or "").strip()[:_HOOK_MAX_CHARS]
    # Prefer the punchy side of "Tree: 从这棵树说起" / "词：钩子".
    for sep in (":", "：", " - ", " — ", "·"):
        if sep in text:
            left, right = text.split(sep, 1)
            left, right = left.strip(), right.strip()
            if right:
                # Chinese hook on the right → keep hook only (header-friendly).
                if re.search(r"[\u4e00-\u9fff]", right):
                    text = right
                elif left and len(left) <= 12 and len(right) <= _HOOK_MAX_CHARS:
                    text = f"{left}{sep}{right}".strip()
                else:
                    text = right
            break
    # Drop obvious filler openers / "从眼前…" padding.
    text = text.replace("从眼前", "从")
    text = re.sub(
        r"^(让我们|今天我们|接下来|首先来看|现在来看)+",
        "",
        text,
    ).strip(" ，,。")
    has_zh = bool(re.search(r"[\u4e00-\u9fff]", text))
    if re.search(r"[A-Za-z]", text) and not has_zh:
        words = text.split()
        if len(words) > _HOOK_MAX_WORDS_EN:
            text = " ".join(words[:_HOOK_MAX_WORDS_EN])
    elif len(text) > _HOOK_MAX_CHARS:
        text = text[:_HOOK_MAX_CHARS].rstrip(" ，,。:：-")
    return text or (fallback or "").strip()[:_HOOK_MAX_CHARS]


class TodayLessonUnavailable(RuntimeError):
    """The tutor could not produce a lesson grounded in today's records."""


_SCENE_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["title", "goal", "scene_list"],
    "properties": {
        "title": {"type": "string"},
        "goal": {"type": "string"},
        "vocab": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "word": {"type": "string"},
                    "gloss": {"type": "string"},
                    "phonetic": {"type": "string"},
                },
                "required": ["word", "gloss"],
            },
        },
        "notes": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {"text": {"type": "string"}},
                "required": ["text"],
            },
        },
        "scene_list": {
            "type": "array",
            "minItems": 5,
            "maxItems": 8,
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["type", "title", "narration", "board", "demo_text"],
                "properties": {
                    "id": {"type": "string"},
                    "mic_state": {"enum": ["on", "off"]},
                    "type": {
                        "enum": [
                            "lecture",
                            "quiz_spoken",
                            "quiz_express",
                            "quiz_choice",
                            "quiz_translate",
                            "summary",
                        ]
                    },
                    "title": {"type": "string"},
                    "narration": {"type": "string"},
                    "board": {"type": "array", "items": {"type": "string"}},
                    "demo_text": {"type": "string"},
                    "question": {"type": "object"},
                    "choices": {"type": "array", "items": {"type": "string"}},
                    "correct_index": {"type": "integer"},
                },
            },
        },
    },
}

_PLAYBOOK_LESSON_HINT = ""
try:
    from shared.aikua_playbook import module_policy_block

    _PLAYBOOK_LESSON_HINT = module_policy_block("basic_lesson")
except ImportError:  # pragma: no cover
    try:
        from aikua_playbook import module_policy_block  # type: ignore

        _PLAYBOOK_LESSON_HINT = module_policy_block("basic_lesson")
    except ImportError:
        _PLAYBOOK_LESSON_HINT = ""

_PROMPT_ZH = """你是爱快英语「每天一节课」伴学的课件编排器。根据给定素材与目标词，生成一节正式课堂课件。

# 教学策略（来自语言学习 Prompt 手册）
- 优先高频、马上能用的表达，不堆砌生僻词。
- 讲解→例句→易混提醒→练习的节奏；练习题设计成一次可完成的小题。
- 对齐学习者水平，先让学员尝试再给完整答案。

# 硬性约束
1. 只输出 JSON，不要 Markdown 围栏或闲聊。
2. scene_list 含 5–8 个场景；类型仅允许 lecture / quiz_spoken / quiz_express / quiz_choice / quiz_translate / summary。
3. lecture：讲解（mic_state 必须 off）；quiz_spoken：跟读（mic_state 必须 on）；quiz_express：自由表达（mic_state 必须 on）；quiz_choice：四选一（mic_state off）；quiz_translate：中译英（mic_state off）。
4. 必须至少包含：1 个语法讲解 lecture（board 写清语法点）、1 个 quiz_spoken、1 个 quiz_choice（四选一）、1 个 quiz_translate（中译英）。若素材是拍照识物/photo，还必须含 1 个 quiz_express。
5. 场景依次完成引入 → 语法点 →（拍照识物时插入「用自己的话说」）→ 跟读 → 四选一 → 中译英 → 小结。title 只能是短钩子（中文 ≤12 字）。旁白用简洁中文（可夹英文词/例句）。quiz_express 旁白必须明确：可试着说英语、说得不地道没关系、不会的部分可用中文、老师会纠正并给地道英文；question.score_mode=express。
6. 整课 title 精简（≤16 字）。target_words 里每个词都要出现，禁止只围着第一个词讲。
7. quiz_spoken 的 reference 必须是学员要说的英文；quiz_choice 必须给 choices（4 个选项）与 correct_index（0–3），question.score_mode=choice；quiz_translate 的 prompt 为中文提示，reference 为标准英文译文，score_mode=translate。
7b. quiz_choice：narration/demo_text 不得念出或写出正确答案；demo_text 只放焦点词（如 pot），choices 才是选项；旁白只说「请选择」类指令。
7c. quiz_translate：board 第一行必须是要译的中文原句；prompt 用「请把「…」译成英文」；demo_text 可放标准英文但上课时不得自动朗读示范句；禁止在旁白里先念出英文答案。
8. 额外提供 vocab（生词+中文 gloss）与 notes（含至少一条语法笔记）。

# 输出格式
{{
  "title": "今日基础课标题",
  "goal": "本节学习目标（一句中文）",
  "vocab": [
    {{"word": "latte", "gloss": "拿铁咖啡", "phonetic": ""}}
  ],
  "notes": [
    {{"text": "语法：I'd like a ... 中 a/an 与可数名词搭配"}}
  ],
  "scene_list": [
    {{
      "id": "s1",
      "type": "lecture",
      "mic_state": "off",
      "title": "语法点",
      "narration": "中文讲解旁白，点明语法现象。",
      "board": ["语法：a/an + 可数名词", "I'd like a latte"],
      "demo_text": "I'd like a latte, please."
    }},
    {{
      "id": "s2",
      "type": "quiz_spoken",
      "mic_state": "on",
      "title": "跟读",
      "narration": "请跟读这句。",
      "board": ["跟读 ≥ 80"],
      "demo_text": "I'd like a latte, please.",
      "question": {{
        "prompt": "请跟读这句话",
        "reference": "I'd like a latte, please.",
        "score_mode": "pronunciation",
        "pass_score": 80
      }}
    }},
    {{
      "id": "s3",
      "type": "quiz_choice",
      "mic_state": "off",
      "title": "四选一",
      "narration": "选出正确英文。",
      "board": ["四选一"],
      "demo_text": "latte",
      "choices": ["latte", "later", "letter", "little"],
      "correct_index": 0,
      "question": {{
        "prompt": "「拿铁」对应哪个单词？",
        "reference": "latte",
        "score_mode": "choice",
        "pass_score": 100,
        "choices": ["latte", "later", "letter", "little"],
        "correct_index": 0,
        "quiz_type": "mcq"
      }}
    }},
    {{
      "id": "s4",
      "type": "quiz_translate",
      "mic_state": "off",
      "title": "中译英",
      "narration": "请把板书上的中文译成英文，本关不用开口。",
      "board": ["我想要一杯拿铁", "中译英"],
      "demo_text": "I'd like a latte, please.",
      "question": {{
        "prompt": "请把「我想要一杯拿铁」译成英文",
        "reference": "I'd like a latte, please.",
        "score_mode": "translate",
        "pass_score": 85,
        "quiz_type": "translate"
      }}
    }}
  ]
}}
"""


_PROMPT_EN = """You are AcquireEnglish's classroom lesson planner for a pure foreign teacher (English-only).

# Hard rules
1. Output JSON only. No markdown fences or chatter.
2. scene_list has 5–8 scenes; types only lecture / quiz_spoken / quiz_express / quiz_choice / quiz_translate / summary.
3. lecture: explain (mic_state off); quiz_spoken: shadowing (mic_state on); quiz_express: free expression (mic_state on); quiz_choice: multiple choice (mic_state off); quiz_translate: Chinese to English writing (mic_state off).
4. Must include: at least 1 grammar lecture (board states the grammar point), 1 quiz_spoken, 1 quiz_choice (4 options + correct_index), 1 quiz_translate. For photo vocabulary lessons, also include 1 quiz_express.
5. Flow: introduce -> grammar -> (photo: free expression) -> shadow -> multiple choice -> translate -> summary. Titles are short hooks (<=6 English words). quiz_express narration must invite trying English, say awkward is fine, Chinese OK for gaps, teacher will rewrite idiomatically; question.score_mode=express.
6. Lesson title short (<=8 words). Narration/title/goal/board/question.prompt English-only except vocab[].gloss; quiz_translate prompt may include Chinese source text.
7. Cover EVERY target_words item. quiz_spoken reference must be exact English to say. quiz_choice needs choices[4] + correct_index + score_mode=choice; narration/demo_text must NOT reveal the correct option (demo_text = focus word only). quiz_translate prompt is Chinese (board[0] = Chinese source), reference is English, score_mode=translate; do not speak the English answer in narration.
8. Also provide vocab and notes (include at least one grammar tip).

# Output shape
{{
  "title": "Lesson title in English",
  "goal": "One-sentence English learning goal",
  "vocab": [
    {{"word": "tree", "gloss": "树", "phonetic": ""}}
  ],
  "notes": [
    {{"text": "Grammar: countable noun needs a/an"}}
  ],
  "scene_list": [
    {{
      "id": "s1",
      "type": "lecture",
      "mic_state": "off",
      "title": "Grammar focus",
      "narration": "Tree is a countable noun. Use a tree / two trees.",
      "board": ["countable: a/an + noun", "a tree / two trees"],
      "demo_text": "There is a big tree in front of me."
    }},
    {{
      "id": "s2",
      "type": "quiz_spoken",
      "mic_state": "on",
      "title": "Shadow the line",
      "narration": "Now you say it with me.",
      "board": ["Shadow >= 80"],
      "demo_text": "There is a big tree in front of me.",
      "question": {{
        "prompt": "Say this sentence",
        "reference": "There is a big tree in front of me.",
        "score_mode": "pronunciation",
        "pass_score": 80
      }}
    }},
    {{
      "id": "s3",
      "type": "quiz_choice",
      "mic_state": "off",
      "title": "Choose one",
      "narration": "Pick the correct word.",
      "board": ["Multiple choice"],
      "demo_text": "tree",
      "choices": ["tree", "three", "free", "tea"],
      "correct_index": 0,
      "question": {{
        "prompt": "Which word means 树?",
        "reference": "tree",
        "score_mode": "choice",
        "pass_score": 100,
        "choices": ["tree", "three", "free", "tea"],
        "correct_index": 0,
        "quiz_type": "mcq"
      }}
    }},
    {{
      "id": "s4",
      "type": "quiz_translate",
      "mic_state": "off",
      "title": "Translate",
      "narration": "Translate the Chinese on the board. No speaking needed.",
      "board": ["我面前有一棵大树", "CN -> EN"],
      "demo_text": "There is a big tree in front of me.",
      "question": {{
        "prompt": "把「我面前有一棵大树」译成英文",
        "reference": "There is a big tree in front of me.",
        "score_mode": "translate",
        "pass_score": 85,
        "quiz_type": "translate"
      }}
    }}
  ]
}}
"""


# Backward-compatible alias (zh default — prefer _prompt_for_style).
_PROMPT = _PROMPT_ZH

_CJK_RE = re.compile(r"[\u4e00-\u9fff]")


def _normalize_explain_style(raw: str | None) -> str:
    text = (raw or "").strip().lower().replace("-", "_")
    if text in {"en", "en_teacher", "native", "native_teacher", "foreign"}:
        return "en_teacher"
    return "zh_teacher"


def _prompt_for_style(style: str) -> str:
    base = _PROMPT_EN if style == "en_teacher" else _PROMPT_ZH
    if _PLAYBOOK_LESSON_HINT:
        return f"{base}\n\n{_PLAYBOOK_LESSON_HINT}"
    return base


def _has_cjk(text: str | None) -> bool:
    return bool(_CJK_RE.search(text or ""))


_CN_PAREN_GLOSS_RE = re.compile(
    r"\s*[\(（][^\)）]*[\u4e00-\u9fff][^\)）]*[\)）]"
)
_CN_DOT_GLOSS_RE = re.compile(r"\s*[·•]\s*[\u4e00-\u9fff].*$")


def _scrub_en_speech_text(text: str | None) -> str:
    """Drop Chinese glosses / characters from teacher-facing EN copy."""
    raw = str(text or "")
    if not raw:
        return ""
    out = _CN_PAREN_GLOSS_RE.sub("", raw)
    out = _CN_DOT_GLOSS_RE.sub("", out)
    out = _CJK_RE.sub("", out)
    out = re.sub(r"[ \t]{2,}", " ", out)
    out = re.sub(r"\s+([,.;:!?])", r"\1", out)
    return out.strip(" \t\n\r-/·•")


def _has_translation_prompt(scene: dict[str, Any]) -> bool:
    question = scene.get("question")
    return scene.get("type") in ("quiz_translate", "translate") or (
        isinstance(question, dict) and question.get("score_mode") == "translate"
    )


def _scrub_en_teacher_payload(payload: dict[str, Any] | None) -> dict[str, Any] | None:
    """Ensure en_teacher speech fields are English-only (vocab gloss untouched)."""
    if not isinstance(payload, dict):
        return payload
    out = dict(payload)
    for key in ("title", "goal"):
        if key in out:
            out[key] = _scrub_en_speech_text(str(out.get(key) or ""))
    for list_key in ("scene_list", "scenes", "segments"):
        rows = out.get(list_key)
        if not isinstance(rows, list):
            continue
        cleaned_rows: list[Any] = []
        for row in rows:
            if not isinstance(row, dict):
                cleaned_rows.append(row)
                continue
            item = dict(row)
            for key in ("title", "narration", "demo_text"):
                if key in item:
                    item[key] = _scrub_en_speech_text(str(item.get(key) or ""))
            board = item.get("board")
            translation_prompt = _has_translation_prompt(item)
            if isinstance(board, list) and not translation_prompt:
                item["board"] = [
                    _scrub_en_speech_text(str(x or ""))
                    for x in board
                    if _scrub_en_speech_text(str(x or ""))
                ]
            elif isinstance(board, str) and not translation_prompt:
                item["board"] = _scrub_en_speech_text(board)
            q = item.get("question")
            if isinstance(q, dict):
                qq = dict(q)
                if "prompt" in qq and not translation_prompt:
                    qq["prompt"] = _scrub_en_speech_text(str(qq.get("prompt") or ""))
                # reference / demo must stay English for shadowing; scrub CJK only.
                if "reference" in qq:
                    qq["reference"] = _scrub_en_speech_text(
                        str(qq.get("reference") or "")
                    )
                item["question"] = qq
            cleaned_rows.append(item)
        out[list_key] = cleaned_rows
    return out


def _payload_has_cjk_speech(payload: dict[str, Any] | None) -> bool:
    """True when teacher-spoken / board fields contain Chinese (not vocab gloss)."""
    if not isinstance(payload, dict):
        return False
    for key in ("title", "goal"):
        if _has_cjk(str(payload.get(key) or "")):
            return True
    scenes = payload.get("scene_list") or payload.get("scenes") or []
    if not isinstance(scenes, list):
        scenes = []
    for row in scenes:
        if not isinstance(row, dict):
            continue
        for key in ("title", "narration"):
            if _has_cjk(str(row.get(key) or "")):
                return True
        if _has_translation_prompt(row):
            continue
        board = row.get("board")
        if isinstance(board, list):
            for item in board:
                if _has_cjk(str(item or "")):
                    return True
        elif isinstance(board, str) and _has_cjk(board):
            return True
        q = row.get("question")
        if isinstance(q, dict) and _has_cjk(str(q.get("prompt") or "")):
            return True
    segments = payload.get("segments")
    if isinstance(segments, list):
        for seg in segments:
            if not isinstance(seg, dict):
                continue
            for key in ("title", "narration"):
                if _has_cjk(str(seg.get(key) or "")):
                    return True
            if _has_translation_prompt(seg):
                continue
            board = seg.get("board")
            if isinstance(board, list):
                for item in board:
                    if _has_cjk(str(item or "")):
                        return True
            q = seg.get("question")
            if isinstance(q, dict) and _has_cjk(str(q.get("prompt") or "")):
                return True
    return False


def _cache_material_id(material_id: str, explain_style: str) -> str:
    """Keep zh/en lesson caches distinct without a schema migration."""
    mid = (material_id or "today_basic").strip()[:100] or "today_basic"
    style = _normalize_explain_style(explain_style)
    suffix = "en" if style == "en_teacher" else "zh"
    out = f"{mid}__{suffix}"
    return out[:120]


def _today() -> str:
    return datetime.now(timezone.utc).astimezone().date().isoformat()


def parse_assign_date(raw: str | None) -> str:
    if not raw or not str(raw).strip():
        return _today()
    text = str(raw).strip()
    try:
        return date.fromisoformat(text).isoformat()
    except ValueError:
        return _today()


def _norm_words(words: list[str] | None, *, preserve_phrases: bool = False) -> list[str]:
    out: list[str] = []
    seen: set[str] = set()
    for item in words or []:
        raw = str(item or "").strip().lower()
        if preserve_phrases:
            w = " ".join(re.findall(r"[a-zA-Z]+(?:['-][a-zA-Z]+)*", raw))
        else:
            w = re.sub(r"[^a-zA-Z'-]+", "", raw)
        if len(w) < 2 or w in seen:
            continue
        seen.add(w)
        out.append(w)
        if len(out) >= 12:
            break
    return out


def adapt_scenes_to_dh_script(
    *,
    lesson_id: str,
    title: str,
    material_type: str,
    material_id: str,
    scene_list: list[dict[str, Any]],
    words: list[str],
    source: str = "deepseek",
    goal: str = "",
    explain_style: str = "zh_teacher",
) -> dict[str, Any]:
    """Map doc scene_list → existing DH segments (lecture→explain, spoken→shadow/quiz)."""
    style = _normalize_explain_style(explain_style)
    en = style == "en_teacher"
    scenes = [s for s in scene_list if isinstance(s, dict)]
    if not scenes:
        scenes = _fallback_scenes(
            material_type=material_type,
            material_id=material_id,
            words=words,
            explain_style=style,
        )
        source = "fallback"

    segments: list[dict[str, Any]] = []
    for i, raw in enumerate(scenes):
        stype = str(raw.get("type") or raw.get("kind") or "lecture").strip().lower()
        mic = str(raw.get("mic_state") or "").strip().lower()
        if mic not in {"on", "off"}:
            mic = (
                "on"
                if stype in {"quiz_spoken", "shadow", "quiz_express", "express", "free_speak"}
                else "off"
            )

        if stype in {"lecture", "explain", "summary"}:
            kind = "summary" if stype == "summary" else "explain"
            if mic == "on":
                kind = "shadow"
        elif stype in {"quiz_express", "express", "free_speak"}:
            kind = "express"
            mic = "on"
        elif stype in {"quiz_spoken", "shadow"}:
            kind = "shadow"
        elif stype in {"quiz_choice", "quiz", "quiz_translate", "translate"}:
            kind = "quiz"
        else:
            kind = "explain" if mic == "off" else "shadow"

        node_id = str(raw.get("id") or raw.get("node_id") or f"scene_{i + 1}").strip()
        node_id = re.sub(r"[^a-zA-Z0-9_\-]+", "_", node_id)[:80] or f"scene_{i + 1}"
        title_s = shorten_hook_title(
            str(raw.get("title") or ""),
            fallback=(f"Part {i + 1}" if en else f"环节 {i + 1}"),
        )
        narration = str(raw.get("narration") or raw.get("text") or "").strip()[:2000]
        demo_text = str(raw.get("demo_text") or raw.get("example") or "").strip()[:500]
        board_raw = raw.get("board")
        board: list[str] = []
        if isinstance(board_raw, list):
            board = [str(x).strip()[:120] for x in board_raw if str(x).strip()][:8]
        elif isinstance(board_raw, str) and board_raw.strip():
            board = [board_raw.strip()[:120]]

        audio_url = str(
            raw.get("audio_url") or raw.get("demo_audio_url") or ""
        ).strip()

        shadow_prompt = "Say this sentence" if en else "请跟读这句话"
        quiz_prompt = "Answer in English" if en else "用英语回答"
        open_prompt = "Your turn to speak" if en else "请开口练习"

        question = None
        q_raw = raw.get("question") if isinstance(raw.get("question"), dict) else {}
        choices_raw = raw.get("choices") if isinstance(raw.get("choices"), list) else None
        if choices_raw is None and isinstance(q_raw, dict):
            choices_raw = q_raw.get("choices") if isinstance(q_raw.get("choices"), list) else None
        choices: list[str] = []
        if isinstance(choices_raw, list):
            choices = [str(x).strip()[:120] for x in choices_raw if str(x).strip()][:6]
        correct_index = raw.get("correct_index")
        if correct_index is None and isinstance(q_raw, dict):
            correct_index = q_raw.get("correct_index")
        try:
            correct_i = int(correct_index) if correct_index is not None else None
        except (TypeError, ValueError):
            correct_i = None
        stype_l = stype
        if isinstance(q_raw, dict) and q_raw:
            reference = str(
                q_raw.get("reference") or demo_text or ""
            ).strip()[:500]
            prompt = str(q_raw.get("prompt") or "").strip()[:400]
            if not prompt and kind in {"shadow", "quiz"}:
                prompt = shadow_prompt if kind == "shadow" else quiz_prompt
            score_mode = str(q_raw.get("score_mode") or "").strip()
            quiz_type = str(q_raw.get("quiz_type") or "").strip()
            if not score_mode:
                if stype_l in {"quiz_choice"} or len(choices) >= 2:
                    score_mode = "choice"
                elif stype_l in {"quiz_translate", "translate"}:
                    score_mode = "translate"
                elif kind == "express" or stype_l in {"quiz_express", "express", "free_speak"}:
                    score_mode = "express"
                else:
                    score_mode = "pronunciation" if kind == "shadow" else "text"
            if not quiz_type:
                if score_mode == "choice":
                    quiz_type = "mcq"
                elif score_mode == "translate":
                    quiz_type = "translate"
            if reference or prompt or choices:
                question = {
                    "prompt": prompt or open_prompt,
                    "reference": reference or demo_text,
                    "score_mode": score_mode,
                    "pass_score": int(q_raw.get("pass_score") or (100 if score_mode == "choice" else (85 if score_mode == "translate" else 80))),
                    "quiz_type": quiz_type,
                }
                if choices:
                    question["choices"] = choices
                if correct_i is not None:
                    question["correct_index"] = correct_i
        elif kind == "express":
            express_prompt = (
                "Describe the photo in your own words (English + Chinese OK)"
                if en
                else "用自己的话描述眼前照片（英语为主，中文可夹）"
            )
            question = {
                "prompt": (
                    str(q_raw.get("prompt") or "").strip()[:400]
                    if isinstance(q_raw, dict)
                    else ""
                )
                or express_prompt,
                "reference": "",
                "score_mode": "express",
                "pass_score": 0,
                "quiz_type": "express",
            }
            if not board:
                board = (
                    ["Try English · Chinese OK if stuck", "I will rewrite it idiomatically"]
                    if en
                    else ["试试说英语 · 不会的用中文", "我会帮你改成地道表达"]
                )
            if not narration or len(narration) < 20:
                narration = (
                    "Look at the photo. Try English in your own words — awkward is fine. "
                    "Use Chinese for any part you do not know; I will rewrite it idiomatically."
                    if en
                    else (
                        "看着眼前这些东西，用自己的话跟我说一说。"
                        "可以试着说英语，说得不地道没关系，我会帮你改成地道说法；"
                        "不会的部分用中文代替也完全可以。"
                    )
                )
        elif kind in {"shadow", "quiz"} and (demo_text or narration or choices):
            score_mode = (
                "choice"
                if stype_l in {"quiz_choice"} or len(choices) >= 2
                else (
                    "translate"
                    if stype_l in {"quiz_translate", "translate"}
                    else ("pronunciation" if kind == "shadow" else "text")
                )
            )
            question = {
                "prompt": shadow_prompt if kind == "shadow" else quiz_prompt,
                "reference": demo_text or narration[:200],
                "score_mode": score_mode,
                "pass_score": 100 if score_mode == "choice" else 80,
                "quiz_type": "mcq" if score_mode == "choice" else ("translate" if score_mode == "translate" else ""),
            }
            if choices:
                question["choices"] = choices
            if correct_i is not None:
                question["correct_index"] = correct_i

        if not narration:
            narration = (
                title_s
                if kind == "explain"
                else (f"Please complete: {title_s}" if en else f"请完成：{title_s}")
            )

        seg: dict[str, Any] = {
            "node_id": node_id,
            "kind": kind,
            "title": title_s,
            "narration": narration,
            "board": board,
            "demo_text": demo_text,
            "demo_audio_url": audio_url,
            "video_url": str(raw.get("video_url") or "").strip(),
            "mic_state": mic,
        }
        if question:
            seg["question"] = question
        segments.append(seg)

    # Ensure last node is summary-ish when missing.
    kinds = {str(s.get("kind")) for s in segments}
    if "summary" not in kinds and len(segments) >= 3:
        label = title or ("Today's lesson" if en else "今日学习")
        if en:
            segments.append(
                {
                    "node_id": "outro",
                    "kind": "summary",
                    "title": "Wrap-up",
                    "narration": (
                        f"Great work on '{label}'. You can ask follow-up questions "
                        "anytime, or come back tomorrow for the next lesson."
                    ),
                    "board": (words[:4] if words else [label]),
                    "demo_text": "",
                    "demo_audio_url": "",
                    "video_url": "",
                    "mic_state": "off",
                    "next_action": {
                        "type": "open_tutor",
                        "label": "Ask more in chat",
                        "material_id": material_id,
                    },
                }
            )
        else:
            segments.append(
                {
                    "node_id": "outro",
                    "kind": "summary",
                    "title": "小结",
                    "narration": f"今天围绕「{label}」练完了讲解与开口。可以切到随时问伴学深挖，或明天继续每天一节课。",
                    "board": (words[:4] if words else [label]),
                    "demo_text": "",
                    "demo_audio_url": "",
                    "video_url": "",
                    "mic_state": "off",
                    "next_action": {
                        "type": "open_tutor",
                        "label": "继续文字答疑",
                        "material_id": material_id,
                    },
                }
            )

    return {
        "script_id": lesson_id,
        "lesson_id": lesson_id,
        "material_type": material_type or "chunk",
        "material_id": material_id or "today_basic",
        "title": shorten_hook_title(
            title or "",
            fallback=("Basic lesson" if en else "今日基础课"),
        ),
        "version": 1,
        "status": "published",
        "mode_default": "simplex",
        "duration_hint_sec": max(180, 45 * len(segments)),
        "source": source,
        "goal": goal,
        "target_words": words,
        "scene_list": scenes,
        "segments": segments,
        "explain_style": style,
    }


def to_papermorph_lesson(
    *,
    title: str,
    scene_list: list[dict[str, Any]] | None = None,
    script: dict[str, Any] | None = None,
    lesson_id: str = "",
) -> dict[str, Any]:
    """Project basic-lesson / DH script into Papermorph WebBook scenes."""
    scenes_out: list[dict[str, Any]] = []
    raw_scenes: list[dict[str, Any]] = []
    if isinstance(scene_list, list):
        raw_scenes = [s for s in scene_list if isinstance(s, dict)]
    if not raw_scenes and isinstance(script, dict):
        segs = script.get("segments") or script.get("scene_list") or []
        if isinstance(segs, list):
            raw_scenes = [s for s in segs if isinstance(s, dict)]

    for i, raw in enumerate(raw_scenes):
        stype = str(raw.get("type") or raw.get("kind") or "explain").strip().lower()
        if stype in {"lecture", "explain"}:
            kind = "explain"
        elif stype in {"quiz_spoken", "shadow"}:
            kind = "shadow"
        elif stype in {"quiz_choice", "quiz", "quiz_translate", "translate"}:
            kind = "quiz"
        elif stype == "summary":
            kind = "summary"
        else:
            kind = "explain"
        title_s = shorten_hook_title(
            str(raw.get("title") or ""),
            fallback=f"场景 {i + 1}",
        )
        narration = str(raw.get("narration") or raw.get("text") or "").strip()[:2000]
        demo = str(raw.get("demo_text") or raw.get("example") or "").strip()[:500]
        audio = str(
            raw.get("demo_audio_url") or raw.get("audio_url") or ""
        ).strip()
        if not narration:
            narration = title_s
        scene_row: dict[str, Any] = {
            "kind": kind,
            "title": title_s,
            "narration": narration,
            "demo_text": demo,
        }
        if audio:
            scene_row["demo_audio_url"] = audio
        scenes_out.append(scene_row)

    heading = shorten_hook_title(
        (title or "").strip() or str((script or {}).get("title") or ""),
        fallback="今日伴学课",
    )
    return {
        "lesson_id": (lesson_id or str((script or {}).get("lesson_id") or "")).strip(),
        "title": heading,
        "chapter": 1,
        "scenes": scenes_out,
        "player": "papermorph",
    }


def _fallback_scenes(
    *,
    material_type: str,
    material_id: str,
    words: list[str],
    explain_style: str = "zh_teacher",
) -> list[dict[str, Any]]:
    mid = (material_id or "today").strip() or "today"
    label = mid.replace("_", " ").replace("+", ", ")
    focus_words = words[:6] if words else [label.split(",")[0].strip() or "word"]
    focus = focus_words[0]
    joined = ", ".join(focus_words)
    example = (
        f"Remember the word '{focus}' and use it today."
        if material_type == "word"
        else (
            f"It turns out that {focus} matters."
            if "turn" in mid
            else f"I use '{focus}' in daily English."
        )
    )
    distractors = [w for w in ("later", "letter", "little", "light", "line", "life") if w != focus.lower()]
    while len(distractors) < 3:
        distractors.append(f"item{len(distractors)+1}")
    choices = [focus] + distractors[:3]
    style = _normalize_explain_style(explain_style)
    if style == "en_teacher":
        board = [f"{w}" for w in focus_words[:4]]
        return [
            {
                "id": "s1",
                "type": "lecture",
                "mic_state": "off",
                "title": f"Grammar: {focus}",
                "narration": (
                    f"Look at these words from your photo: {joined}. "
                    f"{focus} is a countable noun — use a/an with the singular."
                ),
                "board": board + [f"grammar: a/an + {focus}"],
                "demo_text": example,
            },
            {
                "id": "s2",
                "type": "quiz_express",
                "mic_state": "on",
                "title": "Say it your way",
                "narration": (
                    f"Look at {joined}. Tell me about it in your own words. "
                    "Try English first — awkward is fine. Use Chinese for gaps; "
                    "I will rewrite it into natural English."
                ),
                "board": ["Try English · Chinese OK if stuck", "I will rewrite it"],
                "demo_text": "",
                "question": {
                    "prompt": "Describe the photo in your own words",
                    "reference": "",
                    "score_mode": "express",
                    "pass_score": 0,
                    "quiz_type": "express",
                },
            },
            {
                "id": "s3",
                "type": "quiz_spoken",
                "mic_state": "on",
                "title": "Shadow the line",
                "narration": "Say this sentence after me.",
                "board": ["Shadow >= 80"],
                "demo_text": example,
                "question": {
                    "prompt": "Say this sentence",
                    "reference": example,
                    "score_mode": "pronunciation",
                    "pass_score": 80,
                },
            },
            {
                "id": "s4",
                "type": "quiz_choice",
                "mic_state": "off",
                "title": "Choose one",
                "narration": f"Which word matches today's focus?",
                "board": ["Multiple choice"],
                "demo_text": focus,
                "choices": choices,
                "correct_index": 0,
                "question": {
                    "prompt": f"Pick the correct word for today's focus",
                    "reference": focus,
                    "score_mode": "choice",
                    "pass_score": 100,
                    "choices": choices,
                    "correct_index": 0,
                    "quiz_type": "mcq",
                },
            },
            {
                "id": "s5",
                "type": "quiz_translate",
                "mic_state": "off",
                "title": "Translate",
                "narration": "Translate the Chinese on the board. No speaking needed.",
                "board": [f"今天我练习了{focus}", "CN -> EN"],
                "demo_text": example,
                "question": {
                    "prompt": f"把「今天我练习了{focus}」译成英文",
                    "reference": f"Today I practiced {focus}.",
                    "score_mode": "translate",
                    "pass_score": 85,
                    "quiz_type": "translate",
                },
            },
            {
                "id": "s6",
                "type": "lecture",
                "mic_state": "off",
                "title": "Wrap-up",
                "narration": f"Great work with {joined}. See you in the next lesson.",
                "board": board[:3],
                "demo_text": "",
            },
        ]

    board = [f"{focus} · 今日焦点", f"语法：a/an + 可数名词"] + [w for w in focus_words[1:4]]
    return [
        {
            "id": "s1",
            "type": "lecture",
            "mic_state": "off",
            "title": "语法点",
            "narration": (
                f"今天的基础课围绕「{joined}」。"
                f"{focus} 是可数名词，单数前常用 a/an。"
            ),
            "board": board,
            "demo_text": example,
        },
        {
            "id": "s2",
            "type": "quiz_express",
            "mic_state": "on",
            "title": "用自己的话说",
            "narration": (
                f"看着眼前这些东西（{joined}），用自己的话跟我说一说。"
                "可以试着说英语，说得不地道没关系，我会帮你改成地道说法；"
                "不会的部分用中文代替也完全可以。"
            ),
            "board": ["试试说英语 · 不会的用中文", "我会帮你改成地道表达"],
            "demo_text": "",
            "question": {
                "prompt": "用自己的话描述眼前照片（英语为主，中文可夹）",
                "reference": "",
                "score_mode": "express",
                "pass_score": 0,
                "quiz_type": "express",
            },
        },
        {
            "id": "s3",
            "type": "quiz_spoken",
            "mic_state": "on",
            "title": "跟读例句",
            "narration": "请跟我读这一句。",
            "board": ["跟读目标 ≥ 80 分"],
            "demo_text": example,
            "question": {
                "prompt": "请跟读这句话",
                "reference": example,
                "score_mode": "pronunciation",
                "pass_score": 80,
            },
        },
        {
            "id": "s4",
            "type": "quiz_choice",
            "mic_state": "off",
            "title": "四选一",
            "narration": "选出正确的英文单词。",
            "board": ["四选一"],
            "demo_text": focus,
            "choices": choices,
            "correct_index": 0,
            "question": {
                "prompt": f"「{focus}」对应哪个选项？",
                "reference": focus,
                "score_mode": "choice",
                "pass_score": 100,
                "choices": choices,
                "correct_index": 0,
                "quiz_type": "mcq",
            },
        },
        {
            "id": "s5",
            "type": "quiz_translate",
            "mic_state": "off",
            "title": "中译英",
            "narration": "请把板书上的中文译成英文，本关不用开口。",
            "board": [f"今天我练习了{focus}", "中译英"],
            "demo_text": f"Today I practiced {focus}.",
            "question": {
                "prompt": f"请把「今天我练习了{focus}」译成英文",
                "reference": f"Today I practiced {focus}.",
                "score_mode": "translate",
                "pass_score": 85,
                "quiz_type": "translate",
            },
        },
        {
            "id": "s6",
            "type": "lecture",
            "mic_state": "off",
            "title": "小结",
            "narration": f"今天围绕「{joined}」练完了自由表达、语法、跟读、四选一和中译英。",
            "board": [focus],
            "demo_text": "",
        },
    ]



def _normalize_vocab(raw: object, fallback_words: list[str] | None = None) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    seen: set[str] = set()
    rows: list[Any] = list(raw) if isinstance(raw, list) else []
    for item in rows:
        word = ""
        gloss = ""
        phonetic = ""
        if isinstance(item, dict):
            word = str(item.get("word") or item.get("lemma") or "").strip()
            gloss = str(item.get("gloss") or item.get("meaning") or item.get("cn") or "").strip()[:80]
            phonetic = str(item.get("phonetic") or item.get("ipa") or "").strip()[:60]
        else:
            word = str(item or "").strip()
        w = re.sub(r"[^a-zA-Z'-]+", "", word).lower()
        if len(w) < 2 or w in seen:
            continue
        seen.add(w)
        out.append({"word": w, "gloss": gloss, "phonetic": phonetic})
        if len(out) >= 12:
            break
    if not out:
        for w in _norm_words(fallback_words):
            if w in seen:
                continue
            seen.add(w)
            out.append({"word": w, "gloss": "", "phonetic": ""})
            if len(out) >= 8:
                break
    return out


def _normalize_notes(
    raw: object,
    *,
    scenes: list[dict[str, Any]] | None = None,
    duration_sec: int = 0,
) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    rows: list[Any] = list(raw) if isinstance(raw, list) else []
    for i, item in enumerate(rows[:8]):
        text = ""
        stamp = ""
        if isinstance(item, dict):
            text = str(item.get("text") or item.get("note") or item.get("content") or "").strip()
            stamp = str(item.get("timestamp") or item.get("time") or "").strip()
        else:
            text = str(item or "").strip()
        if not text:
            continue
        if not stamp and duration_sec > 0:
            # Spread notes across the lesson timeline for replay UI.
            t = int((i + 1) * max(60, duration_sec) / (len(rows) + 1))
            stamp = f"{t // 60:02d}:{t % 60:02d}"
        out.append({"timestamp": stamp[:12], "text": text[:200]})
    if out:
        return out
    for i, scene in enumerate((scenes or [])[:6]):
        if not isinstance(scene, dict):
            continue
        title = str(scene.get("title") or "").strip()
        narration = str(scene.get("narration") or "").strip()
        demo = str(scene.get("demo_text") or "").strip()
        kind = str(scene.get("type") or scene.get("kind") or "").strip().lower()
        prefix = {
            "quiz_spoken": "跟读",
            "shadow": "跟读",
            "quiz_choice": "练习",
            "quiz": "练习",
            "summary": "小结",
        }.get(kind, "讲解")
        body = title or (narration[:60] if narration else "") or demo
        if not body:
            continue
        t = 90 + i * 150
        out.append(
            {
                "timestamp": f"{t // 60:02d}:{t % 60:02d}",
                "text": f"{prefix}：{body}"[:200],
            }
        )
    return out


def build_replay_pack(
    *,
    title: str,
    goal: str,
    words: list[str],
    scene_list: list[dict[str, Any]],
    llm_payload: dict[str, Any] | None = None,
    duration_sec: int = 0,
) -> dict[str, Any]:
    """K12 replay tabs: courseware focus + vocab cards + classroom notes.

    DeepTutor / DeepSeek / local generators may omit vocab/notes; we always
    derive a usable pack from scenes + target words so the App tabs are not empty.
    """
    payload = llm_payload if isinstance(llm_payload, dict) else {}
    vocab = _normalize_vocab(payload.get("vocab"), words)
    notes = _normalize_notes(
        payload.get("notes"),
        scenes=scene_list,
        duration_sec=duration_sec or max(180, 45 * max(1, len(scene_list))),
    )
    # Courseware focus sentence: first non-empty demo_text.
    focus_en = ""
    focus_board: list[str] = []
    for scene in scene_list:
        if not isinstance(scene, dict):
            continue
        demo = str(scene.get("demo_text") or "").strip()
        if demo and not focus_en:
            focus_en = demo[:200]
        board = scene.get("board")
        if isinstance(board, list) and not focus_board:
            focus_board = [str(x).strip()[:40] for x in board if str(x).strip()][:4]
        if focus_en and focus_board:
            break
    if not focus_board:
        focus_board = [v["word"] for v in vocab[:3]]
    return {
        "unit_label": shorten_hook_title(title or "", fallback="互动课件"),
        "goal": (goal or "")[:160],
        "focus_sentence_en": focus_en,
        "focus_board": focus_board,
        "vocab": vocab,
        "notes": notes,
        "duration_hint_sec": int(duration_sec or max(180, 45 * max(1, len(scene_list)))),
        # DeepTutor provides lesson plan / dialogue JSON; slides images, DH
        # avatar stream, and lexicon IPA remain other ECS services.
        "providers": {
            "lesson_plan": "deeptutor_or_deepseek_or_local",
            "tts": "dashscope_cosyvoice",
            "lexicon": "acquire_english_word_bank",
            "avatar": "digital_human_optional",
        },
    }


def _normalize_llm_payload(
    payload: object,
    *,
    explain_style: str = "zh_teacher",
) -> dict[str, Any] | None:
    if not isinstance(payload, dict):
        return None
    style = _normalize_explain_style(explain_style)
    en = style == "en_teacher"
    title = shorten_hook_title(
        str(payload.get("title") or ""),
        fallback="Today's lesson" if en else "今日基础课",
    )
    goal = str(payload.get("goal") or "").strip()[:200]
    scenes = payload.get("scene_list") or payload.get("scenes") or []
    if not isinstance(scenes, list) or len(scenes) < 3:
        return None
    cleaned: list[dict[str, Any]] = []
    for i, row in enumerate(scenes[:8]):
        if not isinstance(row, dict):
            continue
        stype = str(row.get("type") or "lecture").strip().lower()
        if stype not in {"lecture", "quiz_spoken", "quiz_choice", "quiz_translate", "explain", "shadow", "quiz", "summary", "translate"}:
            stype = "lecture"
        cleaned_row = {
                "id": str(row.get("id") or f"s{i + 1}")[:40],
                "type": stype,
                "mic_state": str(
                    row.get("mic_state")
                    or ("on" if stype in {"quiz_spoken", "shadow"} else "off")
                ),
                "title": shorten_hook_title(
                    str(row.get("title") or ""),
                    fallback=(f"Part {i + 1}" if en else f"环节 {i + 1}"),
                ),
                "narration": str(row.get("narration") or "")[:2000],
                "board": row.get("board") if isinstance(row.get("board"), list) else [],
                "demo_text": str(row.get("demo_text") or "")[:500],
                "question": row.get("question") if isinstance(row.get("question"), dict) else None,
                "audio_url": str(row.get("audio_url") or "").strip(),
            }
        if isinstance(row.get("choices"), list):
            cleaned_row["choices"] = [
                str(x).strip()[:120] for x in row.get("choices") if str(x).strip()
            ][:6]
        if row.get("correct_index") is not None:
            try:
                cleaned_row["correct_index"] = int(row.get("correct_index"))
            except (TypeError, ValueError):
                pass
        cleaned.append(cleaned_row)
    if len(cleaned) < 3:
        return None
    out: dict[str, Any] = {
        "title": title,
        "goal": goal,
        "scene_list": cleaned,
        "vocab": payload.get("vocab") if isinstance(payload.get("vocab"), list) else [],
        "notes": payload.get("notes") if isinstance(payload.get("notes"), list) else [],
    }
    if en:
        out = _scrub_en_teacher_payload(out) or out
    return out


async def _generate_via_deeptutor(
    user_msg: str,
    *,
    explain_style: str = "zh_teacher",
) -> dict[str, Any] | None:
    """Prefer DeepTutor sidecar when DEEPTUTOR_WS_URL is configured."""
    from app.services import deeptutor

    url = deeptutor.endpoint()
    if not url:
        return None
    style = _normalize_explain_style(explain_style)
    system_prompt = _prompt_for_style(style)
    try:
        turn = await deeptutor.ask(
            url,
            messages=[
                {
                    "role": "system",
                    "content": (
                        system_prompt
                        + "\nOutput ONE JSON object only "
                        "(title, goal, vocab, notes, scene_list). "
                        "No markdown fences unless necessary."
                    ),
                },
                {"role": "user", "content": user_msg},
            ],
            capability="chat",
        )
        raw = (turn.text or "").strip()
        payload: Any = None
        fence = re.search(r"```(?:json)?\s*([\s\S]*?)```", raw, re.IGNORECASE)
        if fence:
            raw = fence.group(1).strip()
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            start = raw.find("{")
            end = raw.rfind("}")
            if start >= 0 and end > start:
                try:
                    payload = json.loads(raw[start : end + 1])
                except json.JSONDecodeError:
                    payload = None
        return _normalize_llm_payload(payload, explain_style=style)
    except Exception as exc:  # noqa: BLE001
        log.info("basic_lesson DeepTutor skipped: %s", exc)
        return None


def _accept_en_teacher_lesson(
    lesson: dict[str, Any] | None,
    *,
    source: str,
) -> dict[str, Any] | None:
    """Scrub residual CN from EN lessons; drop if speech fields stay Chinese."""
    if lesson is None:
        return None
    scrubbed = _scrub_en_teacher_payload(lesson) or lesson
    if _payload_has_cjk_speech(scrubbed):
        log.info(
            "basic_lesson %s still has CJK speech for en_teacher after scrub; discarding",
            source,
        )
        return None
    return scrubbed


async def _generate_content(
    *,
    material_type: str,
    material_id: str,
    words: list[str],
    level: str,
    extra_context: str,
    explain_style: str = "zh_teacher",
) -> tuple[dict[str, Any] | None, str]:
    style = _normalize_explain_style(explain_style)
    system_prompt = _prompt_for_style(style)
    cover = (
        "Cover EVERY item in target_words across the lesson; do not teach only the first word. "
        if style == "en_teacher"
        else "必须覆盖 target_words 中的每一个词，禁止只围着第一个词讲。"
    )
    user_msg = (
        f"material_type={material_type}\n"
        f"material_id={material_id}\n"
        f"level={level or 'zhongkao'}\n"
        f"explain_style={style}\n"
        f"target_words={json.dumps(words, ensure_ascii=False)}\n"
        f"extra={extra_context[:1600]}\n"
        + (
            "Generate today's basic-lesson scene_list. "
            "Stay grounded in extra / target_words; no generic filler. "
            if style == "en_teacher"
            else "请生成今日基础课 scene_list。"
            "内容必须紧扣 extra / target_words，禁止输出与素材无关的通用套话。"
        )
        + cover
    )
    deeptutor_lesson = await _generate_via_deeptutor(
        user_msg, explain_style=style
    )
    if deeptutor_lesson is not None:
        if style == "en_teacher":
            accepted = _accept_en_teacher_lesson(
                deeptutor_lesson, source="deeptutor"
            )
            if accepted is not None:
                return accepted, "deeptutor"
        else:
            return deeptutor_lesson, "deeptutor"

    if settings.tutor_ollama_base_url:
        local_prompt = (
            system_prompt
            + "\nOutput JSON Schema compliant scenes. quiz_spoken demo_text must be English for shadowing."
            + " Use summary as the last scene."
        )
        content = await tutor_local_model.generate_json(local_prompt, user_msg, schema=_SCENE_SCHEMA)
        try:
            lesson = (
                _normalize_llm_payload(json.loads(content), explain_style=style)
                if content
                else None
            )
            if lesson is not None:
                scenes = lesson["scene_list"]
                if len(scenes) < 5 or not any(
                    scene["type"] == "quiz_spoken" and scene["demo_text"].strip()
                    for scene in scenes
                ):
                    lesson = None
                elif style == "en_teacher":
                    lesson = _accept_en_teacher_lesson(lesson, source="qwen_local")
            # Fall through to DeepSeek when local produced nothing usable.
            if lesson is not None:
                return lesson, "qwen_local"
        except (ValueError, TypeError):
            log.warning("Local tutor returned invalid JSON")

    llm = resolve_deepseek()
    if not llm.get("key"):
        return None, "deepseek"
    try:
        async with httpx.AsyncClient(timeout=50.0) as client:
            response = await client.post(
                f"{llm['base']}/chat/completions",
                headers={"Authorization": f"Bearer {llm['key']}"},
                json={
                    "model": llm["model"],
                    "temperature": 0.45,
                    "max_tokens": 1800,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {"role": "system", "content": system_prompt},
                        {"role": "user", "content": user_msg},
                    ],
                },
            )
            response.raise_for_status()
            content = response.json()["choices"][0]["message"]["content"]
        lesson = _normalize_llm_payload(json.loads(content), explain_style=style)
        if style == "en_teacher":
            lesson = _accept_en_teacher_lesson(lesson, source="deepseek")
        return lesson, "deepseek"
    except Exception as exc:  # noqa: BLE001
        log.warning("basic_lesson DeepSeek failed: %s", exc)
        return None, "deepseek"


async def _maybe_attach_tts(
    script: dict[str, Any],
    lesson_id: str,
    *,
    explain_style: str = "zh_teacher",
) -> dict[str, Any]:
    """Best-effort lecture TTS → OSS course/lessons/...; never fails the lesson."""
    from app.config import settings
    from app.services import tutor_persona

    if not (settings.dashscope_api_key or "").strip():
        return script
    try:
        from app.services.oss_storage import oss_configured, put_file, public_url_for_relative
        from app.services.reading_aliyun import QwenAudioTts
    except Exception:  # noqa: BLE001
        return script

    segments = script.get("segments")
    if not isinstance(segments, list):
        return script

    style = _normalize_explain_style(explain_style)
    voice_style = "native_teacher" if style == "en_teacher" else "cn_teacher"
    speaker = tutor_persona.tts_voice_for_style(voice_style, settings=settings)

    tts = QwenAudioTts(settings.dashscope_api_key)
    use_oss = oss_configured()
    cache_root = Path(settings.media_cache_dir).expanduser() / "course" / "lessons" / lesson_id
    cache_root.mkdir(parents=True, exist_ok=True)

    for i, seg in enumerate(segments):
        if not isinstance(seg, dict):
            continue
        if str(seg.get("demo_audio_url") or "").strip():
            continue
        kind = str(seg.get("kind") or "")
        # Prefer pregen for lecture narrations; shadow demo optional.
        text = ""
        if kind in {"explain", "summary"}:
            text = str(seg.get("narration") or "").strip()
        elif kind in {"shadow", "quiz"}:
            text = str(seg.get("demo_text") or "").strip()
        if len(text) < 4:
            continue
        # Cap length for latency.
        text = text[:280]
        rel = f"course/lessons/{lesson_id}/scene_{i + 1}.mp3"
        local = cache_root / f"scene_{i + 1}.mp3"
        try:
            await tts.synthesize(text, str(local), voice=speaker)
            if not local.is_file() or local.stat().st_size < 64:
                continue
            url = ""
            if use_oss:
                put_file(rel, local, content_type="audio/mpeg")
                url = public_url_for_relative(rel) or ""
            if not url:
                # Local media serve fallback.
                base = (settings.media_public_base or "").rstrip("/")
                url = f"{base}/media/{rel}" if base else ""
            if url:
                seg["demo_audio_url"] = url
        except Exception as exc:  # noqa: BLE001
            log.info("basic_lesson TTS skip scene %s: %s", i + 1, exc)
            continue
    return script


class InvalidPhotoLessonParts(ValueError):
    pass


def compose_photo_lesson(
    *, user_id: int, material_type: str, material_id: str,
    words: list[str], part_ids: list[str], explain_style: str,
) -> dict[str, Any]:
    focus = _norm_words(words, preserve_phrases=True)
    style = _normalize_explain_style(explain_style)
    if material_type != "word" or len(focus) != len(part_ids) or not focus:
        raise InvalidPhotoLessonParts
    segments = []
    for index, (word, part_id) in enumerate(zip(focus, part_ids, strict=True)):
        part = store.get_lesson(part_id)
        if (
            not part
            or part["user_id"] != user_id
            or part["material_type"] != "photo_part"
            or part["words"] != [word]
            or part["source"] == "fallback"
            or part["script"].get("explain_style") != style
        ):
            raise InvalidPhotoLessonParts
        for step, segment in enumerate(part["script"].get("segments", [])):
            segments.append({**segment, "node_id": f"word_{index}_{step}"})
    if not segments:
        raise InvalidPhotoLessonParts
    day = parse_assign_date(None)
    lesson_id = f"basic_{uuid.uuid4().hex[:16]}"
    title = "Photo vocabulary" if style == "en_teacher" else "拍照识词课"
    script = {
        "lesson_id": lesson_id, "script_id": lesson_id, "title": title,
        "material_id": material_id, "material_type": material_type,
        "segments": segments, "explain_style": style, "target_words": focus,
        "status": "published", "mode_default": "simplex", "version": 1,
    }
    store.save_lesson(
        lesson_id=lesson_id, user_id=user_id, assign_date=day,
        material_type=material_type, material_id=lesson_id, title=title,
        script=script, scene_list=[], words=focus, source="photo_parts",
    )
    return {
        **script, "script": script, "assign_date": day, "scene_list": [],
        "words": focus, "source": "photo_parts", "cached": False,
    }


async def generate_basic_lesson(
    *,
    user_id: int,
    material_type: str = "chunk",
    material_id: str = "",
    words: list[str] | None = None,
    level: str = "",
    extra_context: str = "",
    assign_date: str | None = None,
    force_regenerate: bool = False,
    with_tts: bool = True,
    explain_style: str = "zh_teacher",
) -> dict[str, Any]:
    day = parse_assign_date(assign_date)
    mtype = (material_type or "chunk").strip()[:40] or "chunk"
    mid = (material_id or "today_basic").strip()[:120] or "today_basic"
    style = _normalize_explain_style(explain_style)
    cache_mid = _cache_material_id(mid, style)
    word_list = _norm_words(words, preserve_phrases=mtype == "photo_part")
    if mtype != "photo_part" and mid and mid not in word_list and re.search(r"[a-zA-Z]", mid):
        # Use material id tokens as soft focus when client sent no words.
        token = re.sub(r"[^a-zA-Z'+-]+", " ", mid).strip().lower()
        for part in token.replace("+", " ").replace("__", " ").split():
            if part in {"en", "zh"}:
                continue
            if part not in word_list and len(part) >= 2:
                word_list.append(part)
            if len(word_list) >= 8:
                break

    # Strict types must never silently serve LLM-fallback templates or cache them.
    strict_generation = mtype in {"today_journey", "private_tutor", "photo_part"}

    if not force_regenerate:
        cached = store.get_today_lesson(
            user_id=user_id,
            assign_date=day,
            material_type=mtype,
            material_id=cache_mid,
        )
        if cached and cached.get("script") and (
            not strict_generation or cached.get("source") != "fallback"
        ):
            script = cached["script"]
            # Bust polluted __en cache that still has Chinese teacher speech
            # (from before DeepTutor used the EN system prompt). Light gloss
            # pollution is scrubbed in-place; hard CN narration forces regen.
            if style == "en_teacher" and isinstance(script, dict):
                script = _scrub_en_teacher_payload(script) or script
            stale_en_cjk = style == "en_teacher" and (
                _payload_has_cjk_speech(script if isinstance(script, dict) else None)
                or _payload_has_cjk_speech(
                    _scrub_en_teacher_payload(
                        {
                            "title": cached.get("title"),
                            "scene_list": cached.get("scene_list") or [],
                        }
                    )
                )
            )
            if not stale_en_cjk:
                default_cached_title = (
                    "Today's lesson" if style == "en_teacher" else "今日基础课"
                )
                scenes = list(
                    cached.get("scene_list") or script.get("scene_list") or []
                )
                if style == "en_teacher":
                    scrubbed_scenes = _scrub_en_teacher_payload(
                        {"scene_list": scenes}
                    )
                    if isinstance(scrubbed_scenes, dict):
                        scenes = list(scrubbed_scenes.get("scene_list") or scenes)
                words_cached = list(cached.get("words") or word_list)
                replay = build_replay_pack(
                    title=str(
                        cached.get("title") or script.get("title") or default_cached_title
                    ),
                    goal=str(script.get("goal") or ""),
                    words=words_cached,
                    scene_list=scenes,
                    llm_payload=script if isinstance(script, dict) else None,
                    duration_sec=int(script.get("duration_hint_sec") or 0)
                    if isinstance(script, dict)
                    else 0,
                )
                return {
                    "lesson_id": cached["lesson_id"],
                    "script_id": cached["lesson_id"],
                    "title": cached.get("title")
                    or script.get("title")
                    or default_cached_title,
                    "assign_date": day,
                    "material_type": mtype,
                    "material_id": mid,
                    "explain_style": style,
                    "script": script,
                    "scene_list": scenes,
                    "words": words_cached,
                    "source": cached.get("source") or "cache",
                    "cached": True,
                    "replay": replay,
                    "vocab": replay["vocab"],
                    "notes": replay["notes"],
                }
            log.info(
                "basic_lesson busting stale en cache with CJK speech mid=%s",
                cache_mid,
            )

    llm_payload, source = await _generate_content(
        material_type=mtype,
        material_id=mid,
        words=word_list,
        level=level,
        extra_context=extra_context,
        explain_style=style,
    )
    if llm_payload is None:
        if strict_generation:
            raise TodayLessonUnavailable
        source = "fallback"
        if style == "en_teacher":
            llm_payload = {
                "title": f"Photo words · {mid}",
                "goal": f"Understand and shadow lines with {', '.join(word_list) or mid}",
                "scene_list": _fallback_scenes(
                    material_type=mtype,
                    material_id=mid,
                    words=word_list,
                    explain_style=style,
                ),
            }
        else:
            llm_payload = {
                "title": f"今日基础课 · {mid}",
                "goal": f"能听懂并跟读「{mid}」相关例句",
                "scene_list": _fallback_scenes(
                    material_type=mtype,
                    material_id=mid,
                    words=word_list,
                    explain_style=style,
                ),
            }

    lesson_id = f"basic_{uuid.uuid4().hex[:16]}"
    default_title = (
        f"Photo words · {mid}" if style == "en_teacher" else f"今日基础课 · {mid}"
    )
    script = adapt_scenes_to_dh_script(
        lesson_id=lesson_id,
        title=str(llm_payload.get("title") or default_title),
        material_type=mtype,
        material_id=mid,
        scene_list=list(llm_payload.get("scene_list") or []),
        words=word_list,
        source=source,
        goal=str(llm_payload.get("goal") or ""),
        explain_style=style,
    )
    script["explain_style"] = style
    if style == "en_teacher":
        script = _scrub_en_teacher_payload(script) or script
        script["explain_style"] = style

    if with_tts:
        # The player can synthesize missing audio per scene. Don't hold the
        # whole lesson request open for a stalled pre-generation provider.
        try:
            async with asyncio.timeout(20):
                await _maybe_attach_tts(script, lesson_id, explain_style=style)
        except TimeoutError:
            log.info("basic_lesson narration pre-generation timed out")

    scenes_saved = list(
        script.get("scene_list") or llm_payload.get("scene_list") or []
    )
    replay = build_replay_pack(
        title=str(script.get("title") or f"今日基础课 · {mid}"),
        goal=str(llm_payload.get("goal") or script.get("goal") or ""),
        words=word_list,
        scene_list=scenes_saved,
        llm_payload=llm_payload,
        duration_sec=int(script.get("duration_hint_sec") or 0),
    )
    # Persist replay pack on script for cache hits / papermorph clients.
    script["replay"] = replay
    script["vocab"] = replay["vocab"]
    script["notes"] = replay["notes"]

    saved = store.save_lesson(
        lesson_id=lesson_id,
        user_id=user_id,
        assign_date=day,
        material_type=mtype,
        material_id=cache_mid,
        title=str(script.get("title") or "今日基础课"),
        script=script,
        scene_list=scenes_saved,
        words=word_list,
        source=source,
    )
    return {
        "lesson_id": lesson_id,
        "script_id": lesson_id,
        "title": saved.get("title") or script.get("title"),
        "assign_date": day,
        "material_type": mtype,
        "material_id": mid,
        "explain_style": style,
        "script": script,
        "scene_list": saved.get("scene_list") or [],
        "words": word_list,
        "source": source,
        "cached": False,
        "goal": script.get("goal") or "",
        "replay": replay,
        "vocab": replay["vocab"],
        "notes": replay["notes"],
    }

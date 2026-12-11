"""Boss 中译英判题：语义 + 形式两维，说中文单独标记。

自带三级兜底（DeepTutor / 本地模型 / DeepSeek），不依赖阅读伴读模块，
可以单独部署到只跑基础服务的老环境。
"""

from __future__ import annotations

import json
import logging
import os
import re
from typing import Any

import httpx

from app.services import deeptutor, tutor_local_model

log = logging.getLogger(__name__)

BOSS_JUDGE_SYSTEM = (
    "你是爱快英语的口语判题助手。孩子看到一句中文，要用英文说出来（塔防 Boss 战）。\n"
    "只判两件事：\n"
    "1. meaning_status：语义要点是否说到，取值 correct / partial / wrong；\n"
    "2. form_status：英文表达是否地道，取值 ok / minor_error / heavy_error。\n"
    "原则：语义优先于形式。语义对、语法小错（时态、冠词、介词、单复数、词序）记为 minor_error，"
    "不苛责；语义对但明显不是英文句式记 heavy_error；语义错记 wrong。\n"
    "不引入超纲词，不改写孩子原意，只在 model_sentence 给出最自然的一句英文。\n"
    "只输出 JSON，字段：meaning_status, form_status, error_tags（数组，取值 "
    "tense/article/preposition/word_order/chunk/grammar/other），"
    "model_sentence（地道英文句），praise（一句简短中文或英文鼓励）。"
)

_CHINESE = re.compile(r"[\u4e00-\u9fff]")
_MEANING = {"correct", "partial", "wrong"}
_FORM = {"ok", "minor_error", "minor", "heavy_error", "heavy", "wrong"}


def has_chinese(text: str) -> bool:
    return bool(_CHINESE.search(text or ""))


def _parse_json_object(text: str | None) -> dict[str, Any] | None:
    if not text:
        return None
    cleaned = re.sub(r"^```(?:json)?\s*", "", text.strip())
    cleaned = re.sub(r"\s*```$", "", cleaned)
    try:
        parsed = json.loads(cleaned)
        return parsed if isinstance(parsed, dict) else None
    except (ValueError, TypeError):
        pass
    start = cleaned.find("{")
    end = cleaned.rfind("}")
    if start >= 0 and end > start:
        try:
            parsed = json.loads(cleaned[start : end + 1])
            return parsed if isinstance(parsed, dict) else None
        except (ValueError, TypeError):
            return None
    return None


def build_user_prompt(
    *,
    prompt_zh: str,
    model_sentence: str,
    target_word: str,
    spoken_text: str,
    attempt: int = 1,
) -> str:
    return (
        f"中文题面：{prompt_zh}\n"
        f"参考地道表达：{model_sentence}\n"
        f"本轮目标词/语块：{target_word or '（未限定）'}\n"
        f"第 {attempt} 遍作答：{spoken_text}\n\n"
        "请按系统要求输出判定 JSON。"
    )


async def _via_deeptutor(
    system_prompt: str, user_prompt: str
) -> dict[str, Any] | None:
    if not deeptutor.is_configured():
        return None
    try:
        result = await deeptutor.ask(
            deeptutor.endpoint(),
            [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ],
            capability="chat",
        )
        return _parse_json_object(result.text)
    except Exception as exc:  # noqa: BLE001
        log.warning("boss judge deeptutor unavailable: %s", type(exc).__name__)
        return None


async def _via_local(system_prompt: str, user_prompt: str) -> dict[str, Any] | None:
    if not os.environ.get("TUTOR_OLLAMA_BASE_URL"):
        return None
    schema = {
        "type": "object",
        "properties": {
            "meaning_status": {"type": "string"},
            "form_status": {"type": "string"},
            "error_tags": {"type": "array", "items": {"type": "string"}},
            "model_sentence": {"type": "string"},
            "praise": {"type": "string"},
        },
        "required": ["meaning_status", "form_status"],
    }
    try:
        content = await tutor_local_model.generate_json(
            system_prompt, user_prompt, schema=schema
        )
        return _parse_json_object(content)
    except Exception as exc:  # noqa: BLE001
        log.warning("boss judge local model failed: %s", type(exc).__name__)
        return None


async def _via_deepseek(system_prompt: str, user_prompt: str) -> dict[str, Any] | None:
    from app.services.llm_env import resolve_deepseek

    llm = resolve_deepseek()
    if not llm.get("key"):
        return None
    try:
        async with httpx.AsyncClient(timeout=40.0, trust_env=False) as client:
            resp = await client.post(
                f"{llm['base']}/chat/completions",
                headers={"Authorization": f"Bearer {llm['key']}"},
                json={
                    "model": llm["model"],
                    "temperature": 0.3,
                    "max_tokens": 600,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {"role": "system", "content": system_prompt},
                        {"role": "user", "content": user_prompt},
                    ],
                },
            )
            resp.raise_for_status()
            content = resp.json()["choices"][0]["message"]["content"]
        return _parse_json_object(content)
    except Exception as exc:  # noqa: BLE001
        log.warning("boss judge deepseek failed: %s", type(exc).__name__)
        return None


async def judge_payload(system_prompt: str, user_prompt: str) -> dict[str, Any] | None:
    """三级兜底；抽成独立函数便于测试替换。"""
    for channel in (_via_deeptutor, _via_local, _via_deepseek):
        payload = await channel(system_prompt, user_prompt)
        if payload and payload.get("meaning_status"):
            return payload
    return None


def normalize_grade(
    payload: dict[str, Any] | None,
    *,
    model_sentence: str,
    spoken_text: str,
) -> dict[str, Any]:
    """把模型输出归一成客户端可直接消费的字段；缺字段时保守降级。"""
    chinese = has_chinese(spoken_text)
    meaning = str((payload or {}).get("meaning_status") or "").strip().lower()
    form = str((payload or {}).get("form_status") or "").strip().lower()

    if meaning not in _MEANING:
        meaning = "partial" if spoken_text.strip() else "wrong"
    if form not in _FORM:
        form = "heavy_error"
    if form in {"minor", "minor_error"}:
        form = "minor_error"
    elif form in {"heavy", "heavy_error", "wrong"}:
        form = "heavy_error"

    tags = [
        str(t).strip()
        for t in ((payload or {}).get("error_tags") or [])
        if str(t).strip()
    ][:6]
    if chinese:
        # 说中文：语义按模型判（说到要点也算懂），形式一律算重错。
        form = "heavy_error"
        if "spoke_chinese" not in tags:
            tags.append("spoke_chinese")
    corrected = str((payload or {}).get("model_sentence") or "").strip()
    if not corrected or len(corrected) > 300:
        corrected = model_sentence

    return {
        "meaning": meaning,
        "form": form,
        "error_tags": tags,
        "corrected": corrected,
        "praise": str((payload or {}).get("praise") or "").strip()[:200],
        "is_chinese": chinese,
        "source": "llm" if payload else "fallback",
    }


def fallback_grade(*, model_sentence: str, spoken_text: str) -> dict[str, Any]:
    """所有通道不可用时的本地兜底：只做中文检测与词面重合度。"""
    text = (spoken_text or "").strip()
    if not text:
        return {
            "meaning": "wrong",
            "form": "heavy_error",
            "error_tags": [],
            "corrected": model_sentence,
            "praise": "",
            "is_chinese": False,
            "source": "local",
        }
    if has_chinese(text):
        return {
            "meaning": "partial",
            "form": "heavy_error",
            "error_tags": ["spoke_chinese"],
            "corrected": model_sentence,
            "praise": "",
            "is_chinese": True,
            "source": "local",
        }
    tokens = [t for t in re.split(r"[^a-z0-9']+", text.lower()) if t]
    ref = {t for t in re.split(r"[^a-z0-9']+", (model_sentence or "").lower()) if t}
    overlap = len([t for t in tokens if t in ref]) / max(1, len(tokens))
    if overlap >= 0.8:
        return {
            "meaning": "correct",
            "form": "ok",
            "error_tags": [],
            "corrected": model_sentence,
            "praise": "",
            "is_chinese": False,
            "source": "local",
        }
    if overlap >= 0.45:
        return {
            "meaning": "correct",
            "form": "minor_error",
            "error_tags": ["form_off"],
            "corrected": model_sentence,
            "praise": "",
            "is_chinese": False,
            "source": "local",
        }
    return {
        "meaning": "partial" if overlap > 0 else "wrong",
        "form": "heavy_error",
        "error_tags": ["structure_wrong"] if overlap > 0 else [],
        "corrected": model_sentence,
        "praise": "",
        "is_chinese": False,
        "source": "local",
    }


async def grade_answer(
    *,
    prompt_zh: str,
    model_sentence: str,
    target_word: str,
    spoken_text: str,
    attempt: int = 1,
) -> dict[str, Any]:
    payload: dict[str, Any] | None = None
    try:
        payload = await judge_payload(
            BOSS_JUDGE_SYSTEM,
            build_user_prompt(
                prompt_zh=prompt_zh,
                model_sentence=model_sentence,
                target_word=target_word,
                spoken_text=spoken_text,
                attempt=attempt,
            ),
        )
    except Exception:  # noqa: BLE001 — 判题链路异常一律降级，不阻塞战斗
        payload = None
    if not payload:
        return fallback_grade(
            model_sentence=model_sentence, spoken_text=spoken_text
        )
    return normalize_grade(
        payload, model_sentence=model_sentence, spoken_text=spoken_text
    )

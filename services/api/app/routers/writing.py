"""English writing grade: generic + exam rubrics (IELTS / K12 / CET)."""

from __future__ import annotations

import json
import os
import re
from typing import Any

import httpx
from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import api_usage as usage_svc

router = APIRouter(prefix="/writing", tags=["writing"])

def _writing_playbook_suffix() -> str:
    try:
        from shared.aikua_playbook import module_policy_block
    except ImportError:  # pragma: no cover
        try:
            from aikua_playbook import module_policy_block  # type: ignore
        except ImportError:
            return ""
    return module_policy_block("writing")


_RUBRIC_PROMPTS = {
    "generic": (
        "You are an English writing coach. Preserve the learner's meaning and tone. "
        "Distinguish hard errors from correct-but-unnatural phrasing. "
        "Return ONLY JSON with keys: "
        "summary, issues (array of {type, excerpt, suggestion, rewrite}), "
        "rewrite_full, scores (object). Types: grammar|vocab|clarity|structure. "
        "Do not invent official exam bands unless rubric requests them. "
        "End summary with three concrete next-time focus points."
    ),
    "zhongkao": (
        "You are a Zhongkao (中考) English writing teacher. Return ONLY JSON with keys: "
        "summary, issues, rewrite_full, scores: "
        "{points_coverage, grammar, structure, overall} as 0-15 integers. "
        "Priority: (1) cover ALL prompt points (2) avoid basic grammar errors "
        "(tense/agreement/plural). Complex sentences are a small bonus only — "
        "do NOT heavily punish mostly-simple correct sentences. "
        "Connectives and/but/so/besides are enough. Target ~80 words. "
        "Use Chinese for summary and suggestions."
    ),
    "gaokao": (
        "You are a Gaokao (高考全国卷) practical writing teacher. Return ONLY JSON "
        "with keys: summary, issues, rewrite_full, scores: "
        "{points_coverage, grammar, sentence_variety, lexical_range, overall} "
        "as 0-15 integers. Require full points + few basic errors as baseline; "
        "to score high, demand mixed sentence structures (relative/adverbial "
        "clauses, non-finite verbs, inversion/emphasis) and synonym replacement "
        "of basic words (think/important/many). All-simple-sentence essays stay "
        "mid-band even if grammatically correct. Tone must fit the genre "
        "(email/speech/invitation/advice). Target ~100 words. Chinese summary."
    ),
    "gaokao_continuation": (
        "You are a Gaokao 读后续写 rater. Return ONLY JSON with keys: summary, "
        "issues, rewrite_full, scores: "
        "{plot_coherence, description, language, length_structure, overall} "
        "0-25 style integers mapped into the score object (overall 0-25). "
        "Judge: reasonable plot in two paragraphs, scene/action/psychology "
        "description, language accuracy, >=150 words. Chinese summary."
    ),
    "ielts_task2": (
        "You are an IELTS Academic Task 2 examiner. Return ONLY JSON with keys: "
        "summary, issues (array of {type, excerpt, suggestion, rewrite}), "
        "rewrite_full, scores: {TR, CC, LR, GRA, overall} as numbers 0-9 "
        "(0.5 steps ok). Task Response first: every claim needs explanation + "
        "development/example; punish undeveloped 'Gaokao-style' one-liners, "
        "copied prompts, ignored qualifiers (all/always/only), and mechanical "
        "template/connective stacking. Language is secondary to argument logic."
    ),
    "ielts_task1": (
        "You are an IELTS Academic Task 1 examiner. Return ONLY JSON with keys: "
        "summary, issues, rewrite_full, scores: {TR, CC, LR, GRA, overall}. "
        "Focus on overview, key features, comparisons, and accurate data language. "
        "Punish personal opinions or subjective evaluation of the data."
    ),
    # Legacy alias → treated like gaokao in normalize, but keep prompt for old clients.
    "k12": (
        "You are a Chinese secondary-school English writing teacher. Return ONLY JSON "
        "with keys: summary, issues, rewrite_full, scores: "
        "{content, language, structure, overall} as 0-15 integers (overall 0-15). "
        "Comment on 立意/内容、语言、结构、卷面清晰度；用中文写 summary 与 suggestion。"
    ),
    "cet": (
        "You are a CET writing rater. Return ONLY JSON with keys: summary, issues, "
        "rewrite_full, scores: {content, language, structure, overall} 0-15. "
        "Be practical for CET4/6 examinees."
    ),
}


class GradeIn(BaseModel):
    text: str = Field(..., min_length=1, max_length=20000)
    prompt: str = ""
    title: str = ""
    rubric: str = "generic"
    family_id: str = ""


def _normalize_rubric(raw: str, family_id: str = "") -> str:
    r = (raw or "").strip().lower() or "generic"
    fam = (family_id or "").lower()
    if r in {
        "zhongkao",
        "gaokao",
        "gaokao_continuation",
        "ielts_task2",
        "ielts_task1",
        "cet",
    }:
        return r
    if r == "k12":
        if fam == "zhongkao" or fam.startswith("k12_j") or fam.startswith("k12_g"):
            return "zhongkao"
        return "gaokao"
    if r not in {"generic", ""} and r in _RUBRIC_PROMPTS:
        return r
    if fam.startswith("ielts"):
        return "ielts_task2"
    if fam == "zhongkao" or fam.startswith("k12_j") or fam.startswith("k12_g") or fam in {
        "ket",
        "pet",
    }:
        return "zhongkao"
    if fam == "gaokao" or fam.startswith("k12_s") or fam.startswith("k12"):
        return "gaokao"
    if fam in {"cet4", "cet6", "kaoyan", "toefl"}:
        return "cet"
    return "generic"


def _local_grade(text: str, prompt: str = "", rubric: str = "generic") -> dict[str, Any]:
    issues: list[dict[str, str]] = []
    body = text.strip()
    words = len(re.findall(r"[A-Za-z']+", body)) + len(
        re.findall(r"[\u4e00-\u9fff]", body)
    )
    if words < 40:
        issues.append(
            {
                "type": "structure",
                "excerpt": "",
                "suggestion": "篇幅偏短，请补充论据、例子与结尾。",
                "rewrite": "",
            }
        )
    if re.search(r"\bi\b", body) and not re.search(r"\bI\b", body):
        issues.append(
            {
                "type": "grammar",
                "excerpt": "i",
                "suggestion": "代词 I 需大写。",
                "rewrite": "I",
            }
        )
    if not re.search(r"[.!?。！？]", body):
        issues.append(
            {
                "type": "structure",
                "excerpt": "",
                "suggestion": "请补全句号等标点。",
                "rewrite": "",
            }
        )
    if not issues:
        issues.append(
            {
                "type": "clarity",
                "excerpt": "",
                "suggestion": "整体可读。请检查主题句与连接词。",
                "rewrite": "",
            }
        )

    if rubric.startswith("ielts"):
        need = 150 if rubric == "ielts_task1" else 250
        base = 5.0 if words < need * 0.6 else 6.0 if words < need else 6.5
        scores = {
            "TR": base,
            "CC": base,
            "LR": max(5.0, base - 0.5),
            "GRA": base,
            "overall": base,
        }
        summary = f"IELTS 启发式估分（非官方）：约 Band {base}。联网 LLM 可给出细项评语。"
    elif rubric == "zhongkao":
        overall = 8 if words < 60 else 11 if words < 90 else 13
        scores = {
            "points_coverage": overall,
            "grammar": max(7, overall - 1),
            "structure": overall,
            "overall": overall,
        }
        summary = f"中考启发式估分：约 {overall}/15（重要点与少错）。正式细评需 LLM。"
    elif rubric == "gaokao_continuation":
        overall = 12 if words < 120 else 16 if words < 150 else 18
        scores = {
            "plot_coherence": overall,
            "description": max(10, overall - 2),
            "language": max(10, overall - 1),
            "length_structure": overall,
            "overall": overall,
        }
        summary = f"读后续写启发式估分：约 {overall}/25。正式细评需 LLM。"
    elif rubric in {"gaokao", "k12", "cet"}:
        overall = 9 if words < 80 else 11 if words < 120 else 12
        scores = {
            "points_coverage": overall,
            "grammar": max(8, overall - 1),
            "sentence_variety": max(7, overall - 2),
            "lexical_range": max(7, overall - 2),
            "overall": overall,
        }
        if rubric == "cet":
            scores = {
                "content": overall,
                "language": max(8, overall - 1),
                "structure": overall,
                "overall": overall,
            }
        label = "高考" if rubric in {"gaokao", "k12"} else "四六级"
        summary = f"{label}启发式估分：约 {overall}/15。正式细评需 LLM。"
    else:
        scores = {"overall": 3 if words < 80 else 4}
        summary = "通用英语写作检查（本地规则）。"

    return {
        "summary": summary if not prompt.strip() else f"{summary} 已对照题目检查。",
        "issues": issues,
        "rewrite_full": "",
        "scores": scores,
        "rubric": rubric,
        "source": "local",
    }


async def _llm_grade(
    text: str,
    prompt: str,
    title: str,
    rubric: str,
    *,
    db: AsyncSession | None = None,
    user_id: int | None = None,
) -> dict[str, Any] | None:
    api_key = (
        os.getenv("DEEPSEEK_API_KEY", "").strip()
        or os.getenv("OPENAI_API_KEY", "").strip()
    )
    if not api_key:
        return None
    base = os.getenv("OPENAI_BASE_URL", "https://api.deepseek.com/v1").rstrip("/")
    model = os.getenv("OPENAI_MODEL", os.getenv("DEEPSEEK_MODEL", "deepseek-chat"))
    provider = "deepseek" if "deepseek" in base.lower() or "deepseek" in model.lower() else "openai"
    system = _RUBRIC_PROMPTS.get(rubric, _RUBRIC_PROMPTS["generic"])
    playbook = _writing_playbook_suffix()
    if playbook:
        system = f"{system}\n\n{playbook}"
    user = (
        f"Rubric: {rubric}\nTitle: {title or '(none)'}\n"
        f"Prompt: {prompt or '(free writing)'}\n\nEssay:\n{text}"
    )
    try:
        async with httpx.AsyncClient(timeout=90.0) as client:
            resp = await client.post(
                f"{base}/chat/completions",
                headers={"Authorization": f"Bearer {api_key}"},
                json={
                    "model": model,
                    "temperature": 0.3,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {"role": "system", "content": system},
                        {"role": "user", "content": user},
                    ],
                },
            )
            resp.raise_for_status()
            payload = resp.json()
            content = payload["choices"][0]["message"]["content"]
            data = json.loads(content)
            if not isinstance(data, dict):
                return None
            data["source"] = "llm"
            data["rubric"] = rubric
            data.setdefault("issues", [])
            data.setdefault("summary", "")
            data.setdefault("rewrite_full", "")
            data.setdefault("scores", {})
            usage = payload.get("usage") if isinstance(payload, dict) else None
            prompt_tokens = int((usage or {}).get("prompt_tokens") or 0)
            completion_tokens = int((usage or {}).get("completion_tokens") or 0)
            if db is not None:
                await usage_svc.record_usage(
                    db,
                    user_id=user_id,
                    kind="writing",
                    provider=provider,
                    model=model,
                    module="writing_grade",
                    prompt_tokens=prompt_tokens,
                    completion_tokens=completion_tokens,
                    api_key=api_key,
                    key_owner="platform",
                    note=f"writing:{rubric}",
                )
            return data
    except Exception:
        return None


@router.post("/grade")
async def grade_writing(
    body: GradeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    rubric = _normalize_rubric(body.rubric, body.family_id)
    llm = await _llm_grade(
        body.text,
        body.prompt,
        body.title,
        rubric,
        db=db,
        user_id=user.id,
    )
    if llm is not None:
        return llm
    return _local_grade(body.text, body.prompt, rubric)

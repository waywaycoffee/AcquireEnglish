"""Absurd 5W1H story generation + Chinese→English grading for word flashcards."""

from __future__ import annotations

import asyncio
import json
import re
from hashlib import sha256

import httpx

from app.services.llm_env import resolve_deepseek

_slots = asyncio.Semaphore(3)
_PROMPT_VERSION = "word-flashcard-story-v1"

_STORY_PROMPT = (
    "你在为中国的英语学习者制作「单词闪卡」的背面故事。"
    "给定 3–10 个目标英文词（或短语），你要写一个中文短故事，要求：\n"
    "1) 必须同时具备 5W1H 六要素：who 人物、where 地点、when 时间、"
    "what 发生了什么、why 为什么、how 怎么发生的；缺任何一项都算不合格。\n"
    "2) 荒诞但画面清晰：荒诞来自「设定错位」（例如一只穿西装的章鱼在早高峰地铁里给乘客算命），"
    "不要靠堆砌无意义的名词，也不要写成童话说教。\n"
    "3) 目标词的英文不能在故事里出现，故事只用中文；但每个词都要有明确、自然的中文落点，"
    "让学习者翻译时能自然用上这些英文词，不能为了塞词硬凑。\n"
    "4) 词少时 60–90 字、3–5 句（40–60 个英文词）；词到 8–10 个时放宽到 90–140 字、4–7 句"
    "（60–100 个英文词），保证每个词都有着落。\n"
    "5) 除目标词以外，用词控制在 A2–B1，不要出现生僻词。\n"
    "6) 情节里不要出现屏幕、手机、平板、显示器、电脑界面、弹窗、字幕、招牌、招牌字、"
    "书本内页这类「天然带文字」的东西——这些元素会让配图里冒出字母和乱码。"
    "如果需要一个会发光的道具，就写成发光的毯子、灯笼、镜面、光团或魔法阵之类的实体。\n"
    "只返回 JSON："
    '{"story_zh":"中文故事","plan":{"who":"","where":"","when":"","what":"","why":"","how":""},'
    '"slots":[{"n":1,"word":"目标词","meaning":"该词在故事里对应的中文表述","sentence":2}]}'
    "，其中 slots 的 sentence 是该词落在第几句（从 1 开始）。"
)

_GRADE_PROMPT = (
    "你是中国初中英语老师，正在批改一次「中译英」。"
    "学生看到一段中文故事，要用英文把它翻译出来，并尽量用上给定的目标词。"
    "请只评价翻译质量，不要重写整篇。返回 JSON："
    '{"accuracy":"一两句话说明意思是否译对，指出具体漏译或错译的句子",'
    '"idiom":"一条最值得改的表达（给出更好的英文写法）",'
    '"encouragement":"一句简短、具体的鼓励，不要空话"}'
)


class StoryGenerationError(RuntimeError):
    """Raised when the LLM output cannot be normalised into a card."""


def _clean_words(words: list[dict]) -> list[dict]:
    out: list[dict] = []
    seen: set[str] = set()
    for item in words:
        lemma = re.sub(r"\s+", " ", str(item.get("lemma") or "").strip())
        key = lemma.lower()
        if len(key) < 2 or key in seen:
            continue
        seen.add(key)
        out.append(
            {
                "lemma": lemma[:80],
                "pos": str(item.get("pos") or "").strip()[:24],
                "ipa": str(item.get("ipa") or "").strip()[:120],
                "gloss": str(item.get("gloss") or "").strip()[:200],
            }
        )
        if len(out) >= 10:
            break
    return out


def _normalise_story(payload: object, words: list[dict]) -> dict:
    if not isinstance(payload, dict):
        raise StoryGenerationError("payload 不是对象")
    story = re.sub(r"\s+", "", str(payload.get("story_zh") or "")).strip()
    if not 40 <= len(story) <= 220:
        raise StoryGenerationError(f"故事长度不合格：{len(story)} 字")
    plan_raw = payload.get("plan")
    if not isinstance(plan_raw, dict):
        raise StoryGenerationError("缺少 5W1H")
    plan: dict[str, str] = {}
    for key in ("who", "where", "when", "what", "why", "how"):
        value = str(plan_raw.get(key) or "").strip()
        if not value:
            raise StoryGenerationError(f"5W1H 缺 {key}")
        plan[key] = value[:120]
    slots_raw = payload.get("slots")
    if not isinstance(slots_raw, list):
        raise StoryGenerationError("缺少 slots")
    slots: list[dict] = []
    lemmas = {w["lemma"].lower(): w["lemma"] for w in words}
    for item in slots_raw:
        if not isinstance(item, dict):
            continue
        word = str(item.get("word") or "").strip()
        if word.lower() not in lemmas:
            continue
        meaning = str(item.get("meaning") or "").strip()[:60]
        if not meaning:
            continue
        try:
            sentence = int(item.get("sentence") or 0)
        except (TypeError, ValueError):
            sentence = 0
        slots.append(
            {
                "n": len(slots) + 1,
                "word": lemmas[word.lower()],
                "meaning": meaning,
                "sentence": max(0, sentence),
            }
        )
    if len(slots) < len(words):
        raise StoryGenerationError("有目标词没有落到故事里")
    slots = slots[: len(words)]
    return {"story_zh": story, "plan": plan, "slots": slots}


async def generate_story(words: list[dict]) -> dict:
    """Return {story_zh, plan, slots}; raises StoryGenerationError / RuntimeError."""
    cleaned = _clean_words(words)
    if len(cleaned) < 3:
        raise StoryGenerationError("至少要 3 个词才能编故事")
    # Flashcard stories are independent of the novel-writing kill switch.
    # They use DeepSeek when DEEPSEEK_API_KEY (or BYOK) is present.
    llm = resolve_deepseek()
    if not llm.get("key"):
        raise RuntimeError("LLM_NOT_CONFIGURED")
    digest = sha256(
        json.dumps([_PROMPT_VERSION, cleaned], ensure_ascii=False).encode()
    ).hexdigest()
    payload_in = {
        "targets": [
            {
                "word": w["lemma"],
                "pos": w["pos"],
                "gloss": w["gloss"],
            }
            for w in cleaned
        ],
        "fingerprint": digest[:8],
    }
    last_error: Exception | None = None
    async with _slots:
        async with httpx.AsyncClient(timeout=40) as client:
            for _attempt in range(2):
                try:
                    response = await client.post(
                        f"{llm['base']}/chat/completions",
                        headers={"Authorization": f"Bearer {llm['key']}"},
                        json={
                            "model": llm["model"],
                            "temperature": 0.8,
                            "max_tokens": 900,
                            "response_format": {"type": "json_object"},
                            "messages": [
                                {"role": "system", "content": _STORY_PROMPT},
                                {
                                    "role": "user",
                                    "content": json.dumps(payload_in, ensure_ascii=False),
                                },
                            ],
                        },
                    )
                    response.raise_for_status()
                    content = response.json()["choices"][0]["message"]["content"]
                    return _normalise_story(json.loads(content), cleaned)
                except StoryGenerationError as exc:
                    last_error = exc
                    continue
                except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError) as exc:
                    last_error = exc
                    continue
    raise StoryGenerationError(str(last_error or "故事生成失败"))


# ---------------------------------------------------------------- grading
_SUFFIXES = ("ing", "ed", "es", "s", "'s", "ly", "er", "est")


def _candidates(word: str) -> set[str]:
    base = word.lower().strip()
    out = {base}
    for suffix in _SUFFIXES:
        if base.endswith(suffix) and len(base) - len(suffix) >= 3:
            out.add(base[: -len(suffix)])
    if base.endswith("e") and len(base) >= 4:
        out.add(base[:-1])
    if base.endswith("y") and len(base) >= 4:
        out.add(base[:-1] + "i")
    return {c for c in out if len(c) >= 3}


def word_coverage(answer: str, words: list[dict]) -> dict:
    text = answer.lower()
    tokens = set(re.findall(r"[a-z']+", text))
    used: list[str] = []
    missed: list[str] = []
    for item in words:
        lemma = str(item.get("lemma") or "").strip()
        if not lemma:
            continue
        if " " in lemma:
            hit = lemma.lower() in text
        else:
            cands = _candidates(lemma)
            hit = any(
                token in cands
                or any(token.startswith(c) or c.startswith(token) for c in cands if len(c) >= 4)
                for token in tokens
            )
        (used if hit else missed).append(lemma)
    return {"used": used, "missed": missed}


async def grade_answer(story_zh: str, words: list[dict], answer: str) -> dict:
    coverage = word_coverage(answer, words)
    total = max(1, len(coverage["used"]) + len(coverage["missed"]))
    base_score = round(60 * len(coverage["used"]) / total)
    feedback: dict[str, str] = {
        "accuracy": "",
        "idiom": "",
        "encouragement": "",
    }
    llm = resolve_deepseek()
    if llm.get("key"):
        user_msg = json.dumps(
            {
                "中文故事": story_zh,
                "目标词": [w.get("lemma") for w in words],
                "学生译文": answer,
                "未用上的词": coverage["missed"],
            },
            ensure_ascii=False,
        )
        try:
            async with _slots, httpx.AsyncClient(timeout=30) as client:
                response = await client.post(
                    f"{llm['base']}/chat/completions",
                    headers={"Authorization": f"Bearer {llm['key']}"},
                    json={
                        "model": llm["model"],
                        "temperature": 0.3,
                        "max_tokens": 500,
                        "response_format": {"type": "json_object"},
                        "messages": [
                            {"role": "system", "content": _GRADE_PROMPT},
                            {"role": "user", "content": user_msg},
                        ],
                    },
                )
                response.raise_for_status()
                content = json.loads(
                    response.json()["choices"][0]["message"]["content"]
                )
            for key in ("accuracy", "idiom", "encouragement"):
                value = str(content.get(key) or "").strip()
                if value:
                    feedback[key] = value[:400]
        except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError):
            pass
    quality = 0
    if feedback["accuracy"]:
        quality = 25 if not coverage["missed"] else 18
    elif not coverage["missed"]:
        quality = 25
    score = min(100, base_score + quality)
    return {
        "coverage": coverage,
        "feedback": feedback,
        "score": score,
    }

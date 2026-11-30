"""DeepSeek via resolve_deepseek + httpx; mock fallback when no key."""

from __future__ import annotations

import json
import time
from typing import Iterator

import httpx

from app.services.llm_env import resolve_deepseek

MOCK_BY_STATE = {
    "level_test": "第二题。看这段短文：Tom goes to school by bus every day. 问题，他怎么去学校？",
    "reading": "这一段的重点是作者为什么搬去乡下。你先说说，他提到了哪两个原因？慢慢想，说一两句就行。",
    "shadow_read": "先听一遍：I used to live in the city. 注意 used to 读成一个词，开始读。",
    "speaking_convo": "你刚说城市太吵。那你觉得乡下最安静的是什么时候？举个例子。",
    "review_summary": "这节课新增9个生词，最值得改的是时态混用。下一步我们先把生词过一遍。",
    "fsrs_review": "commit 是什么意思？先想两秒再说。",
}

FALLBACK_TEXT = "刚才没接上，我把这句重说一遍。"
TEMPERATURE = 0.5
MAX_TOKENS = 220


def chat(messages: list, mock_state: str = "reading") -> str:
    llm = resolve_deepseek()
    if not llm.get("key"):
        return MOCK_BY_STATE.get(mock_state, "我现在按当前环节带你练习。")
    try:
        with httpx.Client(timeout=60.0) as client:
            response = client.post(
                f"{llm['base']}/chat/completions",
                headers={
                    "Authorization": f"Bearer {llm['key']}",
                    "Content-Type": "application/json",
                },
                json={
                    "model": llm["model"],
                    "messages": messages,
                    "temperature": TEMPERATURE,
                    "max_tokens": MAX_TOKENS,
                    "stream": False,
                },
            )
            response.raise_for_status()
            data = response.json()
        return str(
            (((data.get("choices") or [{}])[0].get("message") or {}).get("content"))
            or ""
        ).strip() or FALLBACK_TEXT
    except Exception:
        return FALLBACK_TEXT


def chat_stream(messages: list, mock_state: str = "reading") -> Iterator[str]:
    llm = resolve_deepseek()
    if not llm.get("key"):
        text = MOCK_BY_STATE.get(mock_state, "我现在按当前环节带你练习。")
        step = 3
        for i in range(0, len(text), step):
            time.sleep(0.02)
            yield text[i : i + step]
        return

    try:
        with httpx.Client(timeout=60.0) as client:
            with client.stream(
                "POST",
                f"{llm['base']}/chat/completions",
                headers={
                    "Authorization": f"Bearer {llm['key']}",
                    "Content-Type": "application/json",
                    "Accept": "text/event-stream",
                },
                json={
                    "model": llm["model"],
                    "messages": messages,
                    "temperature": TEMPERATURE,
                    "max_tokens": MAX_TOKENS,
                    "stream": True,
                },
            ) as response:
                response.raise_for_status()
                for line in response.iter_lines():
                    if not line:
                        continue
                    raw = line.strip()
                    if not raw.startswith("data:"):
                        continue
                    payload = raw[5:].strip()
                    if payload == "[DONE]":
                        break
                    try:
                        obj = json.loads(payload)
                    except json.JSONDecodeError:
                        continue
                    choices = obj.get("choices") or []
                    if not choices:
                        continue
                    delta = (choices[0].get("delta") or {}).get("content")
                    if delta:
                        yield delta
    except Exception:
        yield FALLBACK_TEXT

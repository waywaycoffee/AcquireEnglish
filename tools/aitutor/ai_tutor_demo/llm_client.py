"""LLM 调用：DeepSeek(OpenAI 兼容) 非流式 + 流式 + 无 Key 时的 mock 兜底。

只用标准库 urllib，不引入第三方依赖。
"""
import json
import time
import urllib.error
import urllib.request

import config

MOCK_BY_STATE = {
    "level_test": "第二题。看这段短文：Tom goes to school by bus every day. 问题，他怎么去学校？",
    "reading": "这一段的重点是作者为什么搬去乡下。你先说说，他提到了哪两个原因？慢慢想，说一两句就行。",
    "shadow_read": "先听一遍：I used to live in the city. 注意 used to 读成一个词，开始读。",
    "speaking_convo": "你刚说城市太吵。那你觉得乡下最安静的是什么时候？举个例子。",
    "review_summary": "这节课新增9个生词，最值得改的是时态混用。下一步我们先把生词过一遍。",
    "fsrs_review": "commit 是什么意思？先想两秒再说。",
}

FALLBACK_TEXT = "刚才没接上，我把这句重说一遍。"


# ---------------- 非流式 ----------------

def chat(messages: list, mock_state: str = "reading") -> str:
    if config.MOCK_MODE:
        return MOCK_BY_STATE.get(mock_state, "我现在按当前环节带你练习。")
    body = _payload(messages, stream=False)
    try:
        with urllib.request.urlopen(_request(body), timeout=60) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        return data["choices"][0]["message"]["content"].strip()
    except Exception:
        return FALLBACK_TEXT


# ---------------- 流式 ----------------

def chat_stream(messages: list, mock_state: str = "reading"):
    """逐段产出文本增量。调用方负责断流时停止迭代。"""
    if config.MOCK_MODE:
        text = MOCK_BY_STATE.get(mock_state, "我现在按当前环节带你练习。")
        step = 3
        for i in range(0, len(text), step):
            time.sleep(0.04)          # 模拟网络抖动，方便前端联调
            yield text[i:i + step]
        return

    body = _payload(messages, stream=True)
    try:
        resp = urllib.request.urlopen(_request(body), timeout=60)
    except Exception:
        yield FALLBACK_TEXT
        return

    try:
        with resp:
            for raw in resp:
                line = raw.decode("utf-8", "ignore").strip()
                if not line or not line.startswith("data:"):
                    continue
                payload = line[5:].strip()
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


# ---------------- 内部 ----------------

def _payload(messages: list, stream: bool) -> dict:
    return {
        "model": config.DEEPSEEK_MODEL,
        "messages": messages,
        "temperature": config.TEMPERATURE,
        "max_tokens": config.MAX_TOKENS,
        "stream": stream,
    }


def _request(body: dict) -> urllib.request.Request:
    return urllib.request.Request(
        config.DEEPSEEK_BASE_URL,
        data=json.dumps(body).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Accept": "text/event-stream" if body.get("stream") else "application/json",
            "Authorization": f"Bearer {config.DEEPSEEK_API_KEY}",
        },
        method="POST",
    )

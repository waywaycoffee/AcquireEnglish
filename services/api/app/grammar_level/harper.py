"""Harper 桥：把「学生句子 → 错误区间 + 建议」接进判题。

Harper 本体是 Rust（Apache-2.0），官方提供 harper.js（WASM）。移动端直接编 WASM
进 Flutter 成本高，先用一个本地小服务隔离：

    node harper_service.js        # 监听 127.0.0.1:8787，POST /check {"text": "..."}

本文件只负责 HTTP 调用与结果归一，不打包 Harper 二进制。服务未启动时返回空列表，
判题自动退回纯规则，不影响主链路。
"""
from __future__ import annotations

import json
import os
import urllib.request
from typing import Any

_ENDPOINT = os.getenv("HARPER_ENDPOINT", "")
_TIMEOUT = float(os.getenv("HARPER_TIMEOUT", "3"))


def available() -> bool:
    return bool(_ENDPOINT)


def check(text: str) -> list[dict[str, Any]]:
    """返回 [{start, end, message, replacements, rule}]，失败或未配置时返回 []。"""
    if not _ENDPOINT or not text.strip():
        return []
    body = json.dumps({"text": text}).encode("utf-8")
    req = urllib.request.Request(
        _ENDPOINT, data=body, headers={"Content-Type": "application/json"}, method="POST"
    )
    try:
        with urllib.request.urlopen(req, timeout=_TIMEOUT) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except Exception:
        return []
    lints = data.get("lints") or data.get("errors") or []
    out = []
    for lint in lints:
        span = lint.get("span") or lint.get("range") or {}
        start = int(span.get("start", lint.get("start", 0)))
        end = int(span.get("end", lint.get("end", 0)))
        out.append(
            {
                "start": start,
                "end": end,
                "text": lint.get("text") or text[start:end],
                "kind": lint.get("kind") or lint.get("rule", ""),
                "message": lint.get("message", ""),
                "suggestions": lint.get("suggestions") or lint.get("replacements") or [],
                "source": "harper",
            }
        )
    return out


def annotate_error_fix(item: dict, response: Any) -> dict[str, Any] | None:
    """error_fix 判错时，用 Harper 给出"这句话还有哪些问题"，作为反馈补充。

    只做提示，不改判分：判分仍以 payload 的 error_span 为准，避免模型/工具误判改分。
    """
    if item.get("type") != "error_fix" or not available():
        return None
    sentence = item.get("payload", {}).get("sentence", "")
    lints = check(sentence)
    if not lints:
        return None
    return {"harper_lints": lints}

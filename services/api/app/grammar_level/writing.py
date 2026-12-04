"""长文本批改：LanguageTool 自建服务（LGPL-2.1，独立进程调用，不修改其代码）。

分工：
- 单题即时反馈 → 本地规则 + Harper sidecar（短句、毫秒级）；
- 作文/长文本 → 这里，一次请求拿全篇问题，按句聚合后给中文建议。

部署（不要用公共 API 做生产，限流且不可控）：
    docker run -d --name languagetool -p 8081:8010 \
      -e Java_Xmx=1g silviof/docker-languagetool
    # 或官方：java -jar languagetool-server.jar --port 8081

环境变量：
    LANGUAGETOOL_URL  默认 http://127.0.0.1:8081
    LANGUAGETOOL_TIMEOUT 默认 8 秒
"""
from __future__ import annotations

import hashlib
import json
import os
import urllib.parse
import urllib.request
from collections import OrderedDict
from typing import Any

LT_URL = os.getenv("LANGUAGETOOL_URL", "http://127.0.0.1:8081").rstrip("/")
LT_TIMEOUT = float(os.getenv("LANGUAGETOOL_TIMEOUT", "8"))
MAX_CHARS = int(os.getenv("LANGUAGETOOL_MAX_CHARS", "8000"))

_CACHE: OrderedDict[str, dict] = OrderedDict()
_CACHE_MAX = 256

# 常见规则 → 中文提示。没有映射的保留原文 message，避免"翻译腔"误导学生。
_ZH_BY_RULE = {
    "EN_A_VS_AN": "冠词 a/an 用错（看后面单词的读音，不看拼写）",
    "A_VS_AN": "冠词 a/an 用错",
    "HE_VERB_AGR": "第三人称单数动词形式不对",
    "EN_VERB_AGR": "主谓一致有问题",
    "SUBJECT_VERB_AGREEMENT": "主谓一致有问题",
    "EN_PRESENT_PERFECT": "现在完成时形式不对",
    "MORFOLOGIK_RULE_EN_US": "拼写可能有误",
    "ENGLISH_WORD_REPEAT_RULE": "同一个词连续重复",
    "UPPERCASE_SENTENCE_START": "句首字母要大写",
    "COMMA_PERIOD": "句末标点不对",
    "TO_TOO": "to / too 混淆",
    "THERE_IS": "there be 搭配不对",
    "IT_ITS": "it / its 混淆",
    "YOUR_YOU_RE": "your / you're 混淆",
    "EN_QUOTES": "引号用法不规范",
}

_ZH_BY_CATEGORY = {
    "GRAMMAR": "语法",
    "STYLE": "表达",
    "CASING": "大小写",
    "PUNCTUATION": "标点",
    "TYPOS": "拼写",
    "CONFUSED_WORDS": "易混词",
    "REDUNDANCY": "冗余",
    "COLLOCATIONS": "搭配",
}


def _cache_key(text: str, language: str) -> str:
    return hashlib.sha1(f"{language}\x00{text}".encode("utf-8")).hexdigest()


def _post_check(text: str, language: str) -> dict[str, Any]:
    data = urllib.parse.urlencode(
        {"text": text, "language": language, "enabledOnly": "false"}
    ).encode("utf-8")
    req = urllib.request.Request(
        f"{LT_URL}/v2/check",
        data=data,
        headers={"Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=LT_TIMEOUT) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _normalize(match: dict, text: str) -> dict[str, Any]:
    rule = match.get("rule") or {}
    category = rule.get("category") or {}
    offset = int(match.get("offset", 0))
    length = int(match.get("length", 0))
    return {
        "offset": offset,
        "length": length,
        "text": text[offset: offset + length],
        "message": match.get("message", ""),
        "short_message": match.get("shortMessage", ""),
        "replacements": [r.get("value", "") for r in (match.get("replacements") or [])][:4],
        "rule_id": rule.get("id", ""),
        "rule_description": rule.get("description", ""),
        "category": category.get("id", ""),
        "category_name": category.get("name", ""),
        "zh_hint": _ZH_BY_RULE.get(rule.get("id", ""))
        or _ZH_BY_CATEGORY.get(category.get("id", ""), ""),
    }


def correct(text: str, language: str = "en-US") -> dict[str, Any]:
    """返回 {matches, count, degraded, chars}。服务挂了就是 degraded=True + 空列表。"""
    text = (text or "").strip()
    if not text:
        return {"matches": [], "count": 0, "degraded": False, "chars": 0}
    if len(text) > MAX_CHARS:
        raise ValueError(f"文本过长（{len(text)} > {MAX_CHARS}），请分段批改")

    key = _cache_key(text, language)
    if key in _CACHE:
        _CACHE.move_to_end(key)
        return _CACHE[key]

    try:
        raw = _post_check(text, language)
    except Exception as exc:  # noqa: BLE001 - 批改是增值功能，不能拖垮主链路
        return {"matches": [], "count": 0, "degraded": True, "chars": len(text),
                "error": f"{type(exc).__name__}: {exc}"}

    matches = [_normalize(m, text) for m in raw.get("matches", [])]
    # 按出现位置排序，前端可直接按段落渲染下划线
    matches.sort(key=lambda m: (m["offset"], m["length"]))
    out = {"matches": matches, "count": len(matches), "degraded": False, "chars": len(text)}
    _CACHE[key] = out
    if len(_CACHE) > _CACHE_MAX:
        _CACHE.popitem(last=False)
    return out


def summary_by_sentence(result: dict[str, Any]) -> list[dict[str, Any]]:
    """把整篇 match 折成"句级摘要"，给老师/学生看，不必逐条读。"""
    buckets: dict[int, list[dict]] = {}
    for m in result.get("matches", []):
        buckets.setdefault(m["offset"], []).append(m)
    out = []
    for _, items in sorted(buckets.items()):
        out.append(
            {
                "offset": items[0]["offset"],
                "count": len(items),
                "hints": sorted({i["zh_hint"] or i["message"] for i in items})[:3],
                "items": items,
            }
        )
    return out

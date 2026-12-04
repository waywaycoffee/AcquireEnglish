"""开放题兜底：只在确定性判题判错、且开启开关时调用一次判分。

默认关闭（GRAMMAR_LLM_JUDGE=0）。原因：一题一调模型的成本远高于语法题的价值，
且模型对"半对"的尺度不稳定，容易让同一份作业两次判分不一样。真要用，必须：
1. 只判 translate / error_fix / 自由表达；
2. 用下面的 rubric 逐条打分，不要求模型给总分；
3. 结果写日志，抽样人工复核，作为教研调参依据。
"""
from __future__ import annotations

import json
import os
from typing import Any, Callable

RUBRIC = """你是 K12 英语教研，只做一件事：判断学生译文是否达到题目要求的语法点。

题目要求（中文）：{zh}
目标语法点：{point_hint}
参考答案：{answers}
学生作答：{student}

逐项判定，输出 JSON：
{{"grammatical": true/false, "target_structure_used": true/false,
  "meaning_ok": true/false, "errors": ["..."], "score": 0-1, "reason": "中文一句话"}}

规则：
- 语法形式优先于措辞。学生用同义表达但目标结构正确，判对。
- 目标结构缺失（例如要求一般现在时三单却用了原形），判错。
- 拼写小错（大小写、标点）不扣分；影响理解的错误扣分。
- 不要因为措辞不如参考答案"地道"而判错。
"""


def build_prompt(item: dict, student: str) -> str:
    p = item.get("payload", {})
    return RUBRIC.format(
        zh=p.get("zh", ""),
        point_hint=item.get("point_id", ""),
        answers=" / ".join(p.get("answers", [])),
        student=student,
    )


def judge(
    item: dict,
    student: str,
    llm_call: Callable[[str], str] | None = None,
) -> dict[str, Any] | None:
    """llm_call 注入你现有的模型调用（输入 prompt，返回文本）。未注入则返回 None。"""
    if llm_call is None or os.getenv("GRAMMAR_LLM_JUDGE", "0") != "1":
        return None
    raw = llm_call(build_prompt(item, student))
    try:
        data = json.loads(raw[raw.find("{"): raw.rfind("}") + 1])
    except Exception:
        return None
    correct = bool(data.get("grammatical")) and bool(data.get("target_structure_used")) and bool(data.get("meaning_ok"))
    return {
        "correct": correct,
        "score": float(data.get("score", 0.0)),
        "reason": str(data.get("reason", "")),
        "errors": data.get("errors", []),
        "judge": "llm",
    }

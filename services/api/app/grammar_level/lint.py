"""句子级 lint 汇总：本地规则 + Harper（可选）。

顺序：
1. 本地 agreement 规则先跑（0 延迟、可解释、覆盖名词主语）；
2. 配了 HARPER_ENDPOINT 再叠加 Harper（覆盖拼写、冠词、搭配、代词一致）；
3. 任一环节失败都返回已拿到的部分，不阻塞交卷。

Harper 只作为"第二意见"：它的 Agreement 规则主要覆盖代词主语，名词主语会漏
（实测 My mother get up at six 不报），不能当唯一判题依据。
"""
from __future__ import annotations

from typing import Any

from . import agreement, harper


def lint_sentence(text: str, *, use_harper: bool = True) -> dict[str, Any]:
    issues: list[dict] = agreement.check(text)
    degraded = False
    harper_used = False
    if use_harper and harper.available():
        try:
            external = harper.check(text)
            harper_used = True
            issues = agreement.merged_issues(text, external)
        except Exception:
            degraded = True
    return {
        "text": text,
        "issues": issues,
        "harper": harper_used,
        "degraded": degraded,
    }


def agreement_issue(text: str) -> dict | None:
    """只取第一条主谓一致问题，供判题辅助用。"""
    for issue in agreement.check(text):
        return issue
    return None


def matches_expected_fix(text: str, expected: str, span: tuple[int, int] | None) -> bool:
    """学生改错题写错时，用 lint 建议确认"他其实知道答案，只是拼写/缩写不规范"。

    仅在建议与标准答案归一化后一致、且问题区间与实际错处重叠时返回 True。
    """
    for issue in agreement.check(text):
        for sug in issue.get("suggestions", []):
            if agreement.normalize_for_compare(sug) == agreement.normalize_for_compare(expected):
                if span is None:
                    return True
                overlap = max(0, min(issue["end"], span[1]) - max(issue["start"], span[0]))
                if overlap / max(1, span[1] - span[0]) >= 0.5:
                    return True
    return False

"""题型判题：确定性规则优先，只有开放题才需要 LLM/Harper。

设计原则
--------
1. 能归一化比对的，绝不调模型。choice / fill_blank / sentence_build / transform
   都是闭集，本地毫秒级判完，离线也能用。
2. 允许"合理等价"：缩写展开（don't = do not）、数字写法（six = 6）、标点与大小写忽略、
   句末句号可有可无。学生写对但被判错，是这类产品最容易流失的地方。
3. 整句构建按 token 序列判，不看字符串：同一答案允许 answers 里列多条语序。
4. translate 用三条闸门：标准答案命中 / required_tokens 全覆盖 + 禁用词不出现 + 相似度达标。
   三条都不满足才落到 LLM rubric（可选，默认关）。
"""
from __future__ import annotations

import difflib
import re
import unicodedata
from typing import Any

# 缩写 → 展开。只收 K12 高频，且两个方向都归一，保证 "don't" 与 "do not" 等价。
_CONTRACTIONS: dict[str, str] = {
    "don't": "do not", "doesn't": "does not", "didn't": "did not",
    "isn't": "is not", "aren't": "are not", "wasn't": "was not", "weren't": "were not",
    "can't": "cannot", "couldn't": "could not", "won't": "will not", "wouldn't": "would not",
    "shouldn't": "should not", "mustn't": "must not", "needn't": "need not",
    "hasn't": "has not", "haven't": "have not", "hadn't": "had not",
    "i'm": "i am", "it's": "it is", "he's": "he is", "she's": "she is",
    "they're": "they are", "we're": "we are", "you're": "you are",
    "i've": "i have", "we've": "we have", "they've": "they have",
    "let's": "let us",
}

_NUMBERS: dict[str, str] = {
    "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
    "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
    "eleven": "11", "twelve": "12", "twenty": "20", "thirty": "30",
}

_TRAILING_PUNCT = re.compile(r"[^a-z0-9' ]+")

# 中文标点也一并处理；NFKC 之后全角会变半角，所以只清 ASCII 之外的符号即可。


def normalize(text: str | None) -> str:
    """小写、去标点、展开缩写、数字统一，返回空格分隔的规范串。"""
    if not text:
        return ""
    s = unicodedata.normalize("NFKC", str(text))
    s = s.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"')
    s = s.lower()
    s = _TRAILING_PUNCT.sub(" ", s)
    out: list[str] = []
    for tok in s.split():
        tok = _NUMBERS.get(tok, tok)
        if tok in _CONTRACTIONS:
            out.extend(_CONTRACTIONS[tok].split())
        else:
            out.append(tok)
    return " ".join(out)


def similarity(a: str, b: str) -> float:
    """token 级相似度，避免字符级把 "He go" 和 "He goes" 判成 0.9。"""
    ta, tb = normalize(a).split(), normalize(b).split()
    if not ta and not tb:
        return 1.0
    return difflib.SequenceMatcher(a=ta, b=tb).ratio()


def _ok(answer: str, extra: list[str] | None = None) -> dict[str, Any]:
    return {"correct": True, "score": 1.0, "answer": answer, "reason": ""}


def _no(answer: str, reason: str, score: float = 0.0) -> dict[str, Any]:
    return {"correct": False, "score": round(score, 3), "answer": answer, "reason": reason}


def _display_answer(item: dict) -> str:
    """提交后展示的标准答案，按题型拼人话。"""
    p, t = item.get("payload", {}), item.get("type")
    if t == "choice":
        texts = [o["text"] for o in p.get("options", []) if o["id"] in p.get("correct_option_ids", [])]
        return " / ".join(texts)
    if t == "fill_blank":
        return "；".join(f"{b['id']}: {b['answer']}" for b in p.get("blanks", []))
    if t == "sentence_build":
        toks = {x["id"]: x["text"] for x in p.get("tokens", [])}
        return " ".join(toks.get(i, i) for i in p["answers"][0]) + "."
    if t == "error_fix":
        return p.get("correct", "")
    if t in ("transform", "translate"):
        return p.get("answers", [""])[0]
    return ""


# ---------------- 各题型 ----------------

_NEG = re.compile(r"\bnot\b|n[’']t\b", re.IGNORECASE)


def _has_negation(text: str) -> bool:
    """判否定极性；缩写 n't / n’t 与 not 都算否定。"""
    return bool(_NEG.search(text or ""))


def grade_choice(payload: dict, response: Any) -> dict[str, Any]:
    correct_ids = list(payload.get("correct_option_ids", []))
    picked = response if isinstance(response, list) else [response]
    picked = [str(x) for x in picked if x is not None]
    if sorted(picked) == sorted(correct_ids):
        return _ok(" / ".join(correct_ids))
    return _no(" / ".join(correct_ids), "选项不对")


def grade_fill_blank(payload: dict, response: Any) -> dict[str, Any]:
    blanks = payload.get("blanks", [])
    if isinstance(response, dict):
        given = [response.get(b["id"], "") for b in blanks]
    elif isinstance(response, list):
        given = [str(x) for x in response] + [""] * len(blanks)
        given = given[: len(blanks)]
    else:
        given = [str(response or "")] + [""] * (len(blanks) - 1)

    hit = 0
    for blank, text in zip(blanks, given):
        accepted = [blank["answer"], *(blank.get("accept") or [])]
        # 一个空里可能有多个词（"don't like"），逐词归一后整体比
        if any(normalize(text) == normalize(a) for a in accepted):
            hit += 1
    score = hit / len(blanks) if blanks else 1.0
    answer = "；".join(f"{b['id']}: {b['answer']}" for b in blanks)
    if hit == len(blanks):
        return _ok(answer)
    return _no(answer, f"{len(blanks) - hit} 个空不对", score)


def grade_sentence_build(payload: dict, response: Any) -> dict[str, Any]:
    tokens = payload.get("tokens", [])
    toks = {t["id"]: t["text"] for t in tokens}
    answers = payload.get("answers", [])
    answer_text = _display_answer({"type": "sentence_build", "payload": payload})

    if not isinstance(response, list):
        return _no(answer_text, "请提交词块顺序")
    # 提交的可能是 token id，也可能是词块文本
    as_ids = [str(x) for x in response]
    as_text = [str(x) for x in response]
    given_text = " ".join(toks.get(x, x) for x in as_ids)

    for ans in answers:
        if as_ids == list(ans):
            return _ok(answer_text)
        # id 顺序不对时，再比文本顺序（前端可能只回传词面）
        ans_text = " ".join(toks.get(x, x) for x in ans)
        if normalize(" ".join(as_text)) == normalize(ans_text):
            return _ok(answer_text)
    return _no(answer_text, f"语序不对：{given_text}", similarity(given_text, answer_text))


def grade_error_fix(payload: dict, response: Any, lints: list[dict] | None = None) -> dict[str, Any]:
    correct = payload.get("correct", "")
    accepted = [correct, *(payload.get("accept") or [])]
    expected = payload.get("error_span")
    answer = correct

    if isinstance(response, dict):
        replacement = str(response.get("replacement") or response.get("text") or "")
        span = response.get("span")
    else:
        replacement, span = str(response or ""), None

    if not any(normalize(replacement) == normalize(a) for a in accepted):
        # 拼写/缩写不规范（doesnt / do not）时，用 lint 建议做一次等价确认：
        # 建议与标准答案一致、且指向同一处，判对但不放宽到"任意近似"。
        for issue in lints or []:
            for sug in issue.get("suggestions", []):
                if normalize(sug) == normalize(correct) and expected and len(span or []) == 2:
                    s, e = int(span[0]), int(span[1])
                    es, ee = int(expected[0]), int(expected[1])
                    overlap = max(0, min(e, ee) - max(s, es))
                    if overlap / max(1, ee - es) >= 0.5:
                        return {"correct": True, "score": 1.0, "answer": answer,
                                "reason": "由语法检查确认（拼写/缩写差异）"}
        return _no(answer, "改后的形式不对")

    # 位置也要对：只改对形式但指错地方，说明没定位到错因
    if expected and span and len(span) == 2:
        s, e = int(span[0]), int(span[1])
        es, ee = int(expected[0]), int(expected[1])
        overlap = max(0, min(e, ee) - max(s, es))
        if overlap / max(1, ee - es) < 0.5:
            return _no(answer, "改对了形式，但指的位置不是错处")
    return _ok(answer)


def grade_transform(payload: dict, response: Any) -> dict[str, Any]:
    answers = payload.get("answers", [])
    text = str(response or "")
    for a in answers:
        if normalize(text) == normalize(a):
            return _ok(a)
    best = max(answers, key=lambda a: similarity(text, a)) if answers else ""
    score = similarity(text, best)
    if normalize(best):
        # 变换题先把「极性」和「句式」挡住，再谈相似度。
        # 否则 "He had finished." 与 "He hadn't finished." 只差一个 n't，
        # 相似度 0.95 会被直接放行，学生抄原句就能过关。
        want_neg = _has_negation(best)
        if want_neg != _has_negation(text):
            return _no(best, "否定形式不对", score)
        if best.rstrip().endswith("?") != text.rstrip().endswith("?"):
            return _no(best, "没有改成疑问句", score)
        if score >= 0.92:
            # 只差标点/缩写，算对
            return _ok(best)
    return _no(best, "句型转换结果不对", score)


def grade_translate(payload: dict, response: Any) -> dict[str, Any]:
    answers = payload.get("answers", [])
    text = str(response or "")
    if not normalize(text):
        return _no(answers[0] if answers else "", "没有作答")

    for a in answers:
        if normalize(text) == normalize(a):
            return _ok(a)

    required = payload.get("required_tokens") or []
    forbid = payload.get("forbid_tokens") or []
    norm = normalize(text)
    missing = [t for t in required if normalize(t) not in norm]
    if missing:
        return _no(answers[0] if answers else "", f"缺少目标结构：{', '.join(missing)}")
    if any(normalize(t) in norm for t in forbid):
        return _no(answers[0] if answers else "", "使用了题目禁止的表达")

    best = max(answers, key=lambda a: similarity(text, a)) if answers else ""
    score = similarity(text, best)
    if score >= 0.85:
        return _ok(best)
    return _no(best, "意思或语法与参考答案偏差较大", score)


_GRADERS = {
    "choice": grade_choice,
    "fill_blank": grade_fill_blank,
    "sentence_build": grade_sentence_build,
    "error_fix": grade_error_fix,
    "transform": grade_transform,
    "translate": grade_translate,
}


def grade_item(item: dict, response: Any, lints: list[dict] | None = None) -> dict[str, Any]:
    """返回 {correct, score, answer, reason}。未知题型直接判错并说明，不静默通过。"""
    fn = _GRADERS.get(item.get("type", ""))
    if fn is None:
        return _no("", f"未支持的题型 {item.get('type')}")
    if item.get("type") == "error_fix":
        out = fn(item.get("payload", {}), response, lints)
    else:
        out = fn(item.get("payload", {}), response)
    out["answer"] = out.get("answer") or _display_answer(item)
    return out

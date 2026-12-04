"""主谓一致检查：补 Harper 的盲区。

实测（harper.js 3.2.0，2026-12）：
    He go to school.                → 命中 Agreement，建议 goes
    He don't like coffee.           → 命中，建议 doesn't
    She have a book.                → 命中，建议 has
    My mother get up at six.        → 未命中
    My brother don't watch TV.      → 未命中
    Tom and his brother goes ...    → 未命中
    Lily take the bus.              → 未命中

也就是说 Harper 的 Agreement 规则主要覆盖**代词主语**，名词短语主语基本不管。
K12 语法题恰恰大量用名词主语，所以不能只靠 Harper：这里补一个高精度、
可解释的主谓一致检查器，只报"能确定数"的句子，宁可漏报不误报。

定位：辅助判题与反馈，不单独判对错。最终正确性仍由题型 grader 决定。
"""
from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Iterable

TOKEN_RE = re.compile(r"[A-Za-z']+|\d+|[^\sA-Za-z']")

SINGULAR_PRONOUNS = {"he", "she", "it", "this", "that", "everyone", "everybody",
                     "someone", "somebody", "nobody", "each", "one"}
PLURAL_PRONOUNS = {"they", "we", "i", "you", "these", "those"}
ADVERBS = {"always", "usually", "often", "sometimes", "never", "also", "still",
           "just", "really", "already", "seldom", "rarely", "normally", "generally"}
PREPOSITIONS = {"in", "on", "at", "to", "for", "with", "by", "from", "of", "about",
                "under", "over", "into", "near", "after", "before", "during", "without"}
DETERMINERS_SG = {"a", "an", "the", "this", "that", "each", "every", "another"}
DETERMINERS_PL = {"these", "those", "many", "few", "several", "both", "all", "some",
                  "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"}
POSSESSIVES = {"my", "your", "his", "her", "its", "our", "their"}
SINGULAR_S_NOUNS = {"news", "maths", "physics", "politics", "series", "species", "means"}

IRREGULAR_PLURAL = {"children", "people", "men", "women", "feet", "teeth", "mice",
                    "police", "staff", "sheep", "deer", "fish"}
AUX_OR_MODAL = {"do", "does", "did", "don't", "doesn't", "didn't", "can", "could",
                "will", "would", "shall", "should", "may", "might", "must", "to"}

BASE_VERBS = {
    "go", "get", "take", "like", "watch", "play", "study", "work", "live", "eat",
    "drink", "run", "walk", "write", "speak", "say", "see", "look", "want", "need",
    "know", "think", "help", "make", "come", "give", "find", "use", "open", "close",
    "start", "finish", "enjoy", "love", "hate", "visit", "buy", "sell", "teach",
    "learn", "sing", "dance", "swim", "cook", "clean", "wash", "carry", "try",
    "fly", "meet", "call", "ask", "answer", "tell", "show", "become", "hope",
    "wish", "remember", "forget", "thank", "wait", "listen", "arrive", "leave",
    "return", "travel", "drive", "ride", "send", "bring", "spend", "pay", "sit",
    "stand", "sleep", "wear", "smile", "cry", "laugh", "jump", "climb", "draw",
}

THIRD_PERSON = {b + "s" for b in BASE_VERBS} | {b + "es" for b in BASE_VERBS}
THIRD_PERSON |= {b[:-1] + "ies" for b in BASE_VERBS if b.endswith("y")}
THIRD_PERSON |= {"has", "does", "goes"}
THIRD_PERSON -= {"haves", "doess"}

BE_FORMS = {"is", "are", "was", "were", "am"}
HAVE_FORMS = {"have", "has"}
DO_FORMS = {"do", "does", "don't", "doesn't"}


@dataclass
class Issue:
    start: int
    end: int
    kind: str
    message: str
    suggestions: list[str] = field(default_factory=list)
    source: str = "local-agreement"

    def as_dict(self) -> dict:
        return {
            "start": self.start,
            "end": self.end,
            "kind": self.kind,
            "message": self.message,
            "suggestions": self.suggestions,
            "source": self.source,
        }


@dataclass
class Tok:
    text: str
    start: int
    end: int

    @property
    def low(self) -> str:
        return self.text.lower()


def tokenize(text: str) -> list[Tok]:
    return [Tok(m[0], m.start(), m.end()) for m in TOKEN_RE.finditer(text)]


def _is_word(t: Tok) -> bool:
    return bool(re.fullmatch(r"[A-Za-z']+", t.text))


def _plural_noun(noun: str) -> bool:
    n = noun.lower()
    if n in SINGULAR_S_NOUNS:
        return False
    if n in IRREGULAR_PLURAL:
        return True
    if n.endswith(("ss", "us", "is", "ous")):
        return False
    return n.endswith("s")


def _subject_number(tokens: list[Tok], verb_idx: int) -> tuple[str, int, int] | None:
    """返回 (number, start, end)，number ∈ {'sg','pl'}；无法确定返回 None。"""
    j = verb_idx - 1
    while j >= 0 and tokens[j].low in ADVERBS:
        j -= 1
    if j < 0:
        return None
    tok = tokens[j]
    if not _is_word(tok):
        return None
    low = tok.low

    if low in SINGULAR_PRONOUNS:
        return "sg", tok.start, tok.end
    if low in PLURAL_PRONOUNS:
        return "pl", tok.start, tok.end
    if low in PREPOSITIONS or low in AUX_OR_MODAL or low in BASE_VERBS or low in THIRD_PERSON:
        return None
    if low in BE_FORMS or low in HAVE_FORMS:
        return None

    # 名词短语：往前收集限定词/形容词/名词，遇到介词或标点就停
    k = j
    saw_and = False
    det: str | None = None
    while k >= 0:
        t = tokens[k]
        if not _is_word(t):
            break
        w = t.low
        if w == "and":
            saw_and = True
            k -= 1
            continue
        if w in PREPOSITIONS or w in AUX_OR_MODAL or w in THIRD_PERSON or w in BASE_VERBS:
            break
        if w in DETERMINERS_SG or w in DETERMINERS_PL:
            det = w
            break
        k -= 1

    if saw_and:
        return "pl", tokens[k + 1].start if k + 1 < len(tokens) else tok.start, tok.end
    # 名词本身的数优先于限定词：the students 仍是复数
    if _plural_noun(low):
        return "pl", tok.start, tok.end
    if det in DETERMINERS_PL:
        return "pl", tok.start, tok.end
    return "sg", tok.start, tok.end


def _third_person_of(base: str) -> str:
    if base.endswith(("s", "x", "z", "ch", "sh", "o")):
        return base + "es"
    if base.endswith("y") and len(base) > 1 and base[-2] not in "aeiou":
        return base[:-1] + "ies"
    return base + "s"


def check(text: str) -> list[dict]:
    """返回主谓一致问题（可能为空）。只处理陈述句里的简单主谓结构。"""
    tokens = tokenize(text)
    issues: list[Issue] = []
    for idx, tok in enumerate(tokens):
        if idx == 0:
            continue  # 祈使句/标题，不管
        low = tok.low
        prev = tokens[idx - 1].low

        is_candidate = (
            low in BASE_VERBS or low in THIRD_PERSON or low in BE_FORMS
            or low in HAVE_FORMS or low in DO_FORMS
        )
        if not is_candidate:
            continue
        # 不定式、助动词/情态动词后面不判
        if prev in AUX_OR_MODAL:
            continue
        # 前面 3 个词内有助动词/情态动词（疑问倒装：Does he go?），动词用原形
        if any(tokens[k].low in AUX_OR_MODAL or tokens[k].low in DO_FORMS
               for k in range(max(0, idx - 3), idx)):
            continue
        # "the answer" 这类是名词不是谓语，别把名词当动词判
        if prev in DETERMINERS_SG or prev in DETERMINERS_PL or prev in POSSESSIVES:
            continue
        # -ed 结尾视为过去式，不判现在时一致
        if low.endswith("ed") and low not in BASE_VERBS:
            continue

        subj = _subject_number(tokens, idx)
        if subj is None:
            continue
        number, s_start, s_end = subj

        suggestion: str | None = None
        if number == "sg":
            if low == "have":
                suggestion = "has"
            elif low == "do":
                suggestion = "does"
            elif low == "don't":
                suggestion = "doesn't"
            elif low == "are":
                suggestion = "is"
            elif low == "were":
                suggestion = "was"
            elif low in BASE_VERBS:
                suggestion = _third_person_of(low)
        else:  # plural / I / you
            if low == "has":
                suggestion = "have"
            elif low == "does":
                suggestion = "do"
            elif low == "doesn't":
                suggestion = "don't"
            elif low == "is":
                suggestion = "are"
            elif low == "was":
                suggestion = "were"
            elif low in THIRD_PERSON and not low.endswith("ss"):
                # 还原三单：goes→go, studies→study, watches→watch
                if low.endswith("ies"):
                    suggestion = low[:-3] + "y"
                elif low.endswith("es"):
                    suggestion = low[:-2]
                elif low.endswith("s"):
                    suggestion = low[:-1]

        if suggestion and suggestion != low:
            issues.append(
                Issue(
                    start=tok.start,
                    end=tok.end,
                    kind="Agreement",
                    message=f"主语是 {'单数' if number == 'sg' else '复数'}，动词形式应改为 {suggestion}",
                    suggestions=[suggestion],
                )
            )
    return [i.as_dict() for i in issues]


def merged_issues(text: str, external: Iterable[dict] = ()) -> list[dict]:
    """本地 + 外部（Harper）合并去重：同一个 span 只留信息更全的一条。"""
    out = check(text)
    seen = {(i["start"], i["end"]) for i in out}
    for e in external:
        key = (int(e.get("start", 0)), int(e.get("end", 0)))
        if key in seen:
            continue
        seen.add(key)
        out.append(e)
    return sorted(out, key=lambda x: (x["start"], x["end"]))


def normalize_for_compare(text: str) -> str:
    """轻量归一：小写、去句末标点、压缩空格、统一缩写写法。

    只用于"建议 vs 标准答案"的等价确认，不参与判分主流程。
    """
    s = re.sub(r"[^a-z0-9' ]+", " ", (text or "").lower().replace("’", "'"))
    s = re.sub(r"\s+", " ", s).strip()
    for a, b in (("doesn't", "does not"), ("don't", "do not"), ("isn't", "is not"),
                 ("aren't", "are not"), ("wasn't", "was not"), ("weren't", "were not")):
        s = s.replace(a, b)
    return s

"""Derive a private study view; never ship original examples or production metadata."""

import itertools
import json
import os
import re
import sqlite3
import sys
import tempfile
import unicodedata
from collections import Counter
from pathlib import Path


def normalized(s):
    return "".join(
        c for c in unicodedata.normalize("NFKD", s.casefold()) if c.isalnum()
    )


def banned(s):
    return "deja" in normalized(s)


def down(s):
    return (
        s[0].lower() + s[1:]
        if re.match(
            r"^(The|It|His|Her|These|This|He|My|You|Your|She|They|Their|Our|We|That|Those|An?|Some|Every|No|Many|Several|Both|Most|All|There)\b",
            s,
        )
        else s
    )


def upper(s):
    return s[:1].upper() + s[1:]


# Substitutions must stay outside the highlighted phrase.
variants = [
    ("in order to", "to"),
    ("as soon as possible", "as quickly as possible"),
    ("as a result of", "because of"),
    ("due to the fact that", "because"),
    ("despite the fact that", "although"),
    ("a large number of", "many"),
    ("is able to", "can"),
    ("are able to", "can"),
    ("has to", "needs to"),
    ("have to", "need to"),
    ("in the middle of", "in the midst of"),
    ("at the moment", "right now"),
    ("every single day", "every day"),
    ("at present", "currently"),
    ("from time to time", "occasionally"),
    ("right away", "immediately"),
    ("a few days later", "several days later"),
    ("on a daily basis", "every day"),
    ("first thing in the morning", "early in the morning"),
    ("because of", "as a result of"),
    ("even though", "although"),
    ("in front of the class", "before the whole class"),
    ("took a look at", "looked at"),
    ("Can you", "Could you"),
    ("Could you", "Would you"),
]


def rewrite(en, zh, tokens, ranges):
    if (
        not en
        or not zh
        or not ranges
        or not tokens
        or tokens[-1][0] + len(tokens[-1][1]) != len(en)
        or banned(en + zh)
        or len(tokens) < 4
    ):
        return
    spans = [(r["start"], r["end"]) for r in ranges]
    if any(en[a : a + len(word)] != word for a, word, *_ in tokens):
        return
    if any(not (0 <= a < b <= len(en)) for a, b in spans):
        return

    def allowed(a, b):
        return not any(a < y and b > x for x, y in spans)

    if en.endswith(".") and not re.search(r'[,;:!?“”"]', en) and len(en) > 32:
        time = re.search(
            r" (yesterday morning|yesterday afternoon|last night|after school|at lunchtime|in the morning|on weekdays|last summer|last week|this afternoon|this morning|every Monday|every weekend|at night|every day|on Friday|before breakfast|after dinner|yesterday|tomorrow)\.$",
            en,
        )
        if (
            time
            and allowed(*time.span())
            and tokens[0][2] in ("PRP", "NNP", "PRP$", "DT")
            and not any(
                t[3] in ("ccomp", "advcl", "relcl", "xcomp", "csubj") for t in tokens
            )
        ):
            return upper(time[1]) + ", " + down(en[: time.start()]) + ".", zh, "time"
    if (
        en.endswith(".")
        and en.count(",") == 1
        and ", " in en
        and not re.search(r'["“”!?;:]', en)
    ):
        head, tail = en[:-1].split(", ")
        # Only move a short temporal adjunct attached to the main predicate.
        if (
            len(tail.split()) >= 3
            and allowed(0, len(head))
            and re.fullmatch(
                r"(?:In|At|During|After|Before|On|Over) (?:the |our |my |her |his |their |a )?(?:[a-z]+ ){0,2}(?:morning|afternoon|evening|night|summer|winter|autumn|spring|weekends?|weekdays?|breakfast|lunch|dinner|class|school|work|recess|practice|training|holidays?|meeting|concert|trip|lesson|game|break|party|Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)",
                head,
            )
            and tokens[0][3] == "prep"
            and tokens[tokens[0][4]][3] == "ROOT"
            and not any(
                t[3] in ("advcl", "ccomp", "conj", "relcl", "xcomp") for t in tokens
            )
        ):
            return upper(tail) + " " + head[0].lower() + head[1:] + ".", zh, "time"
        if (
            re.match(
                r"^(When|Before|After|If|Because|Although|While|Once|Unless|Whenever|As soon as) ",
                head,
            )
            and len(tail.split()) >= 3
            and not re.match("^(and|but|then|so|or) ", tail)
        ):
            if re.search(
                r"\b(he|she|it|they|his|her|their)\b", head, re.IGNORECASE
            ) and tokens[1][2] in ["PRP", "PRP$"]:
                pass
            elif tail and (tail[0].isupper() or upper(tail) != tail):
                return (
                    upper(tail)
                    + (" " if not head.startswith("Although") else ", ")
                    + head[0].lower()
                    + head[1:]
                    + ".",
                    zh,
                    "clause",
                )
    for old, new in variants:
        if old.lower() not in en.lower():
            continue
        m = re.search(r"\b" + old + r"\b", en, re.IGNORECASE)
        if not m or not allowed(*m.span()):
            continue
        if old in ("Can you", "Could you") and (m.start() or not en.endswith("?")):
            continue
        if old == "because of" and en[m.end() :].lower().startswith(" the fact"):
            continue
        if old == "have to" and re.search(
            r"\b(?:will|might|may|would|could|to|not|n't) $", en[: m.start()]
        ):
            continue
        if old == "has to" and en[m.end() :].startswith(" do with"):
            continue
        return (
            en[: m.start()] + (upper(new) if not m.start() else new) + en[m.end() :],
            zh,
            "phrase",
        )
    if re.search(r'["“”;:!]', en) or en[:-1].count(".") or en.count(",") > 0:
        return
    roots = [i for i, t in enumerate(tokens) if t[3] == "ROOT"]
    if len(roots) != 1:
        return
    root = roots[0]

    def linked(names):
        return [i for i, t in enumerate(tokens) if t[4] == root and t[3] in names]

    subjects = linked({"nsubj", "nsubjpass", "expl"})
    if not subjects or linked({"conj", "neg", "parataxis"}):
        return
    subject = subjects[0]
    aux = linked({"aux", "auxpass"})
    first = aux[0] if aux else root
    at, verb, pos, _, _, lemma = tokens[first]
    if (
        en.endswith("?")
        and first == 0
        and verb.lower()
        in ("is", "are", "do", "does", "did", "will", "has", "have", "was", "were")
        and allowed(0, len(verb))
    ):
        if subject != 1 or tokens[1][2] != "PRP" or tokens[2][3] == "neg":
            return
        prefix = (
            "Do you know whether "
            if tokens[1][1] != "you"
            else "Could you tell me whether "
        )
        if lemma == "do":
            return
        return (
            prefix
            + tokens[1][1]
            + " "
            + verb.lower()
            + en[tokens[1][0] + len(tokens[1][1]) :],
            "你知道" + zh.rstrip("？?吗") + "吗？",
            "indirect",
        )
    if not en.endswith(".") or first <= subject:
        return
    if not allowed(at, at + len(verb)) and (
        aux
        or lemma == "be"
        or not any(a == at and b >= at + len(verb) for a, b in spans)
    ):
        return
    if tokens[0][2] not in (
        "DT",
        "PRP",
        "PRP$",
        "NNP",
        "NNS",
        "NNPS",
        "JJ",
        "CD",
        "NN",
    ):
        return
    if tokens[0][3] in ("advmod", "npadvmod", "prep", "mark", "cc") or linked(
        {"advcl"}
    ):
        return
    if any(
        t[3] == "neg" or t[1] in ("'s", "'re", "'m", "'d", "'ll", "'ve") for t in tokens
    ):
        return
    if not re.fullmatch("[a-zA-Z]+", verb):
        return
    if zh.endswith(("？", "?", "！")) or re.search(
        "是否|难道|千万|不要|记得|请|别再", zh
    ):
        return
    if aux or lemma == "be":
        if verb.lower() not in (
            "am",
            "is",
            "are",
            "was",
            "were",
            "has",
            "have",
            "had",
            "can",
            "will",
            "could",
            "would",
            "should",
        ):
            return
        front = upper(verb)
        replacement = ""
    elif pos in ("VBD", "VBZ", "VBP") and re.fullmatch("[a-z]+", lemma):
        front = {"VBD": "Did", "VBZ": "Does", "VBP": "Do"}[pos]
        replacement = lemma + " "
    else:
        return
    rest = en[at + len(verb) : -1].strip()
    subject_text = down(en[:at])
    if tokens[0][2] in ("NNS", "NN", "JJ", "CD") and not tokens[0][1].isupper():
        subject_text = subject_text[0].lower() + subject_text[1:]
    if any(
        tok[3] in ("npadvmod", "mark", "advmod") and i < subject
        for i, tok in enumerate(tokens)
    ):
        return
    body = (subject_text + replacement + rest).strip()
    if not body or "  " in body or front in ("Would", "Should") or "吗" in zh:
        return
    return front + " " + body + "?", zh.rstrip("。.!") + "吗？", "recall"


def derive(source, syntax, out):
    if out.resolve() in (source.resolve(), syntax.resolve()):
        raise ValueError("Choose a separate study output")
    db = sqlite3.connect(source.resolve().as_uri() + "?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    examples = {
        r["example_id"]: r
        for r in db.execute(
            "select example_id,card_id,position,english,chinese,topic,cloze_ranges from examples"
        )
    }
    old = {normalized(r["english"]) for r in examples.values()}
    count = Counter()
    fd, tmp = tempfile.mkstemp(dir=out.parent)
    os.close(fd)
    target = sqlite3.connect(tmp)
    target.executescript("""
    pragma user_version=2;
    create table examples(card_id text,position integer,english text unique,chinese text,topic text,cloze_ranges text,method text);
    create index ex_by_card on examples(card_id,position);
    """)
    idx = {r["id"]: r["sense_id"] for r in db.execute("select id,sense_id from cards")}

    def hide(*args):
        return any(banned(v) for v in args if isinstance(v, str))

    blocked = {
        r[0]
        for r in db.execute(
            "select card_id from tags where register in ('offensive','slang')"
        )
    }
    unsafe = re.compile(
        r"\b(fuck\w*|shit\w*|sexual\w*|porn\w*|intercourse|sex|bitch|cocaine|suicide|asshole)\b|性关系|性行为|色情|性爱|性交|性欲|性交|自杀|吸毒|毒品|性交|强奸|裸体|他妈的|嫖娼",
        re.IGNORECASE,
    )
    for r in db.execute("select * from cards"):
        if hide(*r) or unsafe.search(r["word"] + r["chinese"] + " " + r["english"]):
            blocked.add(r["id"])
    for k in blocked:
        idx.pop(k, None)
    target.execute(
        "create table cards(id text primary key, word text, english text, chinese text, search text,kind text)"
    )
    target.execute("create index lookup on cards(search,id)")
    for r in db.execute("select * from cards"):
        if r["id"] in idx:
            target.execute(
                "insert into cards values(?,?,?,?,?,?)",
                (
                    idx[r["id"]],
                    r["word"],
                    r["english"],
                    r["chinese"],
                    r["search"],
                    r["kind"],
                ),
            )
    for table, fields, keys in [
        ("tags", "card_id scene pattern cn_trap register", "card_id"),
        ("relations", "source_id target_id rank note", "source_id target_id"),
        ("particles", "id prototype scene", ""),
        ("perspectives", "id particle title", ""),
        ("nodes", "id perspective title", ""),
        ("links", "node card_id", "card_id"),
    ]:
        cols = fields.split()
        target.execute(f"create table {table}({','.join(cols)})")
        for r in db.execute(f"select {','.join(cols)} from {table}"):
            if any(r[k] not in idx for k in keys.split()):
                continue
            values = [idx[r[k]] if k in keys.split() else r[k] for k in cols]
            if hide(*values) or unsafe.search(" ".join(map(str, values))):
                continue
            target.execute(
                f"insert into {table} values({','.join('?' for _ in cols)})", values
            )
    for table, key in [
        ("tags", "card_id"),
        ("relations", "source_id"),
        ("links", "node"),
        ("nodes", "perspective"),
        ("perspectives", "particle"),
    ]:
        target.execute(f"create index idx_{table} on {table}({key})")
    with syntax.open() as f:
        for line in f:
            k, t = json.loads(line)
            r = examples.pop(k)
            if (
                r["card_id"] not in idx
                or unsafe.search(r["english"] + " " + r["chinese"])
                or hide(r["topic"])
            ):
                continue
            ranges = json.loads(r["cloze_ranges"])
            try:
                result = rewrite(r["english"], r["chinese"], t, ranges)
            except (IndexError, ValueError):
                continue
            if not result:
                continue
            en, zh, method = result
            norm = normalized(en)
            if norm in old or hide(en, zh):
                continue
            pieces = [r["english"][x["start"] : x["end"]] for x in ranges]
            if method == "recall":
                for root, (at, verb, pos, dep, _, lemma) in enumerate(t):
                    if (
                        dep != "ROOT"
                        or pos not in ("VBD", "VBP", "VBZ")
                        or lemma == "be"
                        or any(
                            tok[3] in ("aux", "auxpass") and tok[4] == root for tok in t
                        )
                    ):
                        continue
                    for i, x in enumerate(ranges):
                        if x["start"] == at:
                            pieces[i] = lemma + pieces[i][len(verb) :]
            spans = []
            for piece in pieces:
                matches = list(
                    re.finditer(
                        r"(?<!\w)" + re.escape(piece) + r"(?!\w)", en, re.IGNORECASE
                    )
                )
                if len(matches) != 1:
                    break
                m = matches[0]
                spans.append({"start": m.start(), "end": m.end()})
            if (
                not spans
                or len(spans) != len(pieces)
                or any(a["end"] > b["start"] for a, b in itertools.pairwise(spans))
            ):
                continue
            target.execute(
                "insert into examples values (?,?,?,?,?,?,?)",
                (
                    idx[r["card_id"]],
                    r["position"],
                    en,
                    zh,
                    r["topic"],
                    json.dumps(spans),
                    method,
                ),
            )
            old.add(norm)
            count[method] += 1
    fresh = [
        (
            "pick up",
            "停车让乘客",
            "Could you [pick] Ellie [up] outside the science museum?",
            "你可以在科学博物馆外接艾莉吗？",
        ),
        (
            "pick up",
            "捡起并收好",
            "Please [pick up] the blocks before the puppy comes in.",
            "小狗进来前，请把积木捡起来收好。",
        ),
        (
            "pick up",
            "不知不觉学会",
            "I [picked up] a few signs from my teammate during practice.",
            "训练时我跟队友学会了几个手语动作。",
        ),
        (
            "pick up",
            "接电话",
            "My phone rang while I was painting, so Leo [picked up].",
            "我在画画时手机响了，利奥帮我接了。",
        ),
        (
            "pick up",
            "风势",
            "The wind [picked up] as our little boat left the pier.",
            "我们的小船刚离开码头，风就大了起来。",
        ),
        (
            "figure out",
            "弄明白",
            "Can we [figure out] why only one wheel spins?",
            "咱们能弄明白为什么只有一个轮子在转吗？",
        ),
        (
            "figure out",
            "计算出",
            "We [figured out] the total cost of the class picnic.",
            "我们算出了班级野餐的总费用。",
        ),
        (
            "find out",
            "得知事实",
            "Let’s [find out] which flowers attract the most butterflies.",
            "我们去看看哪些花最招蝴蝶。",
        ),
        (
            "turn off",
            "用开关",
            "Please [turn] the projector [off] before you leave.",
            "离开前请关掉投影仪。",
        ),
        (
            "give up",
            "停止努力",
            "The tower fell twice, but our team didn’t [give up].",
            "塔倒了两次，但我们小组没有放弃。",
        ),
    ]
    for word, gloss, marked, zh in fresh:
        keys = [
            r[0]
            for r in target.execute(
                "select id from cards where search=? and chinese like ?",
                (word, "%" + gloss + "%"),
            )
        ]
        if len(keys) != 1:
            continue
        en = marked.replace("[", "").replace("]", "")
        if normalized(en) in old:
            continue
        spans = [
            {"start": m.start() - 2 * i, "end": m.end() - 2 * i - 2}
            for i, m in enumerate(re.finditer(r"\[([^\]]+)\]", marked))
        ]
        target.execute(
            "insert into examples values(?,?,?,?,?,?,?)",
            (keys[0], -1, en, zh, "daily", json.dumps(spans), "original_lesson"),
        )
        count["original_lesson"] += 1
    if examples:
        raise ValueError("incomplete analysis")
    print(count)
    print(
        {
            t: target.execute(f"select count(*) from {t}").fetchone()[0]
            for t in ["cards", "examples", "relations", "particles", "links"]
        }
    )
    print(
        "with examples",
        target.execute("select count(distinct card_id) from examples").fetchone()[0],
    )
    target.commit()
    target.close()
    os.replace(tmp, out)


if __name__ == "__main__":
    derive(*map(Path, sys.argv[1:]))

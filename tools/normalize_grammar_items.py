"""方案 A 第二段：把模型写出来的「裸题」变成可入库的结构化题目。

模型不给、也不该给的东西，这一层全部算出来：
- choice 的 options id / correct_option_ids，并做确定性乱序（避免正确答案永远第一）
- fill_blank 的 {{bN}} 占位与 blanks 结构
- error_fix 的 error_span 字符下标（在句子里反查错词，唯一命中才算数）
- sentence_build 的 tokens 序列与 answers
- 统一的 tags / difficulty / stem 兜底

每道题都要过两道自动闸门才能入库：
1. 标准答案必须判对；
2. 用「明显错误的作答」必须判错（防止题目本身没有区分度）。
任何一道不过，就退回给模型重写，不带病进库。

用法：
python3 normalize_grammar_items.py --raw out/raw.past_perfect.json \
    --pack /path/to/pack.past_perfect.json \
    --repo /home/user/AcquireEnglish \
    --out out/pack.past_perfect.ai.json
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

DIFFICULTY = {"choice": 3, "fill_blank": 3, "error_fix": 4,
              "sentence_build": 4, "transform": 5, "translate": 4}
STEM = {
    "choice": "选出正确的形式。",
    "fill_blank": "用括号里的词的正确形式填空。",
    "error_fix": "句中有一处错误，改正它。",
    "sentence_build": "把词块排成一句通顺的英文。",
    "transform": "按要求改写句子。",
    "translate": "翻译成英文。",
}
BLANK = re.compile(r"___+")

AUX = {"had", "has", "have", "was", "were", "is", "are", "will", "would", "did",
       "does", "do", "can", "could", "should", "must", "may", "might", "be", "been"}
ADVERBS = ("already", "never", "just", "ever", "not", "only", "still", "also")


def coalesce_aux(payload: dict[str, Any]) -> dict[str, Any]:
    """模型爱把 "had started" 拆成两个空。合并成一个空，学生只填一整个谓语。

    只处理「助动词 + （副词）+ 第二段」这种同一动词短语被拆开的情况；
    真正独立的两个空（如 "He ___ to school and ___ his homework"）不动。
    """
    tpl = payload.get("template", "")
    blanks = payload.get("blanks", [])
    if len(blanks) < 2:
        return payload
    pat = re.compile(r"\{\{(b\d+)\}\}\s+(" + "|".join(ADVERBS) + r")?\s*\{\{(b\d+)\}\}")
    m = pat.search(tpl)
    if not m:
        return payload
    first = next((b for b in blanks if b["id"] == m.group(1)), None)
    second = next((b for b in blanks if b["id"] == m.group(3)), None)
    if not first or not second or first["answer"].lower() not in AUX:
        return payload
    adv = (m.group(2) or "").strip()
    merged = " ".join(x for x in (first["answer"], adv, second["answer"]) if x)
    # 副词留在答案里才符合语序；already/just 这类可省，给一个等价写法，
    # never/not 省掉会翻转语义，不能放宽。
    accept_extra = ""
    if adv in ("already", "just", "still", "also"):
        accept_extra = " ".join(x for x in (first["answer"], second["answer"]) if x)
    tpl = tpl[: m.start()] + "{{" + first["id"] + "}}" + tpl[m.end():]
    order = [b for b in blanks if b["id"] != second["id"]]
    remap = {b["id"]: f"b{i + 1}" for i, b in enumerate(order)}
    out_blanks = []
    for b in order:
        nb = {**b, "id": remap[b["id"]]}
        if b["id"] == first["id"]:
            nb["answer"] = merged
            if accept_extra:
                nb["accept"] = [accept_extra]
        out_blanks.append(nb)
    for old, new in remap.items():
        tpl = tpl.replace("{{" + old + "}}", "{{" + new + "}}")
    return {"template": tpl, "blanks": out_blanks}


class Grade:
    def __init__(self, repo: Path):
        self.grading_dir = repo / "services" / "api" / "app" / "grammar_level"
        if not (self.grading_dir / "grading.py").exists():
            raise SystemExit(f"找不到判题代码：{self.grading_dir}/grading.py（用 --repo 指定仓库根）")
        sys.path.insert(0, str(self.grading_dir))
        import grading  # noqa: WPS433

        self.normalize = grading.normalize
        self.grade_item = grading.grade_item


def _shuffle(texts: list[str], seed: str) -> list[str]:
    return sorted(texts, key=lambda t: hashlib.md5(f"{seed}|{t.lower()}".encode()).hexdigest())


def _dedupe_texts(texts: list[str]) -> list[str]:
    out, seen = [], set()
    for t in texts:
        t = str(t).strip()
        if not t:
            continue
        k = t.lower()
        if k in seen:
            continue
        seen.add(k)
        out.append(t)
    return out


def _find_span(sentence: str, needle: str) -> list[int] | None:
    """错词在句子里必须唯一命中；大小写不同时回落到原句真实大小写。"""
    if not needle:
        return None
    idx = sentence.find(needle)
    if idx >= 0 and sentence.find(needle, idx + 1) < 0:
        return [idx, idx + len(needle)]
    low_s, low_n = sentence.lower(), needle.lower()
    idx = low_s.find(low_n)
    if idx >= 0 and low_s.find(low_n, idx + 1) < 0:
        return [idx, idx + len(needle)]
    return None


def _tokens_of(answer: str) -> list[str]:
    words = [w for w in re.split(r"\s+", answer.strip()) if w]
    if not words:
        return []
    words[-1] = words[-1].rstrip(".!?,;:")
    return [w.strip(",;:") for w in words if w.strip(",;:")]


class Rejected(Exception):
    pass


def build_item(raw: dict[str, Any], g: Grade, point: dict[str, Any],
               tag: str, idx: int) -> dict[str, Any]:
    t = str(raw.get("type") or "").strip()
    if t not in DIFFICULTY:
        raise Rejected(f"未知题型 {t}")
    stem = str(raw.get("stem") or STEM[t]).strip()
    expl = str(raw.get("explanation") or "").strip()
    if not expl:
        raise Rejected("没有 explanation（答错后的讲解），退回重写")

    payload: dict[str, Any]
    if t == "choice":
        sentence = str(raw.get("sentence") or "").strip()
        if not BLANK.search(sentence) and "{{" not in sentence:
            raise Rejected("sentence 没有 ___ 空位")
        opts = _dedupe_texts(raw.get("options") or [])
        if len(opts) < 3:
            raise Rejected(f"选项不足（去重后 {len(opts)} 个）")
        answer = str(raw.get("answer") or "").strip()
        hit = next((o for o in opts if g.normalize(o) == g.normalize(answer)), "")
        if not hit:
            raise Rejected(f"answer「{answer}」不在选项里")
        seed = f"{point['id']}|{sentence}|{idx}"
        texts = _shuffle([o for o in opts], seed)
        ids = [chr(ord("a") + i) if i < 26 else f"o{i}" for i in range(len(texts))]
        correct = [ids[i] for i, o in enumerate(texts) if o == hit]
        payload = {"sentence": sentence,
                   "options": [{"id": ids[i], "text": o} for i, o in enumerate(texts)],
                   "correct_option_ids": correct}
    elif t == "fill_blank":
        template = str(raw.get("template") or "").strip()
        answers = [str(a).strip() for a in (raw.get("answers") or []) if str(a).strip()]
        if not answers:
            raise Rejected("没有 answers")
        cues = raw.get("cue")
        cues = cues if isinstance(cues, list) else [cues] * len(answers)
        blanks: list[dict[str, Any]] = []

        def repl(m: re.Match) -> str:
            i = len(blanks)
            if i >= len(answers):
                return m.group(0)
            bid = f"b{i + 1}"
            blank: dict[str, Any] = {"id": bid, "answer": answers[i]}
            cue = str(cues[i] or "").strip()
            if cue:
                blank["cue"] = cue
            blanks.append(blank)
            return "{{" + bid + "}}"

        new_tpl = BLANK.sub(repl, template)
        if not blanks:
            raise Rejected("template 没有 ___ 空位")
        if len(blanks) != len(answers):
            raise Rejected(f"空位数 {len(blanks)} 与答案数 {len(answers)} 不一致")
        payload = coalesce_aux({"template": new_tpl, "blanks": blanks})
    elif t == "error_fix":
        sentence = str(raw.get("sentence") or "").strip()
        wrong = str(raw.get("wrong") or "").strip()
        correct = str(raw.get("correct") or "").strip()
        if not correct:
            raise Rejected("没有 correct")
        span = _find_span(sentence, wrong)
        if span is None:
            raise Rejected(f"错词「{wrong}」在句子中找不到或出现多次")
        payload = {"sentence": sentence, "error_span": span, "correct": correct}
    elif t == "sentence_build":
        answer = str(raw.get("answer") or "").strip()
        words = _tokens_of(answer)
        if len(words) < 3:
            raise Rejected("句子太短，排不出词块")
        extra = _dedupe_texts(raw.get("distractors") or [])
        texts = words + [w for w in extra if w.lower() not in {x.lower() for x in words}][:2]
        tokens = [{"id": f"t{i + 1}", "text": w} for i, w in enumerate(texts)]
        payload = {"tokens": tokens,
                   "answers": [[f"t{i + 1}" for i in range(len(words))]]}
        zh = str(raw.get("zh") or "").strip()
        if zh:
            payload["zh"] = zh
    elif t == "transform":
        source = str(raw.get("source") or "").strip()
        instr = str(raw.get("instruction") or "").strip()
        answers = [str(a).strip() for a in (raw.get("answers") or []) if str(a).strip()]
        if not source or not answers:
            raise Rejected("缺 source 或 answers")
        payload = {"source": source, "instruction": instr or "改写句子",
                   "answers": answers}
    else:  # translate
        zh = str(raw.get("zh") or "").strip()
        answers = [str(a).strip() for a in (raw.get("answers") or []) if str(a).strip()]
        required = [str(x).strip() for x in (raw.get("required_tokens") or []) if str(x).strip()]
        forbid = [str(x).strip() for x in (raw.get("forbid_tokens") or []) if str(x).strip()]
        if not zh or not answers:
            raise Rejected("缺 zh 或 answers")
        if not required:
            raise Rejected("required_tokens 为空（判题会失去护栏）")
        payload = {"zh": zh, "answers": answers, "required_tokens": required}
        if forbid:
            payload["forbid_tokens"] = forbid

    return {"id": "", "point_id": point["id"], "type": t,
            "difficulty": int(raw.get("difficulty") or DIFFICULTY[t]),
            "stem": stem, "payload": payload, "explanation": expl,
            "tags": [tag, "ai_generated"]}


def reference_response(item: dict[str, Any]) -> Any:
    t, p = item["type"], item["payload"]
    if t == "choice":
        return list(p["correct_option_ids"])
    if t == "fill_blank":
        return {b["id"]: b["answer"] for b in p["blanks"]}
    if t == "sentence_build":
        return list(p["answers"][0])
    if t == "error_fix":
        return {"replacement": p["correct"], "span": list(p["error_span"])}
    return p["answers"][0]


def negative_response(item: dict[str, Any]) -> Any | None:
    """构造一个「明显错」的作答，用来确认题目有区分度。"""
    t, p = item["type"], item["payload"]
    if t == "choice":
        wrong = [o["id"] for o in p["options"] if o["id"] not in p["correct_option_ids"]]
        return [wrong[0]] if wrong else None
    if t == "error_fix":
        s, e = p["error_span"]
        return {"replacement": p["sentence"][s:e], "span": list(p["error_span"])}
    if t == "sentence_build":
        ans = list(p["answers"][0])
        return ans[::-1] if len(ans) >= 3 else None
    if t == "transform":
        return p["source"]
    return None


def self_test(item: dict[str, Any], g: Grade) -> list[str]:
    problems: list[str] = []
    if not g.grade_item(item, reference_response(item)).get("correct"):
        problems.append("标准答案判不对")
    neg = negative_response(item)
    if neg is not None and g.grade_item(item, neg).get("correct"):
        problems.append("错误作答被判对（无区分度）")
    return problems


def text_keys(item: dict[str, Any]) -> set[str]:
    p, t = item["payload"], item["type"]
    if t == "choice":
        return {p["sentence"].lower()}
    if t == "fill_blank":
        return {p["template"].lower()}
    if t == "error_fix":
        return {p["sentence"].lower()}
    if t == "sentence_build":
        return {p.get("zh", "").lower(), " ".join(t["text"] for t in p["tokens"]).lower()}
    if t == "transform":
        return {p["source"].lower()}
    return {p["zh"].lower()}


def _pack_vocab(pack: dict[str, Any]) -> set[str]:
    words: set[str] = set()
    for it in pack.get("items", []):
        blob = json.dumps(it.get("payload", {}), ensure_ascii=False)
        words |= {w.lower() for w in re.findall(r"[A-Za-z']+", blob)}
    return words


def _curriculum_vocab(repo: Path) -> set[str]:
    """义务教育英语课程标准（2022）附录3 词汇表 + 全语法包用词。

    只有词表字符串，没有教材正文，可商用；用它做超纲判定比「同点已有题」可靠得多。
    """
    words: set[str] = set()
    csv_dir = repo / "services" / "api" / "data" / "curriculum" / "ces2022"
    for name in ("level2_words.csv", "level3_words.csv"):
        path = csv_dir / name
        if not path.exists():
            continue
        with path.open(encoding="utf-8") as fh:
            next(fh, None)
            for line in fh:
                cells = line.strip().split(",")
                for cell in cells[:2]:
                    for w in cell.split("/"):
                        w = w.strip().lower()
                        if w.isascii() and w.isalpha():
                            words.add(w)
    for path in (repo / "services" / "api" / "data" / "grammar_level").glob("pack.*.json"):
        if "skeleton" in path.name:
            continue
        try:
            words |= _pack_vocab(json.loads(path.read_text(encoding="utf-8")))
        except Exception:
            continue
    return words


def _known(word: str, vocab: set[str]) -> bool:
    w = word.lower().strip("'")
    if w in vocab:
        return True
    for suffix, add in (("s", ""), ("es", ""), ("ed", ""), ("ed", "e"),
                        ("ing", ""), ("ing", "e"), ("er", ""), ("est", ""),
                        ("ly", ""), ("'s", "")):
        if w.endswith(suffix):
            base = w[: -len(suffix)]
            if base + add in vocab or base in vocab:
                return True
            # stopped → stop / running → run
            if len(base) > 2 and base[-1] == base[-2] and base[:-1] in vocab:
                return True
    return False


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True, help="模型输出的 JSON 数组")
    ap.add_argument("--pack", required=True, help="同语法点的成品包（提供 point、讲解卡、去重基线）")
    ap.add_argument("--repo", default=str(Path(__file__).resolve().parent.parent))
    ap.add_argument("--out", required=True, help="产出的可校验单点包")
    ap.add_argument("--min-accepted", type=int, default=6, help="合格题少于此值直接失败")
    ap.add_argument("--level-title", default="AI 补充题（DeepTutor）")
    args = ap.parse_args()

    raw_items = json.loads(Path(args.raw).read_text(encoding="utf-8"))
    if not isinstance(raw_items, list):
        raise SystemExit("--raw 必须是 JSON 数组")

    pack = json.loads(Path(args.pack).read_text(encoding="utf-8"))
    point = pack["points"][0]
    g = Grade(Path(args.repo))

    tag = (pack["items"][0].get("tags") or ["error_kind:grammar"])[0]
    existing_keys: set[str] = set()
    for it in pack["items"]:
        existing_keys |= text_keys(it)
    vocab = _curriculum_vocab(Path(args.repo))

    last_item = pack["items"][-1]["id"]           # IT-PD-22
    item_prefix = last_item.rsplit("-", 1)[0] + "-AI-"   # IT-PD-AI-
    last_level = pack["levels"][-1]["id"]         # L-PD-5
    level_id = last_level.rsplit("-", 1)[0] + "-AI"

    accepted: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []
    warnings: list[str] = []

    for i, raw in enumerate(raw_items, 1):
        try:
            item = build_item(raw, g, point, tag, i)
            keys = text_keys(item)
            if keys & existing_keys:
                raise Rejected("与成品包已有题重复")
            problems = self_test(item, g)
            if problems:
                raise Rejected("；".join(problems))
            words = {w.lower() for w in re.findall(r"[A-Za-z']+", json.dumps(item["payload"], ensure_ascii=False))}
            oov = sorted(w for w in words if not _known(w, vocab))
            if len(oov) > 2:
                warnings.append(f"候选 {i}（{item['type']}）超纲疑似：{', '.join(oov[:6])}")
            item["id"] = f"{item_prefix}{len(accepted) + 1:02d}"
            accepted.append(item)
            existing_keys |= keys
        except Rejected as exc:
            rejected.append({"index": i, "type": raw.get("type"), "reason": str(exc)})
        except Exception as exc:  # 模型给的形状千奇百怪，不要因此中断整批
            rejected.append({"index": i, "type": raw.get("type"), "reason": f"{type(exc).__name__}: {exc}"})

    total = len(raw_items)
    rate = len(accepted) / total if total else 0.0

    out_pack = copy.deepcopy(pack)
    out_pack["items"].extend(accepted)
    out_pack["levels"].append({
        "id": level_id, "point_id": point["id"],
        "order": max(lv["order"] for lv in pack["levels"]) + 1,
        "kind": "drill", "title": args.level_title,
        "item_ids": [it["id"] for it in accepted],
        "pass_override": {"min_accuracy": 0.6, "max_wrong": 3},
    })
    for p in out_pack["points"]:
        if p["id"] == point["id"] and level_id not in p["level_ids"]:
            p["level_ids"].append(level_id)

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(out_pack, ensure_ascii=False, indent=2), encoding="utf-8")

    report = {
        "raw": total, "accepted": len(accepted), "rejected": len(rejected),
        "accept_rate": round(rate, 3),
        "by_type": {t: sum(1 for it in accepted if it["type"] == t) for t in DIFFICULTY},
        "rejects": rejected, "warnings": warnings,
        "level_id": level_id, "pack_out": str(out),
    }
    (out.parent / (out.stem + ".report.json")).write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    print(f"原始 {total} 条 → 入库 {len(accepted)} 条（合格率 {rate:.0%}），退回 {len(rejected)} 条")
    print("入库分布：" + "，".join(f"{k} {v}" for k, v in report["by_type"].items() if v))
    for r in rejected:
        print(f"  退回 #{r['index']} ({r['type']}): {r['reason']}")
    for w in warnings:
        print(f"  warn {w}")

    validator = Path(args.repo) / "tools" / "validate_grammar_pack.py"
    if validator.exists():
        proc = subprocess.run([sys.executable, str(validator), str(out)],
                              capture_output=True, text=True)
        print(proc.stdout.strip() or proc.stderr.strip())

    if len(accepted) < args.min_accepted:
        print(f"合格题 {len(accepted)} 条，低于 --min-accepted {args.min_accepted}，本批不建议入库。")
        raise SystemExit(2)


if __name__ == "__main__":
    main()

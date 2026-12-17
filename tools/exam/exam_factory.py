"""试题工厂：语料包 → 考点单元 → 规则构题 → 硬质检 → 中文解析 → 入库。

设计原则：**答案由语料事实决定，不由模型决定**。
题干取自词图语料里的例句，空格位置来自真实定位到的目标词（含屈折变化），
干扰项从同级同主题的其他词里抽，模型只负责写解析——这样模型出错也不会
污染答案，质检可以用纯规则卡死。

用法（ECS 上跑，带 DeepSeek 密钥）：
    python exam_factory.py --limit 200                  # 产出到 tmp 目录并打印统计
    python exam_factory.py --limit 200 --explain        # 再用模型补中文解析
    python exam_factory.py --limit 200 --explain --to-seed   # 追加进生产题库

可选：
    --cefr A1,A2        限定难度
    --no-explain        跳过模型解析（无密钥时的兜底，解析用释义模板）
    --dry-run           只报告计划题量，不写文件
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import random
import re
import sys
import uuid
from pathlib import Path
from typing import Any

CEFR_DIFFICULTY = {"A1": 1, "A2": 1, "B1": 2, "B2": 2, "C1": 3, "C2": 3}
BLANK = "______"
MIN_GLOSS_OVERLAP = 0.34  # 干扰项与正确项中文释义重合过多 → 视为近义，弃用


# ------------------------------------------------------------------ 语料单元
def load_units(atlas_dir: Path, cefr_filter: set[str]) -> list[dict[str, Any]]:
    units: dict[str, dict[str, Any]] = {}
    for path in sorted(atlas_dir.glob("word_atlas*.json")):
        doc = json.loads(path.read_text(encoding="utf-8"))
        for entry in doc.get("words", []):
            word = str(entry.get("word") or "").strip()
            example = str(entry.get("example") or "").strip()
            gloss = str(entry.get("gloss") or "").strip()
            level = str(entry.get("cefr") or "").strip().upper()
            if not word or not example or not gloss or level not in CEFR_DIFFICULTY:
                continue
            if cefr_filter and level not in cefr_filter:
                continue
            if " " in word:  # 多词词条先不进工厂，定位规则另做
                continue
            units.setdefault(word.lower(), {
                "word": word.lower(),
                "gloss": gloss,
                "cefr": level,
                "topic": str(entry.get("topic") or "general"),
                "example": example,
            })
    return sorted(units.values(), key=lambda u: (u["cefr"], u["word"]))


def _forms(word: str) -> list[str]:
    w = word.lower()
    forms = {w, w + "s", w + "es", w + "ed", w + "d", w + "ing", w + "ly"}
    if w.endswith("y"):
        forms |= {w[:-1] + "ies", w[:-1] + "ied", w[:-1] + "ily"}
    if w.endswith("e"):
        forms |= {w[:-1] + "ing", w[:-1] + "ed", w + "r", w + "st"}
    if len(w) > 3 and w[-1] not in "aeiouwxy" and w[-2] in "aeiou" and w[-3] not in "aeiou":
        forms |= {w + w[-1] + "ed", w + w[-1] + "ing", w + w[-1] + "er", w + w[-1] + "est"}
    return sorted(forms, key=len, reverse=True)


def locate(sentence: str, word: str) -> tuple[int, int] | None:
    """在例句里定位目标词（含屈折），词边界匹配，返回字符区间。"""
    for form in _forms(word):
        for match in re.finditer(rf"\b{re.escape(form)}\b", sentence, re.IGNORECASE):
            return match.start(), match.end()
    return None


# ------------------------------------------------------------------ 构题
def _gloss_overlap(a: str, b: str) -> float:
    sa = {c for c in re.sub(r"[；;，,、\s]", "", a)}
    sb = {c for c in re.sub(r"[；;，,、\s]", "", b)}
    if not sa or not sb:
        return 0.0
    return len(sa & sb) / min(len(sa), len(sb))


def build_items(units: list[dict[str, Any]], per_word: int, rng: random.Random) -> list[dict[str, Any]]:
    by_cefr: dict[str, list[dict[str, Any]]] = {}
    for unit in units:
        by_cefr.setdefault(unit["cefr"], []).append(unit)

    items: list[dict[str, Any]] = []
    seen_stems: set[str] = set()
    for unit in units:
        sentence = unit["example"]
        span = locate(sentence, unit["word"])
        if span is None:
            continue
        start, end = span
        stem = f"{sentence[:start]}{BLANK}{sentence[end:]}"
        key_hash = hashlib.sha1(stem.lower().encode()).hexdigest()
        if key_hash in seen_stems:
            continue
        seen_stems.add(key_hash)

        # 干扰项：同难度、非目标词、语义不重合、词形不在原句里出现
        pool = [
            other for other in by_cefr.get(unit["cefr"], [])
            if other["word"] != unit["word"]
            and _gloss_overlap(unit["gloss"], other["gloss"]) < MIN_GLOSS_OVERLAP
            and not re.search(rf"\b{re.escape(other['word'])}\b", sentence, re.IGNORECASE)
            and locate(sentence, other["word"]) is None
        ]
        if len(pool) < 3:
            continue
        rng.shuffle(pool)
        chosen = pool[:3]
        options = [(unit["word"], True)] + [(c["word"], False) for c in chosen]
        rng.shuffle(options)
        keys = "ABCD"
        answer = ""
        payload = []
        for idx, (text, is_answer) in enumerate(options):
            payload.append({"key": keys[idx], "text": text})
            if is_answer:
                answer = keys[idx]
        items.append({
            "stem": stem,
            "original_stem": sentence,
            "passage": "",
            "stem_group": "",
            "options": payload,
            "answer": answer,
            "target": unit["word"],
            "gloss": unit["gloss"],
            "cefr_level": unit["cefr"],
            "topic": unit["topic"],
            "point_id": f"vocab.{unit['topic']}",
            "sub_point": f"{unit['cefr']} 词义辨析",
            "difficulty": CEFR_DIFFICULTY[unit["cefr"]],
            "q_type": "single",
            "distractor_gloss": {c["word"]: c["gloss"] for c in pool[:12]},
            "candidates": [c["word"] for c in pool[:12]],
        })
        if len(items) >= per_word:
            break
    return items


OPTION_PROMPT = (
    "你是英语命题老师。每题给出一个已挖空的句子、正确答案和候选词表。"
    "请从候选词表里挑 3 个与正确答案词性相同、放进句子语法上也成立但不合句意的干扰项。"
    "只能从候选表里选，不得重复，不得选正确答案。"
    '返回 JSON：{"items":[{"id":"<原样返回>","distractors":["w1","w2","w3"]}]}'
)


async def refine_options(items: list[dict[str, Any]], key: str, base: str, model: str,
                         batch: int = 8) -> None:
    """用模型把机械抽样的干扰项换成同词性、更合理的干扰项。

    答案与题干不参与改动，因此模型出错只会让干扰项变差，不会让答案变错；
    非法返回（不在候选表、重复、含答案）整条回退到规则抽样结果。
    """
    if not key:
        return
    import httpx

    async with httpx.AsyncClient(timeout=httpx.Timeout(90.0, connect=10.0)) as client:
        for start in range(0, len(items), batch):
            chunk = [it for it in items[start:start + batch] if len(it.get("candidates") or []) >= 3]
            if not chunk:
                continue
            payload = [{
                "id": it["_uid"],
                "stem": it["stem"],
                "answer": it["target"],
                "answer_gloss": it["gloss"],
                "candidates": it["candidates"],
            } for it in chunk]
            try:
                resp = await client.post(
                    f"{base}/chat/completions",
                    headers={"Authorization": f"Bearer {key}"},
                    json={
                        "model": model,
                        "temperature": 0.3,
                        "max_tokens": 1500,
                        "response_format": {"type": "json_object"},
                        "messages": [
                            {"role": "system", "content": OPTION_PROMPT},
                            {"role": "user", "content": json.dumps(payload, ensure_ascii=False)},
                        ],
                    },
                )
                resp.raise_for_status()
                data = json.loads(resp.json()["choices"][0]["message"]["content"])
            except Exception as exc:
                print(f"  干扰项批处理失败（{type(exc).__name__}），保留规则抽样", flush=True)
                continue
            chosen_map = {}
            for row in data.get("items", []):
                if isinstance(row, dict) and row.get("id"):
                    chosen_map[str(row["id"])] = [str(w).strip().lower() for w in (row.get("distractors") or [])]
            for item in chunk:
                picks = chosen_map.get(item["_uid"], [])
                pool = set(item["candidates"])
                picks = [w for w in picks if w in pool and w != item["target"]]
                if len(picks) < 3 or len(set(picks)) < 3:
                    continue
                picks = list(dict.fromkeys(picks))[:3]
                if any(w in item["stem"].lower().replace(BLANK, "") for w in picks):
                    continue
                correct = next(o["text"] for o in item["options"] if o["key"] == item["answer"])
                new_opts = [correct] + picks
                # 用题干哈希做稳定洗牌，保证可复现
                rng = random.Random(hashlib.sha1(item["stem"].encode()).hexdigest())
                rng.shuffle(new_opts)
                keys = "ABCD"
                item["options"] = [{"key": keys[i], "text": t} for i, t in enumerate(new_opts)]
                item["answer"] = keys[new_opts.index(correct)]
            print(f"  干扰项进度 {min(start + batch, len(items))}/{len(items)}", flush=True)

# ------------------------------------------------------------------ 质检
def qa(items: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], list[dict[str, str]]]:
    kept: list[dict[str, Any]] = []
    dropped: list[dict[str, str]] = []
    shingles: dict[str, set[str]] = {}

    def tokens(text: str) -> set[str]:
        return set(re.findall(r"[a-z']+", text.lower()))

    for item in items:
        stem = item["stem"]
        options = item["options"]
        reason = ""
        if BLANK not in stem:
            reason = "缺空格"
        elif len(options) != 4:
            reason = "选项数不对"
        elif len({o["text"].lower() for o in options}) != 4:
            reason = "选项重复"
        elif item["answer"] not in {o["key"] for o in options}:
            reason = "答案键不在选项里"
        elif any(o["text"].lower() in stem.lower().replace(BLANK, "") for o in options):
            reason = "某选项已出现在题干原文"
        elif not item["target"] or item["target"] not in [o["text"] for o in options if o["key"] == item["answer"]]:
            reason = "答案不是目标词"
        if not reason:
            bag = tokens(stem.replace(BLANK, ""))
            for key, other in shingles.items():
                if bag and other and len(bag & other) / len(bag | other) > 0.85:
                    reason = f"与已有题近似（{key[:8]}）"
                    break
            if not reason:
                shingles[hashlib.sha1(stem.encode()).hexdigest()] = bag
        if reason:
            dropped.append({"target": item.get("target", ""), "reason": reason})
        else:
            kept.append(item)
    return kept, dropped


# ------------------------------------------------------------------ 解析
def fallback_analysis(item: dict[str, Any]) -> str:
    wrong = "、".join(
        f"{o['text']}（{item['distractor_gloss'].get(o['text'], '')}）"
        for o in item["options"] if o["key"] != item["answer"]
    )
    return f"空格处需填 {item['target']}，意为“{item['gloss']}”。干扰项 {wrong} 与句意不符。"


PROMPT = (
    "你是英语命题老师。下面每道题都是从真实例句挖掉一个词得到的四选一。"
    "正确项已给出，请只写中文解析，不要改动题干、选项和答案。"
    "返回 JSON：{\"items\":[{\"id\":\"<原样返回>\",\"analysis\":\"<80字内，说明为什么正确项合适、干扰项为什么不合适>\"}]}"
)


async def explain_items(items: list[dict[str, Any]], key: str, base: str, model: str,
                        batch: int = 12) -> None:
    if not key:
        for item in items:
            item["analysis"] = fallback_analysis(item)
        return
    import httpx  # 只在补解析时用，本地无依赖也能跑构题与质检

    async with httpx.AsyncClient(timeout=httpx.Timeout(90.0, connect=10.0)) as client:
        for start in range(0, len(items), batch):
            chunk = items[start:start + batch]
            payload = [
                {
                    "id": item["_uid"],
                    "stem": item["stem"],
                    "options": {o["key"]: o["text"] for o in item["options"]},
                    "answer": item["answer"],
                    "target_gloss": item["gloss"],
                }
                for item in chunk
            ]
            try:
                resp = await client.post(
                    f"{base}/chat/completions",
                    headers={"Authorization": f"Bearer {key}"},
                    json={
                        "model": model,
                        "temperature": 0.2,
                        "max_tokens": 2000,
                        "response_format": {"type": "json_object"},
                        "messages": [
                            {"role": "system", "content": PROMPT},
                            {"role": "user", "content": json.dumps(payload, ensure_ascii=False)},
                        ],
                    },
                )
                resp.raise_for_status()
                data = json.loads(resp.json()["choices"][0]["message"]["content"])
                got = {str(row.get("id")): str(row.get("analysis") or "").strip()
                       for row in data.get("items", []) if isinstance(row, dict)}
            except Exception as exc:
                print(f"  解析批次失败（{type(exc).__name__}），用模板兜底", flush=True)
                got = {}
            for item in chunk:
                text = got.get(item["_uid"], "")
                item["analysis"] = text if len(text) >= 8 else fallback_analysis(item)
            print(f"  解析进度 {min(start + batch, len(items))}/{len(items)}", flush=True)


# ------------------------------------------------------------------ 入库
def to_seed_rows(items: list[dict[str, Any]], paper_base: int) -> list[dict[str, Any]]:
    rows = []
    for idx, item in enumerate(items, 1):
        rows.append({
            "paper_id": paper_base,
            "section_no": 1,
            "q_no": idx,
            "q_type": "single",
            "stem_group": "",
            "passage": "",
            "stem": item["stem"],
            "original_stem": item["original_stem"],
            "options": item["options"],
            "answer": item["answer"],
            "analysis": item["analysis"],
            "point_id": item["point_id"],
            "sub_point": item["sub_point"],
            "cefr_level": item["cefr_level"],
            "difficulty": item["difficulty"],
            "word_ids": [item["target"]],
            "needs_review": False,
            "copyright_status": "generated",
            "exam_tags": [],
            "paper_name": f"试题工厂 {item['cefr_level']} 词义辨析",
        })
    return rows


def next_paper_id(seed_path: Path) -> int:
    if not seed_path.is_file():
        return 1
    top = 0
    for line in seed_path.read_text(encoding="utf-8").splitlines():
        try:
            top = max(top, int(json.loads(line).get("paper_id") or 0))
        except Exception:
            continue
    return top + 1


# ------------------------------------------------------------------ 主流程
async def main_async(args) -> int:
    root = Path(args.root).resolve()
    units = load_units(root / "services/api/data/syllabus", {c.strip().upper() for c in args.cefr.split(",") if c.strip()})
    print(f"可用语料单元 {len(units)} 个（CEFR {args.cefr or '全部'}）")
    if args.dry_run:
        print(f"计划产出最多 {args.limit} 题")
        return 0

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    rng = random.Random(args.seed)
    items = build_items(units, per_word=args.limit, rng=rng)
    print(f"规则构题 {len(items)} 道（例句定位失败的词已跳过）")
    for item in items:
        item["_uid"] = hashlib.sha1(item["stem"].encode()).hexdigest()[:10]

    if args.llm_options:
        from app.services.llm_env import resolve_deepseek  # noqa: PLC0415
        cfg = resolve_deepseek()
        await refine_options(items, cfg["key"], cfg["base"], cfg["model"])

    kept, dropped = qa(items)
    print(f"硬质检通过 {len(kept)}，丢弃 {len(dropped)}")
    for row in dropped[:5]:
        print(f"  丢弃 {row['target']}: {row['reason']}")

    if args.explain and not args.no_explain:
        from app.services.llm_env import resolve_deepseek  # noqa: PLC0415
        cfg = resolve_deepseek()
        await explain_items(kept, cfg["key"], cfg["base"], cfg["model"])
    else:
        for item in kept:
            item["analysis"] = fallback_analysis(item)

    factory_path = out_dir / "items.jsonl"
    with factory_path.open("w", encoding="utf-8") as fh:
        for item in kept:
            fh.write(json.dumps(item, ensure_ascii=False) + "\n")
    print(f"产出 {factory_path}")

    if args.to_seed:
        seed_path = root / "shared/data/seeds/exam_questions.seed.jsonl"
        rows = to_seed_rows(kept, next_paper_id(seed_path))
        with seed_path.open("a", encoding="utf-8") as fh:
            for row in rows:
                fh.write(json.dumps(row, ensure_ascii=False) + "\n")
        print(f"入库 {len(rows)} 行 → {seed_path}")
        detail = {}
        for row in rows:
            detail[row["point_id"]] = detail.get(row["point_id"], 0) + 1
        for point, count in sorted(detail.items()):
            print(f"  {point}: +{count}")

    if kept:
        print("\n样例：")
        for item in kept[:3]:
            print(json.dumps({k: item[k] for k in ("stem", "options", "answer", "analysis")}, ensure_ascii=False))
    return 0


def main() -> None:
    parser = argparse.ArgumentParser(description="语料包试题工厂")
    parser.add_argument("--root", default="/opt/acquireenglish")
    parser.add_argument("--out", default="/opt/acquireenglish/tmp/exam_factory")
    parser.add_argument("--limit", type=int, default=200, help="本次最多产出的题数")
    parser.add_argument("--cefr", default="", help="限定难度，逗号分隔，如 A1,A2")
    parser.add_argument("--seed", type=int, default=20261217)
    parser.add_argument("--llm-options", action="store_true", help="用模型挑同词性干扰项（答案不变）")
    parser.add_argument("--explain", action="store_true", help="调用模型补中文解析")
    parser.add_argument("--no-explain", action="store_true")
    parser.add_argument("--to-seed", action="store_true", help="追加进生产题库种子文件")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if str(Path(args.root) / "services/api") not in sys.path:
        sys.path.insert(0, str(Path(args.root) / "services/api"))
    sys.exit(asyncio.run(main_async(args)))


if __name__ == "__main__":
    main()

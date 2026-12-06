"""方案 A 第一段：让 DeepTutor 批量写语法题（只产出「内容」，不产出结构）。

设计边界
--------
模型只负责「写什么句子 / 配什么干扰项 / 写什么解析」；
id、error_span 字符下标、tokens 序列、correct_option_ids 一律由
normalize_grammar_items.py 计算。所以这里的输出契约故意是「残缺」的。

用法
----
# 1) 只生成 prompt，人工看一遍，不花钱
python3 tools/gen_grammar_items_deeptutor.py \
    --pack services/api/data/grammar_level/pack.past_perfect.json \
    --count 12 --dry-run --out out/prompt.past_perfect.txt

# 2) 调 DeepTutor 生成（需要能连上 sidecar）
DEEPTUTOR_WS_URL=ws://100.115.252.55:8765/ws \
python3 tools/gen_grammar_items_deeptutor.py \
    --pack .../pack.past_perfect.json --count 12 --call \
    --out out/raw.past_perfect.json

# 3) 已在 ECS / 别处拿到 JSON，只做后处理
python3 tools/gen_grammar_items_deeptutor.py --pack ... --out out/raw.json --no-call

注意：--call 依赖 services/api 的 venv（要 websockets）。本机没有 venv 时
请把第 2 步放到 ECS 上跑，再把 raw.json 拉回本地做第 3 步。
"""
from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import sys
from pathlib import Path
from typing import Any

REPO = Path(__file__).resolve().parent.parent
API_DIR = REPO / "services" / "api"

TYPE_HINTS = {
    "choice": (
        '{"type":"choice","stem":"选出正确的形式。","sentence":"含 ___ 空位的完整句子",'
        '"options":["正确项","干扰项1","干扰项2","干扰项3"],"answer":"正确项原文",'
        '"explanation":"一句话讲规则"}'
    ),
    "fill_blank": (
        '{"type":"fill_blank","stem":"用括号里的词的正确形式填空。",'
        '"template":"含 ___ 的句子","answers":["空1答案","空2答案"],"cue":"(finish)",'
        '"explanation":"一句话讲规则"}'
    ),
    "error_fix": (
        '{"type":"error_fix","stem":"句中有一处错误，改正它。","sentence":"含错的句子",'
        '"wrong":"句子里原样出现的那段错词","correct":"正确写法",'
        '"explanation":"一句话讲错因"}'
    ),
    "sentence_build": (
        '{"type":"sentence_build","zh":"这句中文的意思。","answer":"完整正确英文句",'
        '"distractors":["1到2个干扰词"],"explanation":"一句话讲规则"}'
    ),
    "transform": (
        '{"type":"transform","stem":"按要求改写句子。","source":"原句",'
        '"instruction":"改为否定句","answers":["改写后答案"],"explanation":"一句话讲规则"}'
    ),
    "translate": (
        '{"type":"translate","zh":"要翻译的中文","answers":["参考译文"],'
        '"required_tokens":["必须出现的结构"],"forbid_tokens":["必须避免的偷懒说法"],'
        '"explanation":"一句话讲规则"}'
    ),
}

RULES = """你是 K12 英语教研，为「{title}」（{code} / CEFR {cefr} / {grade}）出填空题。

语法点一句话：{summary}

讲解要点（正文只作参考，不要照抄）：
{cards}

硬性要求：
1. 只考这一个语法点，句子长度 {min_words}-{max_words} 词，词汇不超纲（CEFR {cefr}）。
2. 题干 stem、解析 explanation 用中文；句子本身必须是自然的英文，不要中式英语。
3. 干扰项必须是「学生真会犯的错」，不要凑数的无意义形式。
4. 同一个句型不要重复出，考点要覆盖：陈述句、否定句、疑问句至少各一条。
5. 不要输出任何 id、error_span、tokens、correct_option_ids、payload 字段。
6. 只输出一个 JSON 数组，不要解释文字，不要 markdown 代码块以外的内容。

输出对象形状（按 type 区分，字段名必须完全一致）：
{hints}

参考风格（同一语法点已有的题，只学难度和语气，不要改写它们）：
{fewshot}
"""


def load_pack(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def pick_point(pack: dict[str, Any], point_id: str | None) -> dict[str, Any]:
    points = pack.get("points") or []
    if not points:
        raise SystemExit("包里没有 points")
    if point_id:
        for p in points:
            if p["id"] == point_id:
                return p
        raise SystemExit(f"找不到语法点 {point_id}")
    return points[0]


def _cards(point: dict[str, Any]) -> str:
    out = []
    for card in point.get("teach_cards") or []:
        title = card.get("title", "")
        body = re.sub(r"<[^>]+>", "", card.get("body_md", ""))
        body = re.sub(r"\s+", " ", body).strip()
        out.append(f"- {title}：{body[:180]}")
    return "\n".join(out) or "- （无讲解卡）"


def _fewshot(pack: dict[str, Any], types: list[str], per_type: int = 1) -> str:
    """按题型取已有题，裁成「模型看得懂的最小形状」，去掉内部 id。"""
    examples: list[str] = []
    for t in types:
        taken = 0
        for it in pack.get("items", []):
            if it.get("type") != t or taken >= per_type:
                continue
            examples.append(_slim_item(it))
            taken += 1
    return "\n".join(examples) or "（无）"


def _slim_item(item: dict[str, Any]) -> str:
    """把成品题反推成同样的「残缺」形状，作为 few-shot；不暴露 id/span。"""
    p = item.get("payload", {})
    t = item.get("type")
    base: dict[str, Any] = {"type": t, "stem": item.get("stem", ""),
                            "explanation": item.get("explanation", "")}
    if t == "choice":
        base.update(sentence=p.get("sentence", ""),
                    options=[o["text"] for o in p.get("options", [])],
                    answer=_option_text(p))
    elif t == "fill_blank":
        tpl = re.sub(r"\{\{b\d+\}\}", "___", p.get("template", ""))
        base.update(template=tpl,
                    answers=[b.get("answer", "") for b in p.get("blanks", [])],
                    cue=p.get("blanks", [{}])[0].get("cue", ""))
    elif t == "error_fix":
        sent = p.get("sentence", "")
        span = p.get("error_span") or [0, 0]
        base.update(sentence=sent, wrong=sent[span[0]:span[1]],
                    correct=p.get("correct", ""))
    elif t == "sentence_build":
        base.update(zh=p.get("zh", ""), answer=_join_tokens(p))
    elif t == "transform":
        base.update(source=p.get("source", ""), instruction=p.get("instruction", ""),
                    answers=p.get("answers", []))
    elif t == "translate":
        base.update(zh=p.get("zh", ""), answers=p.get("answers", []),
                    required_tokens=p.get("required_tokens", []),
                    forbid_tokens=p.get("forbid_tokens", []))
    return json.dumps(base, ensure_ascii=False)


def _option_text(p: dict[str, Any]) -> str:
    ids = p.get("correct_option_ids") or []
    for o in p.get("options", []):
        if o.get("id") in ids:
            return o.get("text", "")
    return ""


def _join_tokens(p: dict[str, Any]) -> str:
    toks = {t["id"]: t["text"] for t in p.get("tokens", [])}
    ans = (p.get("answers") or [[]])[0]
    return " ".join(toks.get(i, i) for i in ans)


def build_prompt(pack: dict[str, Any], point: dict[str, Any], types: list[str],
                 count: int, min_words: int, max_words: int) -> str:
    per = max(1, count // len(types))
    extra = count - per * len(types)
    hints = "\n".join(f"- {t}（约 {per + (1 if i < extra else 0)} 条）：{TYPE_HINTS[t]}"
                      for i, t in enumerate(types))
    return RULES.format(
        title=point.get("title", ""),
        code=point.get("code", ""),
        cefr=point.get("cefr", ""),
        grade=point.get("grade", ""),
        summary=point.get("summary", ""),
        cards=_cards(point),
        min_words=min_words,
        max_words=max_words,
        hints=hints,
        fewshot=_fewshot(pack, types),
    )


def parse_json_array(text: str) -> list[dict[str, Any]]:
    text = text.strip()
    fence = re.search(r"```(?:json)?\s*([\s\S]*?)```", text, re.IGNORECASE)
    if fence:
        text = fence.group(1).strip()
    start, end = text.find("["), text.rfind("]")
    if start >= 0 and end > start:
        text = text[start:end + 1]
    data = json.loads(text)
    if isinstance(data, dict):
        data = data.get("items") or data.get("questions") or []
    if not isinstance(data, list):
        raise SystemExit("模型返回的不是 JSON 数组")
    return [x for x in data if isinstance(x, dict)]


async def _call(url: str, prompt: str) -> str:
    sys.path.insert(0, str(API_DIR))
    from app.services import deeptutor  # noqa: WPS433

    turn = await deeptutor.ask_questions_turn(url, prompt=prompt)
    return turn.text


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pack", required=True, help="同一语法点的成品包，用于取讲解卡和 few-shot")
    ap.add_argument("--point-id", default="")
    ap.add_argument("--types", default="choice,fill_blank,error_fix,sentence_build,transform,translate")
    ap.add_argument("--count", type=int, default=12)
    ap.add_argument("--min-words", type=int, default=6)
    ap.add_argument("--max-words", type=int, default=18)
    ap.add_argument("--out", required=True)
    ap.add_argument("--url", default=os.getenv("DEEPTUTOR_WS_URL", ""))
    ap.add_argument("--dry-run", action="store_true", help="只写 prompt 到 --out，不调用")
    ap.add_argument("--no-call", action="store_true", help="已有 raw.json，只重写 prompt 说明")
    args = ap.parse_args()

    types = [t.strip() for t in args.types.split(",") if t.strip()]
    unknown = [t for t in types if t not in TYPE_HINTS]
    if unknown:
        raise SystemExit(f"未知题型：{unknown}")

    pack = load_pack(Path(args.pack))
    point = pick_point(pack, args.point_id or None)
    prompt = build_prompt(pack, point, types, args.count, args.min_words, args.max_words)

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    if args.dry_run or args.no_call:
        out.write_text(prompt, encoding="utf-8")
        print(f"prompt 已写入 {out}（{len(prompt)} 字符）。确认后再加 --call 生成。")
        return

    if not args.url:
        raise SystemExit("没有 DEEPTUTOR_WS_URL，无法调用。先 --dry-run 出 prompt，"
                         "或把 prompt 拿到 ECS 上跑。")
    raw = asyncio.run(_call(args.url, prompt))
    items = parse_json_array(raw)
    out.write_text(json.dumps(items, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"模型返回 {len(items)} 条，已写入 {out}。下一步跑 normalize_grammar_items.py。")


if __name__ == "__main__":
    main()

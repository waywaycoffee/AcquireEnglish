"""语法关卡包校验器：schema + 引用闭合 + 内容体检。

用法：
    python3 validate_grammar_pack.py pack.tense.pilot.json
    python3 validate_grammar_pack.py pack.all.skeleton.json --strict
    python3 validate_grammar_pack.py                # 校验本目录所有 pack*.json

退出码 1 表示有 error（--strict 下 warning 也算 error），供 CI 直接用。
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import jsonschema

HERE = Path(__file__).resolve().parent


def _locate(name: str) -> Path:
    """同时兼容两种落地：kit 内（integration/tools）和仓库内（tools/）。"""
    for cand in (
        HERE.parent / name,                                        # kit 根
        HERE.parent / "services" / "api" / "app" / "grammar_level" / name,
        HERE.parent.parent / name,                                 # 仓库根上两级
    ):
        if cand.exists():
            return cand
    raise SystemExit(f"找不到 {name}，请先执行 install_into_repo.sh")


ENGINE_DIR = _locate("engine.py").parent
sys.path.insert(0, str(ENGINE_DIR))

from engine import validate_refs  # noqa: E402

REQUIRED_PAYLOAD = {
    "choice": {"options", "correct_option_ids"},
    "fill_blank": {"template", "blanks"},
    "sentence_build": {"tokens", "answers"},
    "error_fix": {"sentence", "error_span", "correct"},
    "transform": {"source", "instruction", "answers"},
    "translate": {"zh", "answers", "required_tokens"},
}


def _load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def check_pack(path: Path, strict: bool = False) -> tuple[list[str], list[str]]:
    errs: list[str] = []
    warns: list[str] = []
    try:
        pack = _load(path)
    except json.JSONDecodeError as exc:
        return [f"JSON 解析失败：{exc}"], []

    schema = _load(_locate("grammar.schema.json"))
    validator = jsonschema.Draft202012Validator(schema)
    for e in sorted(validator.iter_errors(pack), key=lambda x: list(x.path)):
        errs.append(f"schema: {list(e.path)} {e.message}")

    # schema 不过就不继续做语义校验，避免满屏误报
    if errs:
        return errs, warns

    errs += validate_refs(pack)

    points = {p["id"]: p for p in pack["points"]}
    levels = {lv["id"]: lv for lv in pack["levels"]}
    items = {it["id"]: it for it in pack["items"]}

    for kind, ids in (("point", [p["id"] for p in pack["points"]]),
                      ("level", [lv["id"] for lv in pack["levels"]]),
                      ("item", [it["id"] for it in pack["items"]])):
        dup = {x for x in ids if ids.count(x) > 1}
        if dup:
            errs.append(f"{kind} id 重复：{sorted(dup)}")

    for it in pack["items"]:
        need = REQUIRED_PAYLOAD.get(it["type"], set())
        missing = need - set(it.get("payload", {}))
        if missing:
            errs.append(f"item {it['id']} ({it['type']}) 缺 payload 字段：{sorted(missing)}")
        if it["type"] in ("transform", "translate", "sentence_build") and not it["payload"].get("answers"):
            errs.append(f"item {it['id']} 没有参考答案")

    for lv in pack["levels"]:
        if lv["kind"] == "teach":
            if lv["item_ids"]:
                warns.append(f"level {lv['id']} 是讲解关却挂了 {len(lv['item_ids'])} 道题（不会被作答）")
            continue
        if not lv["item_ids"]:
            msg = f"level {lv['id']} ({lv['kind']}) 题位为空"
            (errs if strict else warns).append(msg)
        for iid in lv["item_ids"]:
            it = items.get(iid)
            if it and it["point_id"] != lv["point_id"]:
                errs.append(f"item {iid} 属于 {it['point_id']}，却挂在 {lv['point_id']} 的关卡 {lv['id']}")

    for p in pack["points"]:
        if not p.get("teach_cards"):
            warns.append(f"point {p['id']} 没有讲解卡")
        if not any(levels[lid]["kind"] == "boss" for lid in p["level_ids"]):
            warns.append(f"point {p['id']} 没有 boss 关")

    # 前置环检测：有环会让整条路径永远锁死
    prereq = {p["id"]: set(p.get("prerequisites") or []) for p in pack["points"]}
    visiting, done = set(), set()

    def dfs(n: str) -> bool:
        if n in done:
            return True
        if n in visiting:
            return False
        visiting.add(n)
        for m in prereq.get(n, set()):
            if m in prereq and not dfs(m):
                return False
        visiting.discard(n)
        done.add(n)
        return True

    for pid in prereq:
        if not dfs(pid):
            errs.append(f"前置关系存在环，涉及 {pid}")
            break

    return errs, warns


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("packs", nargs="*", help="pack 文件；缺省校验 KIT 下 pack*.json")
    ap.add_argument("--strict", action="store_true", help="空题位/缺讲解卡也算失败")
    args = ap.parse_args()

    paths = [Path(p) for p in args.packs] or sorted(HERE.parent.glob("pack*.json"))
    total_err = 0
    for path in paths:
        errs, warns = check_pack(path, strict=args.strict)
        total_err += len(errs) + (len(warns) if args.strict else 0)
        status = "FAIL" if errs or (args.strict and warns) else "OK"
        print(f"[{status}] {path.name}  error={len(errs)} warning={len(warns)}")
        for w in warns:
            print(f"  warn  {w}")
        for e in errs:
            print(f"  error {e}")
    raise SystemExit(1 if total_err else 0)


if __name__ == "__main__":
    main()

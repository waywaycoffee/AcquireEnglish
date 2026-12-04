"""语法闯关引擎：纯函数，只负责「星级判定 + 解锁判定 + 下一关推荐」。

判题（对错）由各题型 grader 负责，这里只消费 item_results 的布尔结果。
这样引擎可以同时被 FastAPI 和前端复用，不绑定任何一种题型实现。

用法：
    python engine.py --pack pack.sample.json
"""
from __future__ import annotations

import argparse
import json
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable

LOCKED, AVAILABLE, IN_PROGRESS, PASSED, MASTERED = (
    "locked",
    "available",
    "in_progress",
    "passed",
    "mastered",
)


@dataclass
class ItemResult:
    item_id: str
    correct: bool


@dataclass
class Attempt:
    level_id: str
    results: list[ItemResult]
    hints_used: int = 0
    duration_s: int = 0

    @property
    def total(self) -> int:
        return len(self.results)

    @property
    def wrong(self) -> int:
        return sum(1 for r in self.results if not r.correct)

    @property
    def accuracy(self) -> float:
        return 1.0 if self.total == 0 else (self.total - self.wrong) / self.total


def _star_rules(pack: dict) -> dict[str, dict]:
    return pack["rules"]["stars"]


def _rule_hit(rule: dict, attempt: Attempt) -> bool:
    if "max_wrong" in rule and attempt.wrong > rule["max_wrong"]:
        return False
    if "min_accuracy" in rule and attempt.accuracy < rule["min_accuracy"]:
        return False
    if "max_hints" in rule and attempt.hints_used > rule["max_hints"]:
        return False
    return True


def grade(pack: dict, attempt: Attempt) -> dict[str, Any]:
    """返回 {stars, passed, accuracy, wrong, total}。星级从 3 往 1 依次匹配。"""
    level = next(lv for lv in pack["levels"] if lv["id"] == attempt.level_id)
    pass_rule = level.get("pass_override") or pack["rules"]["pass"]

    stars = 0
    for level_name, key in ((3, "three"), (2, "two"), (1, "one")):
        if _rule_hit(_star_rules(pack)[key], attempt):
            stars = level_name
            break

    passed = (
        attempt.accuracy >= pass_rule["min_accuracy"]
        and attempt.wrong <= pass_rule["max_wrong"]
    )
    # 未通过则该次成绩不记星
    return {
        "stars": stars if passed else 0,
        "passed": passed,
        "accuracy": round(attempt.accuracy, 4),
        "wrong": attempt.wrong,
        "total": attempt.total,
    }


def _levels_of_point(pack: dict, point_id: str) -> list[dict]:
    return sorted(
        (lv for lv in pack["levels"] if lv["point_id"] == point_id),
        key=lambda lv: lv["order"],
    )


def _point(pack: dict, point_id: str) -> dict:
    return next(p for p in pack["points"] if p["id"] == point_id)


def _best(progress: dict, level_id: str) -> int:
    return int(progress.get("levels", {}).get(level_id, {}).get("best_stars", 0))


def _entry(progress: dict, level_id: str) -> dict:
    return progress.get("levels", {}).get(level_id, {})


def _level_passed(pack: dict, progress: dict, level_id: str) -> bool:
    """关卡是否算「通过」：讲解关看 viewed，其余看 best_stars>=1。"""
    level = next(lv for lv in pack["levels"] if lv["id"] == level_id)
    if level["kind"] == "teach":
        return bool(_entry(progress, level_id).get("viewed"))
    return _best(progress, level_id) >= 1


def _point_mastered(pack: dict, progress: dict, point_id: str) -> bool:
    levels = _levels_of_point(pack, point_id)
    boss = next((lv for lv in levels if lv["kind"] == "boss"), None)
    if boss is None:
        return all(_best(progress, lv["id"]) >= 1 for lv in levels)
    return _best(progress, boss["id"]) >= 1


def mastery_to_stars(mastery: float) -> int:
    """把现有 grammar_mastery_store 的 0–1 连续分迁移成 1–3 星，历史数据不丢。

    0.6 是现有商店「点亮」阈值，所以 >=0.6 至少一星；0.8 对应二星；满分才三星。
    """
    if mastery >= 1.0:
        return 3
    if mastery >= 0.8:
        return 2
    if mastery >= 0.6:
        return 1
    return 0


def level_state(pack: dict, progress: dict, level_id: str) -> str:
    level = next(lv for lv in pack["levels"] if lv["id"] == level_id)
    stars = _best(progress, level_id)

    if level["kind"] == "teach":
        if _entry(progress, level_id).get("viewed"):
            return PASSED
        return AVAILABLE if _level_unlocked(pack, progress, level) else LOCKED

    if stars >= 3:
        return MASTERED
    if stars >= 1:
        return PASSED
    if _entry(progress, level_id).get("attempted"):
        return IN_PROGRESS

    return AVAILABLE if _level_unlocked(pack, progress, level) else LOCKED


def _level_unlocked(pack: dict, progress: dict, level: dict) -> bool:
    rules = pack["rules"]["unlock"]

    if rules["point"]["require_prerequisites_mastered"]:
        for pid in _point(pack, level["point_id"])["prerequisites"]:
            if not _point_mastered(pack, progress, pid):
                return False

    if level["kind"] == "boss":
        peers = [lv for lv in _levels_of_point(pack, level["point_id"]) if lv["kind"] in ("drill", "apply")]
        if not peers:
            return True
        got = [_best(progress, lv["id"]) for lv in peers]
        return all(g >= rules["boss"]["min_stars_each"] for g in got) and (
            sum(got) / len(got)
        ) >= rules["boss"]["min_avg_stars"]

    explicit = level.get("unlock_requires")
    if explicit:
        return all(_level_passed(pack, progress, i) and _best(progress, i) >= explicit.get("min_stars", 1)
                   for i in explicit["level_ids"])

    siblings = _levels_of_point(pack, level["point_id"])
    idx = next(i for i, lv in enumerate(siblings) if lv["id"] == level["id"])
    if idx == 0:
        return True
    return _level_passed(pack, progress, siblings[idx - 1]["id"])


def point_state(pack: dict, progress: dict, point_id: str) -> str:
    levels = _levels_of_point(pack, point_id)
    states = [level_state(pack, progress, lv["id"]) for lv in levels]
    # 讲解关永远到不了 MASTERED（它靠 viewed 判定），点通关要把 PASSED 也算满足，
    # 否则讲完所有课、boss 也三星了，点状态还停在 passed。
    def satisfied(lv: dict, s: str) -> bool:
        return s == MASTERED or (lv["kind"] == "teach" and s == PASSED)

    if all(satisfied(lv, s) for lv, s in zip(levels, states)):
        return MASTERED
    if any(s in (AVAILABLE, IN_PROGRESS) for s in states):
        return AVAILABLE if not any(s == IN_PROGRESS for s in states) else IN_PROGRESS
    if any(s in (PASSED, MASTERED) for s in states):
        return PASSED
    return LOCKED


def next_level(pack: dict, progress: dict) -> dict | None:
    """推荐下一关：按 unit 顺序 → point → level order 找第一个可打/未打完的关。"""
    ordered: list[str] = []
    for unit in sorted(pack.get("units", []), key=lambda u: u["order"]):
        ordered += [pid for pid in unit.get("point_ids", []) if pid not in ordered]
    ordered += [p["id"] for p in pack["points"] if p["id"] not in ordered]

    for pid in ordered:
        for lv in _levels_of_point(pack, pid):
            if level_state(pack, progress, lv["id"]) in (AVAILABLE, IN_PROGRESS):
                return lv
    return None


def build_path(pack: dict, progress: dict) -> list[dict]:
    """给前端路径图用：单位 → 语法点 → 关卡，带状态与星级。"""
    out = []
    for unit in sorted(pack.get("units", []), key=lambda u: u["order"]):
        points = []
        for pid in unit.get("point_ids", []):
            p = _point(pack, pid)
            levels = [
                {
                    "id": lv["id"],
                    "kind": lv["kind"],
                    "title": lv["title"],
                    "state": level_state(pack, progress, lv["id"]),
                    "best_stars": _best(progress, lv["id"]),
                }
                for lv in _levels_of_point(pack, pid)
            ]
            points.append(
                {"id": p["id"], "title": p["title"], "state": point_state(pack, progress, p["id"]), "levels": levels}
            )
        out.append({"id": unit["id"], "title": unit["title"], "points": points})
    return out


def validate_refs(pack: dict) -> list[str]:
    """结构之外的一致性校验：引用必须闭合、level_ids 与 levels 双向一致。"""
    errs: list[str] = []
    point_ids = {p["id"] for p in pack["points"]}
    level_ids = {lv["id"] for lv in pack["levels"]}
    item_ids = {it["id"] for it in pack["items"]}

    for p in pack["points"]:
        for lid in p["level_ids"]:
            if lid not in level_ids:
                errs.append(f"point {p['id']} 引用了不存在的 level {lid}")
        for pre in p["prerequisites"]:
            if pre not in point_ids:
                errs.append(f"point {p['id']} 的前置点不存在 {pre}")
    for lv in pack["levels"]:
        if lv["point_id"] not in point_ids:
            errs.append(f"level {lv['id']} 的 point_id 不存在")
        if lv["id"] not in _point(pack, lv["point_id"])["level_ids"]:
            errs.append(f"level {lv['id']} 未登记在 point.level_ids")
        for iid in lv["item_ids"]:
            if iid not in item_ids:
                errs.append(f"level {lv['id']} 引用了不存在的 item {iid}")
        for req in lv.get("unlock_requires", {}).get("level_ids", []):
            if req not in level_ids:
                errs.append(f"level {lv['id']} unlock 依赖不存在的 level {req}")
    for it in pack["items"]:
        if it["point_id"] not in point_ids:
            errs.append(f"item {it['id']} 的 point_id 不存在")
    return errs


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pack", default="pack.sample.json")
    args = ap.parse_args()
    pack = json.loads(Path(args.pack).read_text(encoding="utf-8"))

    errs = validate_refs(pack)
    print("引用校验:", "通过" if not errs else errs)

    progress: dict = {"levels": {}}
    print("\n初始路径：")
    for unit in build_path(pack, progress):
        print(f"- {unit['title']}")
        for pt in unit["points"]:
            print(f"    {pt['title']} [{pt['state']}]")
            for lv in pt["levels"]:
                print(f"      [{lv['id']}] {lv['title']}: {lv['state']}")

    print("\n模拟第一关全对：")
    res = grade(pack, Attempt("L-3SG-2", [ItemResult(i, True) for i in ("it-3sg-01", "it-3sg-02", "it-3sg-03")]))
    print(res)
    progress["levels"]["L-3SG-2"] = {"best_stars": res["stars"]}
    print("L-3SG-3 状态 →", level_state(pack, progress, "L-3SG-3"))
    print("下一关 →", (next_level(pack, progress) or {}).get("id"))


if __name__ == "__main__":
    main()

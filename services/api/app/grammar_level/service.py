"""业务层：把 pack、engine、store、grading 拼成接口需要的形状。

一个 GrammarService 实例持有 pack 路径与 store；pack 变了（教研改题）按 mtime 自动热加载，
不用重启 API。所有接口对 user_id 只做字符串隔离，鉴权交给上游 deps。
"""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from . import engine
from .grading import grade_item
from .lint import lint_sentence
from .store import ProgressStore


class PackError(Exception):
    """pack 缺失或结构非法，启动时应直接暴露。"""


class GrammarService:
    def __init__(self, pack_path: str | Path, db_path: str | Path) -> None:
        self.pack_path = Path(pack_path)
        if not self.pack_path.exists():
            raise PackError(f"pack 不存在：{self.pack_path}")
        self._pack: dict | None = None
        self._mtime: float = -1
        self.store = ProgressStore(db_path)
        self.pack  # 启动即校验一次，坏数据早失败

    # ---------- 基础 ----------

    @property
    def pack(self) -> dict[str, Any]:
        mtime = self.pack_path.stat().st_mtime
        if self._pack is None or mtime != self._mtime:
            pack = json.loads(self.pack_path.read_text(encoding="utf-8"))
            errs = engine.validate_refs(pack)
            if errs:
                raise PackError("pack 引用不闭合：" + "；".join(errs[:5]))
            self._pack, self._mtime = pack, mtime
        return self._pack

    def _point(self, point_id: str) -> dict:
        return next(p for p in self.pack["points"] if p["id"] == point_id)

    def _level(self, level_id: str) -> dict:
        try:
            return next(lv for lv in self.pack["levels"] if lv["id"] == level_id)
        except StopIteration:
            raise KeyError(f"level 不存在：{level_id}") from None

    def _item(self, item_id: str) -> dict:
        return next(it for it in self.pack["items"] if it["id"] == item_id)

    # ---------- 读接口 ----------

    def path(self, user_id: str) -> dict[str, Any]:
        progress = self.store.progress(user_id)
        units = engine.build_path(self.pack, progress)
        for unit in units:
            for pt in unit["points"]:
                src = self._point(pt["id"])
                pt.update(
                    summary=src.get("summary", ""),
                    stage=src.get("stage"),
                    cefr=src.get("cefr"),
                    grade=src.get("grade"),
                    is_exam_key=bool(src.get("is_exam_key")),
                    stars=sum(lv["best_stars"] for lv in pt["levels"]),
                    max_stars=3 * sum(1 for lv in pt["levels"] if lv["kind"] != "teach"),
                    teach_cards=len(src.get("teach_cards") or []),
                )
                # 锁定点的讲解卡不必下发，省流量
        nxt = engine.next_level(self.pack, progress)
        return {
            "pack": self.pack.get("meta", {}),
            "next_level_id": nxt["id"] if nxt else None,
            "units": units,
        }

    def level_detail(self, user_id: str, level_id: str) -> dict[str, Any]:
        level = self._level(level_id)
        point = self._point(level["point_id"])
        progress = self.store.progress(user_id)
        items = [self._item(i) for i in level["item_ids"]]
        entry = progress["levels"].get(level_id, {})
        # 「下一关」优先给同一个点里的下一关；到 boss 了再交给全局推荐，
        # 否则从后段点进来会跳回路径最前面那一关。
        siblings = sorted(
            (lv for lv in self.pack["levels"] if lv["point_id"] == point["id"]),
            key=lambda lv: lv["order"],
        )
        order = [lv["id"] for lv in siblings]
        idx = order.index(level_id) if level_id in order else -1
        if 0 <= idx < len(siblings) - 1:
            nxt = siblings[idx + 1]
        else:
            nxt = engine.next_level(self.pack, progress)
        return {
            "level": level,
            "point": {
                "id": point["id"],
                "title": point["title"],
                "summary": point.get("summary", ""),
                "grade": point.get("grade"),
                "cefr": point.get("cefr"),
                "stage": point.get("stage"),
                "teach_cards": point.get("teach_cards", []),
                "prerequisites": point.get("prerequisites", []),
            },
            "items": items,
            "state": engine.level_state(self.pack, progress, level_id),
            "progress": {
                "best_stars": int(entry.get("best_stars", 0)),
                "attempted": bool(entry.get("attempted")),
                "viewed": bool(entry.get("viewed")),
            },
            "next_level_id": nxt["id"] if nxt else None,
        }

    def mastery(self, user_id: str) -> dict[str, Any]:
        progress = self.store.progress(user_id)
        points = []
        for p in self.pack["points"]:
            levels = [lv for lv in self.pack["levels"] if lv["point_id"] == p["id"]]
            scored = [lv for lv in levels if lv["kind"] != "teach"]
            stars = sum(int(progress["levels"].get(lv["id"], {}).get("best_stars", 0)) for lv in scored)
            mx = 3 * len(scored)
            points.append(
                {
                    "point_id": p["id"],
                    "title": p["title"],
                    "stars": stars,
                    "max_stars": mx,
                    "percent": round(stars / mx, 3) if mx else 0.0,
                    "state": engine.point_state(self.pack, progress, p["id"]),
                }
            )
        return {"points": points, "total_stars": sum(p["stars"] for p in points),
                "max_stars": sum(p["max_stars"] for p in points)}

    def review(self, user_id: str, limit: int = 10) -> dict[str, Any]:
        due = self.store.due_review(user_id, limit)
        out = []
        for d in due:
            it = self._item(d["item_id"])
            lv = next(lv for lv in self.pack["levels"] if d["item_id"] in lv["item_ids"])
            out.append(
                {
                    "item": it,
                    "point_id": d["point_id"],
                    "point_title": self._point(lv["point_id"])["title"],
                    "level_id": lv["id"],
                    "level_title": lv["title"],
                    "wrong_count": d["wrong_count"],
                    "due_on": d["due_on"],
                }
            )
        return {"items": out, "count": len(out)}

    # ---------- 写接口 ----------

    def _next_after(self, level_id: str, progress: dict) -> dict | None:
        level = self._level(level_id)
        siblings = sorted(
            (lv for lv in self.pack["levels"] if lv["point_id"] == level["point_id"]),
            key=lambda lv: lv["order"],
        )
        index = next(i for i, lv in enumerate(siblings) if lv["id"] == level_id)
        if index + 1 < len(siblings):
            candidate = siblings[index + 1]
            if engine.level_state(self.pack, progress, candidate["id"]) != engine.LOCKED:
                return candidate
        return engine.next_level(self.pack, progress)

    def mark_viewed(self, user_id: str, level_id: str) -> dict[str, Any]:
        level = self._level(level_id)
        if level["kind"] != "teach":
            raise ValueError("只有讲解关可以标记 viewed")
        progress = self.store.progress(user_id)
        if engine.level_state(self.pack, progress, level_id) == engine.LOCKED:
            raise PermissionError("请先完成前面的关卡")
        self.store.mark_viewed(user_id, level_id)
        progress = self.store.progress(user_id)
        return {"level_id": level_id, "state": engine.level_state(self.pack, progress, level_id),
                "next_level_id": (self._next_after(level_id, progress) or {}).get("id")}

    def _student_text(self, item: dict, response) -> str:
        """把作答还原成一句可 lint 的英文；拿不到就返回空串。"""
        if isinstance(response, str):
            return response
        if isinstance(response, dict):
            replacement = response.get("replacement")
            span = response.get("span")
            sentence = item.get("payload", {}).get("sentence", "")
            if replacement and span and len(span) == 2:
                return sentence[: int(span[0])] + str(replacement) + sentence[int(span[1]):]
            return str(replacement or "")
        return ""

    def submit(
        self,
        user_id: str,
        level_id: str,
        responses: dict[str, Any],
        *,
        hints_used: int = 0,
        duration_s: int = 0,
    ) -> dict[str, Any]:
        level = self._level(level_id)
        if level["kind"] == "teach":
            raise ValueError("讲解关请调用 /viewed，不参与判分")
        if not level["item_ids"]:
            raise LookupError("该关卡题位为空（draft），请先填题")

        progress = self.store.progress(user_id)
        if engine.level_state(self.pack, progress, level_id) == engine.LOCKED:
            raise PermissionError("请先完成前面的关卡")

        feedback = []
        results: list[engine.ItemResult] = []
        for item_id in level["item_ids"]:
            item = self._item(item_id)
            has_answer = item_id in responses and responses[item_id] not in (None, "", [], {})
            student_text = self._student_text(item, responses.get(item_id)) if has_answer else ""
            lints = []
            if student_text and item["type"] in ("translate", "transform", "error_fix"):
                lints = lint_sentence(student_text)["issues"]
            if has_answer:
                g = grade_item(item, responses[item_id], lints)
            else:
                g = {"correct": False, "score": 0.0, "answer": "", "reason": "未作答"}
            results.append(engine.ItemResult(item_id, bool(g["correct"])))
            feedback.append(
                {
                    "item_id": item_id,
                    "type": item["type"],
                    "correct": bool(g["correct"]),
                    "score": g.get("score", 0.0),
                    "reason": g.get("reason", ""),
                    "answer": g.get("answer", ""),
                    "explanation": item.get("explanation", ""),
                    "lints": lints,  # 句子级提示：错因/建议，不覆盖判分结论
                }
            )

        attempt = engine.Attempt(level_id, results, hints_used=hints_used, duration_s=duration_s)
        graded = engine.grade(self.pack, attempt)
        correct_ids = [r.item_id for r in results if r.correct]
        wrong_ids = [r.item_id for r in results if not r.correct]

        best = self.store.record(
            user_id,
            level_id,
            stars=graded["stars"],
            passed=graded["passed"],
            accuracy=graded["accuracy"],
            wrong=graded["wrong"],
            total=graded["total"],
            hints=hints_used,
            duration_s=duration_s,
            detail={"correct_item_ids": correct_ids, "wrong_item_ids": wrong_ids},
            intervals=(self.pack.get("rules", {}).get("review") or {}).get("wrong_item_intervals_days"),
            wrong_item_ids=wrong_ids,
            point_id=level["point_id"],
        )

        progress = self.store.progress(user_id)
        nxt = self._next_after(level_id, progress)
        return {
            "level_id": level_id,
            **graded,
            "best_stars": best,
            "state": engine.level_state(self.pack, progress, level_id),
            "point_state": engine.point_state(self.pack, progress, level["point_id"]),
            "feedback": feedback,
            "next_level_id": nxt["id"] if nxt else None,
        }

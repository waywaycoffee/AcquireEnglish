"""时态题包共用的脚手架。

五个时态（现在进行、一般将来、过去进行、过去完成、现在完成进行）结构完全一样：
1 点 / 5 关 / 28 题（teach 3 卡 + drill 8 + drill 8 + apply 6 + boss 6）。
各时态的 build_*.py 只负责写讲解卡和 28 道题，其余交给这里。
"""
from __future__ import annotations

import json
import re
from pathlib import Path

RULES = {
    "pass": {"min_accuracy": 0.6, "max_wrong": 3},
    "stars": {
        "three": {"max_wrong": 0, "max_hints": 0},
        "two": {"min_accuracy": 0.8},
        "one": {"min_accuracy": 0.6},
    },
    "unlock": {
        "level": "sequential",
        "boss": {"min_stars_each": 1, "min_avg_stars": 2.0},
        "point": {"require_prerequisites_mastered": True},
    },
    "review": {"wrong_item_intervals_days": [1, 3, 7, 14], "max_items_per_review_session": 10},
}


def span(iid: str, sentence: str, wrong: str) -> list[int]:
    left = r"(?<![A-Za-z])" if wrong[0].isalpha() else ""
    right = r"(?![A-Za-z])" if wrong[-1].isalpha() else ""
    found = list(re.finditer(left + re.escape(wrong) + right, sentence))
    assert len(found) == 1, f"{iid}: 片段命中 {len(found)} 次：{wrong}"
    return [found[0].start(), found[0].end()]


class Builder:
    """把 point_id 绑进六个题型工厂，避免每个脚本重复写 payload。"""

    def __init__(self, point_id: str, error_kind: str):
        self.point_id = point_id
        self.ek = error_kind

    def _base(self, iid, typ, difficulty, stem, payload, explanation, tag):
        return {
            "id": iid, "point_id": self.point_id, "type": typ,
            "difficulty": difficulty, "stem": stem, "payload": payload,
            "explanation": explanation, "tags": [self.ek, tag],
        }

    def choice(self, iid, stem, sentence, options, correct, explanation, difficulty, tag):
        return self._base(
            iid, "choice", difficulty, stem,
            {"sentence": sentence,
             "options": [{"id": a, "text": b} for a, b in options],
             "correct_option_ids": correct},
            explanation, tag)

    def fill(self, iid, stem, template, answer, cue, explanation, difficulty, tag):
        return self._base(
            iid, "fill_blank", difficulty, stem,
            {"template": template, "blanks": [{"id": "b1", "answer": answer, "cue": cue}]},
            explanation, tag)

    def error_fix(self, iid, stem, sentence, wrong, correct, explanation, difficulty, tag):
        return self._base(
            iid, "error_fix", difficulty, stem,
            {"sentence": sentence, "error_span": span(iid, sentence, wrong),
             "correct": correct},
            explanation, tag)

    def build(self, iid, stem, pairs, answer_ids, zh, explanation, difficulty, tag):
        return self._base(
            iid, "sentence_build", difficulty, stem,
            {"tokens": [{"id": a, "text": b} for a, b in pairs],
             "answers": [answer_ids], "zh": zh},
            explanation, tag)

    def transform(self, iid, stem, source, instruction, answers, explanation, difficulty, tag):
        return self._base(
            iid, "transform", difficulty, stem,
            {"source": source, "instruction": instruction, "answers": answers},
            explanation, tag)

    def translate(self, iid, stem, zh, answers, required, forbid, explanation, difficulty, tag):
        return self._base(
            iid, "translate", difficulty, stem,
            {"zh": zh, "answers": answers,
             "required_tokens": required, "forbid_tokens": forbid},
            explanation, tag)


def build_pack(*, point_id, code, title, stage, cefr, grade, category, summary,
               legacy_id, source_ref, cards, items, level_prefix, unit_title,
               pack_id, pack_title, edition, out: Path) -> dict:
    assert len(items) == 28, len(items)
    assert len({i["id"] for i in items}) == 28, "题目 id 重复"
    assert len(cards) == 3, "teach 卡必须是 3 张"

    lv_titles = [
        ("teach", 1, "规则讲解", []),
        ("drill", 2, items[0:8] and "基础选择"),
        ("drill", 3, "改错与拼句"),
        ("apply", 4, "句型转换"),
        ("boss", 5, "综合闯关"),
    ]
    ids = [i["id"] for i in items]
    groups = {
        f"{level_prefix}-1": ("teach", 1, "规则讲解", []),
        f"{level_prefix}-2": ("drill", 2, "基础选择", ids[0:8]),
        f"{level_prefix}-3": ("drill", 3, "改错与拼句", ids[8:16]),
        f"{level_prefix}-4": ("apply", 4, "句型转换", ids[16:22]),
        f"{level_prefix}-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    levels = []
    for lid, (kind, order, lv_title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": point_id, "order": order,
              "kind": kind, "title": lv_title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": [f"{level_prefix}-2", f"{level_prefix}-3", f"{level_prefix}-4"],
                "min_stars": 1,
            }
        levels.append(lv)

    point = {
        "id": point_id, "code": code, "title": title, "stage": stage,
        "cefr": cefr, "grade": grade, "category": category, "summary": summary,
        "prerequisites": [], "teach_cards": cards,
        "level_ids": [lv["id"] for lv in levels],
        "legacy_id": legacy_id, "source_ref": source_ref,
        "is_exam_key": True, "status": "live",
    }
    pack = {
        "version": "1.0",
        "meta": {"pack_id": pack_id, "title": pack_title, "edition": edition,
                 "author": "AcquireEnglish", "updated_at": "2026-12-04"},
        "rules": RULES,
        # 时态点都并进已有的 U-TENSE 单元，合并脚本会按 id 合并 point_ids
        "units": [{"id": "U-TENSE", "title": unit_title, "order": 2,
                   "point_ids": [point_id]}],
        "points": [point],
        "levels": levels,
        "items": items,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"written {out}")
    return pack

#!/usr/bin/env python3
"""生成森林守卫 30 关关卡配表骨架。

口径见 design/game-replica/GAME-DESIGN.md。
本脚本只生成可改的数值骨架，不含美术与文案；改参数后重跑即可。

用法：
    python3 tools/game-design/gen_stage_table.py
输出：
    design/game-replica/stage-table.json
"""

from __future__ import annotations

import json
from pathlib import Path

ZONES = [
    {"id": 1, "name": "初春森林", "theme": "mint_forest", "hpMul": 1.00, "unlock": []},
    {"id": 2, "name": "梅雨湿地", "theme": "rain_wetland", "hpMul": 1.50, "unlock": ["flyer"]},
    {"id": 3, "name": "霜雪原", "theme": "frost_field", "hpMul": 2.20, "unlock": ["shield"]},
    {"id": 4, "name": "余烬山谷", "theme": "ember_valley", "hpMul": 3.20, "unlock": ["split"]},
    {"id": 5, "name": "夜语密林", "theme": "night_grove", "hpMul": 4.60, "unlock": ["heal"]},
    {"id": 6, "name": "苔石城", "theme": "moss_citadel", "hpMul": 6.50, "unlock": ["summon"]},
]

# 每种敌人的基础属性与出场权重（按已解锁集合过滤）
ENEMIES = {
    "slime": {"hp": 100, "speed": 1.00, "weight": 5, "desc": "基础小怪，直线推进"},
    "flyer": {"hp": 70, "speed": 1.45, "weight": 3, "desc": "飞行，无视地面前段减速"},
    "shield": {"hp": 150, "speed": 0.80, "weight": 2, "desc": "护盾，需破盾伤害"},
    "split": {"hp": 110, "speed": 0.95, "weight": 2, "desc": "死亡分裂两只小型"},
    "heal": {"hp": 90, "speed": 0.90, "weight": 2, "desc": "为周围怪物回血"},
    "summon": {"hp": 120, "speed": 0.85, "weight": 2, "desc": "周期性召唤基础小怪"},
}

BOSS_BY_ZONE = {
    1: {"id": "boss_vine", "name": "藤蔓守卫", "hp": 1600, "skill": "藤蔓缠绕：短暂定身最前排伙伴"},
    2: {"id": "boss_toad", "name": "雨沼巨蟾", "hp": 2400, "skill": "暴雨：全场减速，需范围清杂"},
    3: {"id": "boss_frost", "name": "霜角牦", "hp": 3400, "skill": "冰甲：周期性护盾，需破盾"},
    4: {"id": "boss_ember", "name": "余烬蜥王", "hp": 4600, "skill": "熔岩喷发：地面灼烧，需护盾伙伴"},
    5: {"id": "boss_night", "name": "夜影枭", "hp": 6000, "skill": "暗影分身：分裂两只半血分身"},
    6: {"id": "boss_moss", "name": "苔石巨人", "hp": 7800, "skill": "苔石回生：缓慢自愈，需爆发窗口"},
}

# 每关波数：区末关 8 波，其余 5–6 波
def wave_count(zone_idx: int, stage_idx: int) -> int:
    if stage_idx == 5:
        return 8
    return 5 if stage_idx <= 2 else 6


def zone_pool(zone: dict, stage_idx: int) -> list[str]:
    """当前关可出场的敌人类型。新区第一关只出基础怪，逐关放开。"""
    pool = ["slime"]
    for i, eid in enumerate(zone["unlock"]):
        if stage_idx >= i + 2 or stage_idx == 5:
            pool.append(eid)
    return pool


def build_stage(stage_id: int, zone: dict, stage_idx: int) -> dict:
    pool = zone_pool(zone, stage_idx)
    # 小怪血量：区内 5 关逐关 +10%，跨区靠 hpMul 台阶；波内每波 +6%
    base_hp_mul = zone["hpMul"] * (1 + 0.10 * (stage_idx - 1))
    waves = []
    n = wave_count(zone_idx=zone["id"], stage_idx=stage_idx)
    for w in range(1, n + 1):
        is_boss_wave = w == n
        count = 3 + w * 2
        if is_boss_wave:
            count = 2 + (3 if stage_idx == 5 else 1)
        weights = [(e, ENEMIES[e]["weight"]) for e in pool]
        total = sum(x[1] for x in weights)
        enemies = []
        remaining = count
        for idx, (eid, wt) in enumerate(weights):
            if idx == len(weights) - 1:
                cnt = remaining
            else:
                cnt = max(1, round(count * wt / total))
                cnt = min(cnt, remaining - (len(weights) - 1 - idx))
            remaining -= cnt
            if cnt <= 0:
                continue
            e = ENEMIES[eid]
            enemies.append(
                {
                    "type": eid,
                    "count": cnt,
                    "hpMul": round(base_hp_mul * (1 + 0.06 * (w - 1)), 2),
                    "speedMul": round(1 + 0.02 * (w - 1), 2),
                }
            )
        wave = {
            "wave": w,
            "isBoss": False,
            "enemies": enemies,
            "reward": {"candy": 1 if not is_boss_wave else 2},
        }
        if is_boss_wave:
            zone_boss = stage_idx == 5
            boss = BOSS_BY_ZONE[zone["id"]]
            stage_boss_scale = 1 + 0.10 * (stage_idx - 1)
            wave["isBoss"] = True
            wave["boss"] = {
                "id": boss["id"] if zone_boss else f'elite_{zone["id"]}_{stage_idx}',
                "name": boss["name"] if zone_boss else f'{zone["name"]}精英',
                "hp": round(
                    (boss["hp"] if zone_boss else boss["hp"] * 0.45) * stage_boss_scale
                ),
                "skill": boss["skill"] if zone_boss else "精英：血量与攻速略高，无特殊机制",
                "questions": 6,
            }
            wave["reward"] = {"candy": 4 if zone_boss else 2}
        waves.append(wave)

    first_clear = {"candy": 6, "boxes": 2, "balls": 0}
    if stage_idx == 5:
        first_clear = {"candy": 8, "boxes": 4, "balls": 1}

    return {
        "id": stage_id,
        "zone": zone["id"],
        "zoneName": zone["name"],
        "indexInZone": stage_idx,
        "theme": zone["theme"],
        "enemyPool": pool,
        "waveCount": n,
        "waves": waves,
        "firstClear": first_clear,
        "repeatClear": {"candyCapPerDay": 20, "note": "重复通关只给糖，计入每日上限"},
    }


def main() -> None:
    stages = []
    sid = 1
    for zone in ZONES:
        for idx in range(1, 6):
            stages.append(build_stage(sid, zone, idx))
            sid += 1
    out = {
        "version": 1,
        "generatedBy": "tools/game-design/gen_stage_table.py",
        "doc": "design/game-replica/GAME-DESIGN.md",
        "totalStages": len(stages),
        "zones": ZONES,
        "enemies": ENEMIES,
        "stages": stages,
    }
    path = Path(__file__).resolve().parents[2] / "design" / "game-replica" / "stage-table.json"
    path.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"wrote {path} ({len(stages)} stages)")


if __name__ == "__main__":
    main()

"""视频栏目流水线体检：读 taxonomy / catalog / OSS 盘点，输出供给、水平、字幕与容量状态。

用途：
  - 每日定时跑一次，作为「自动化更新工作流」的观测层（对应 PRD §10 验收）
  - 上传前跑一次，硬断言不过就不发布新版清单

用法：
  python3 tools/video/video_pipeline_status.py
  python3 tools/video/video_pipeline_status.py --json
  python3 tools/video/video_pipeline_status.py --strict   # 断言失败返回非 0
"""

from __future__ import annotations

import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "services" / "api" / "data"

TAXONOMY = DATA / "video_taxonomy.json"
CATALOG = DATA / "video_classified_catalog.json"

# 供给门槛（PRD §10：一个兴趣频道上线前至少 20 条）
MIN_INTEREST_SUPPLY = 20
TARGET_INTEREST_SUPPLY = 30

# 推荐栏配比门槛：分层推荐（A1 新人必须有片）+ 系列接续（不能刷完就空）
MIN_LOOSE_PER_LEVEL = {"A1": 15, "A2": 60, "B1": 3}
# A0（零基础）自有素材目标，暂作待补项
A0_SUPPLY_FLOOR = 30
MIN_SERIES_FOR_HOOK = 5
# 规划用码率：540p ≈ 2.0 MB/min，720p ≈ 3.6 MB/min
MB_PER_MIN_540 = 2.0
DEFAULT_MINUTES = 17


def load(path: Path) -> dict:
    return json.loads(path.read_text("utf-8"))


def has_english_transcript(item: dict) -> bool:
    if str(item.get("subtitle_en_rel") or "").strip():
        return True
    return "en" in {str(t).lower() for t in (item.get("subtitle_langs") or [])}


def english_ready(item: dict) -> bool:
    """推荐位可用：内容是英语 + 有英文字幕。与 classified_video_catalog 同口径。

    中文字幕轨不算非英文——中英混排只放学习/课程位。
    """
    lang = str(item.get("content_language") or "").strip().lower()
    known_english = lang == "en" if lang else has_english_transcript(item)
    return known_english and has_english_transcript(item)


def catalog_ready(item: dict) -> bool:
    """可播判定：授权 cleared + 有播放入口（OSS 有 video_rel / 外链有 external_id）。

    演示片显式排除（demo_only / catalog_ready=false）。
    """
    if item.get("demo_only"):
        return False
    if str(item.get("license_status") or "") != "cleared":
        return False
    if str(item.get("source_type") or "oss") == "oss":
        if not item.get("video_rel"):
            return False
    elif not item.get("external_id"):
        return False
    flag = item.get("catalog_ready")
    if flag is None:
        return True
    return bool(flag)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()

    tax = load(TAXONOMY)
    cat = load(CATALOG)
    items = cat.get("items", [])

    topic_ids = [t["id"] for t in tax.get("topic_tags", [])]
    skill_ids = [t["id"] for t in tax.get("skill_tags", [])]

    ready = [x for x in items if catalog_ready(x)]
    series_items = [x for x in ready if x.get("series_id")]
    loose_items = [x for x in ready if not x.get("series_id") and not x.get("package_id")]

    # 兴趣供给：只看散片（series 不进兴趣视图）
    by_topic: dict[str, int] = defaultdict(int)
    for x in loose_items:
        for t in x.get("topic_tags") or []:
            by_topic[t] += 1

    by_level = Counter(x.get("level") or "unknown" for x in ready)
    loose_by_level = Counter(x.get("level") or "unknown" for x in loose_items)
    # 推荐栏只吃「英语内容 + 英文字幕」的散片，分层配比要按这份口径统计，
    # 否则会把 non_en / 无字幕的条目算成可用供给。
    loose_en_by_level = Counter(
        x.get("level") or "unknown" for x in loose_items if english_ready(x)
    )
    # 中英双轨：推荐位要能同时挂中英字幕，缺中字只做提示不算违规（机翻可补）。
    loose_en_missing_zh = [
        x for x in loose_items if english_ready(x) and not str(x.get("subtitle_zh_rel") or "").strip()
    ]
    by_skill = Counter(x.get("skill_tag") or "unknown" for x in ready)
    by_series = Counter(x.get("series_id") for x in series_items)
    by_package = Counter(x.get("package_id") for x in items if x.get("package_id"))
    by_license = Counter(str(x.get("license_status") or "unknown") for x in items)
    by_source = Counter(str(x.get("source_type") or "oss") for x in items)

    sub_missing = [x for x in items if not (x.get("subtitle_langs") or [])]
    total_bytes = sum(int(x.get("size_bytes") or 0) for x in items)
    total_sec = sum(int(x.get("duration_sec") or 0) for x in items if x.get("duration_sec"))

    # 硬断言（PRD §3）
    violations: list[str] = []
    for x in items:
        if not x.get("skill_tag"):
            violations.append(f"{x.get('id')}: 缺 skill_tag")
        if len(x.get("topic_tags") or []) > 3:
            violations.append(f"{x.get('id')}: topic_tags 超过 3 个")
        if x.get("series_id") and not catalog_ready(x):
            continue
    if by_license.get("cleared", 0) + by_license.get("review", 0) != len(items):
        violations.append("存在 license_status 既非 cleared 也非 review 的条目")
    for x in items:
        if x.get("demo_only") and (x.get("catalog_ready") or x.get("derived_channels")):
            violations.append(f"{x.get('id')}: 演示片不得可播或进派生频道")

    # 推荐栏配比门槛：分层（A1 必须有片）+ 系列（必须有可接续的入口集）
    rail_levels = {
        lvl: {
            "count": loose_en_by_level.get(lvl, 0),
            "floor": floor,
            "status": "ok" if loose_en_by_level.get(lvl, 0) >= floor else "thin",
        }
        for lvl, floor in MIN_LOOSE_PER_LEVEL.items()
    }
    hook_series = sorted(by_series.keys())
    rail_series = {
        "series_with_episodes": len(hook_series),
        "floor": MIN_SERIES_FOR_HOOK,
        "status": "ok" if len(hook_series) >= MIN_SERIES_FOR_HOOK else "thin",
    }

    # A0（零基础）目前无自有素材，作为待补项上报，不算硬失败。
    rail_levels["A0"] = {
        "count": loose_en_by_level.get("A0", 0),
        "floor": A0_SUPPLY_FLOOR,
        "status": "pending" if loose_en_by_level.get("A0", 0) < A0_SUPPLY_FLOOR else "ok",
    }

    # 片源唯一：同一段媒体不得在可播清单里出现两次（克隆散片受此约束）
    media_counts = Counter(
        str(x.get("video_rel") or x.get("external_id") or x.get("id") or "")
        for x in ready
    )
    dup_media = {k: v for k, v in media_counts.items() if k and v > 1}

    # 纯英文供给：内容是英语 + 有英文字幕（中文字幕轨不算不合格）
    pure_en = [x for x in ready if english_ready(x)]
    for lvl, info in rail_levels.items():
        if info["status"] == "pending":
            continue
        if info["status"] != "ok":
            violations.append(
                f"推荐分层：{lvl} 散片 {info['count']} 条，低于门槛 {info['floor']}"
            )
    if rail_series["status"] != "ok":
        violations.append(
            f"推荐系列：可接续系列 {len(hook_series)} 个，低于门槛 {MIN_SERIES_FOR_HOOK}"
        )
    if dup_media:
        violations.append(
            f"片源唯一：{len(dup_media)} 段媒体重复出现（例：{list(dup_media)[:3]}）"
        )

    report = {
        "catalog": {
            "items": len(items),
            "catalog_ready": len(ready),
            "series": len(series_items),
            "loose": len(loose_items),
            "packages": sum(by_package.values()),
            "license": dict(by_license),
            "by_source_type": dict(by_source),
            "subtitle_missing": len(sub_missing),
            "oss_bytes": total_bytes,
            "oss_gb": round(total_bytes / 1024**3, 2),
            "media_minutes": round(total_sec / 60, 1),
        },
        "interest_supply": {
            t: {
                "count": by_topic.get(t, 0),
                "status": (
                    "ok"
                    if by_topic.get(t, 0) >= TARGET_INTEREST_SUPPLY
                    else "thin"
                    if by_topic.get(t, 0) >= MIN_INTEREST_SUPPLY
                    else "draft"
                ),
            }
            for t in topic_ids
        },
        "levels": dict(by_level),
        "levels_english": dict(loose_en_by_level),
        "rail_balance": {
            "levels": rail_levels,
            "series": rail_series,
            "pure_english_ready": len(pure_en),
            "loose_en_missing_zh": len(loose_en_missing_zh),
            "duplicate_media": len(dup_media),
        },
        "skills": dict(by_skill),
        "series": {k: v for k, v in by_series.items() if k},
        "packages": {k: v for k, v in by_package.items() if k},
        "capacity": {
            "avg_minutes": round(total_sec / len(ready) / 60, 1) if ready and total_sec else DEFAULT_MINUTES,
            "mb_per_item_540": round(DEFAULT_MINUTES * MB_PER_MIN_540, 1),
            "projected_gb_at_700_items": round(700 * DEFAULT_MINUTES * MB_PER_MIN_540 / 1024, 1),
            "projected_gb_at_1400_items": round(1400 * DEFAULT_MINUTES * MB_PER_MIN_540 / 1024, 1),
        },
        "violations": violations,
    }

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=1))
    else:
        c = report["catalog"]
        print(f"清单 {c['items']} 条 | 可播 {c['catalog_ready']} | 追更新 {c['series']} | 散片 {c['loose']} | 课程 {c['packages']}")
        print(f"授权: {c['license']}")
        print(f"OSS 占用 {c['oss_gb']} GB | 时长 {c['media_minutes']} 分钟 | 缺字幕 {c['subtitle_missing']}")
        print("\n兴趣供给（散片，门槛 20 / 目标 30）:")
        for k, v in report["interest_supply"].items():
            print(f"  {k:<12} {v['count']:>4}  {v['status']}")
        print("\n水平分布:", report["levels"])
        rb = report["rail_balance"]
        print("推荐配比（分层）:", {k: f"{v['count']}/{v['floor']} {v['status']}" for k, v in rb["levels"].items()})
        print("推荐配比（系列）:", f"{rb['series']['series_with_episodes']}/{rb['series']['floor']} {rb['series']['status']}")
        print(
            f"纯英可播: {rb['pure_english_ready']} 条 | 重复媒体: {rb['duplicate_media']} 段"
            f" | 纯英缺中字: {rb['loose_en_missing_zh']} 条"
        )
        print("能力分布:", report["skills"])
        if report["series"]:
            print("系列:", report["series"])
        if report["packages"]:
            print("课程包:", report["packages"])
        cap = report["capacity"]
        print(
            f"\n容量：单条约 {cap['mb_per_item_540']} MB（540p 估算）"
            f" → 700 条约 {cap['projected_gb_at_700_items']} GB，1400 条约 {cap['projected_gb_at_1400_items']} GB"
        )
        if violations:
            print("\n硬断言失败:")
            for v in violations[:12]:
                print("  -", v)
        else:
            print("\n硬断言全部通过")

    if args.strict and violations:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

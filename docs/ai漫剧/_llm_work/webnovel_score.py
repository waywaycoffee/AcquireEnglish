#!/usr/bin/env python3
"""WebNovelBench 评分适配版：混元评委（WorkBuddy Agent）定性打分 + 本脚本定量归一。

流程：
1. Agent 按 _llm_work/WEBNOVEL_RUBRIC.md 逐章打 8 维分（1-5），写 _llm_work/scores/<书名>.score.json
   （schema 见本文件 docstring 底部示例 / WEBNOVEL_RUBRIC.md）
2. 本脚本读取 score.json，复算 8 维均分，用 WebNovelBench 论文公开的
   fixed_parameters.json（均值/标准差/PCA 权重/4000 部网文分布）换算
   normalized score 与 percentile（百分位，越高越好，50 ≈ 网文中位线）
3. 按 --threshold（默认 35）给出 verdict，并登记 _llm_work/rewrite_queue.json

用法：
  python3 webnovel_score.py <书名>                 # 计算+登记
  python3 webnovel_score.py <书名> --threshold 50
  python3 webnovel_score.py --list                 # 查看重写队列

score.json schema:
{
  "novel": "033_穿越_错位的灯",
  "scored_at": "2026-12-06T13:30",
  "judge": "hunyuan-agent",
  "per_chapter": [
    {"chapter": 1,
     "scores": {"rhetoric":3,"sensory":3,"character_balance":4,
                "dialogue_uniqueness":3,"character_consistency":4,
                "atmosphere":3,"context":4,"scene_transition":4},
     "notes": "一句话点评（可选）"}
  ],
  "rewrite_advice": "低分维度定位 + 下次重写怎么调（低分书才需要）"
}

8 维固定顺序（与论文一致）：
rhetoric, sensory, character_balance, dialogue_uniqueness,
character_consistency, atmosphere, context, scene_transition
"""
import argparse
import json
import os
import sys

BASE = os.path.dirname(os.path.abspath(__file__))
DIM_ORDER = ["rhetoric", "sensory", "character_balance", "dialogue_uniqueness",
             "character_consistency", "atmosphere", "context", "scene_transition"]
DIM_CN = {"rhetoric": "修辞手法", "sensory": "感官描述丰富度",
          "character_balance": "角色平衡度", "dialogue_uniqueness": "角色对白独特性",
          "character_consistency": "角色一致性", "atmosphere": "意境匹配度",
          "context": "语境适配度", "scene_transition": "跨场景衔接度"}
QUEUE_PATH = os.path.join(BASE, "rewrite_queue.json")
MAX_REWRITE_ATTEMPTS = 2  # 同一本书最多重写次数，超过则锁定并保留警告，防死循环烧额度


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def percentileofscore(a, score):
    """等价 scipy.stats.percentileofscore(kind='rank')：<=score 的占比。"""
    a = sorted(a)
    n = len(a)
    below = sum(1 for x in a if x < score)
    equal = sum(1 for x in a if x == score)
    return (below + equal) * 100.0 / n


def compute(score_json, fixed):
    per_chapter = score_json.get("per_chapter") or []
    if not per_chapter:
        raise ValueError("per_chapter 为空，评委还没打分")
    dim_avg = {}
    for dim in DIM_ORDER:
        vals = [c["scores"][dim] for c in per_chapter if dim in c.get("scores", {})]
        if not vals:
            raise ValueError(f"缺少维度 {dim} 的打分")
        dim_avg[dim] = round(sum(vals) / len(vals), 2)

    vec = [dim_avg[d] for d in DIM_ORDER]
    mean, std, weights = fixed["mean"], fixed["std"], fixed["weights"]
    std_vec = [(v - m) / s for v, m, s in zip(vec, mean, std)]
    combined = sum(x * w for x, w in zip(std_vec, weights))
    normalized = (combined - fixed["min_score"]) / (fixed["max_score"] - fixed["min_score"])
    percentile = percentileofscore(fixed["normalized_existing_scores"], normalized)
    return dim_avg, round(normalized, 4), round(percentile, 2)


def verdict(percentile, threshold, dim_avg):
    weak = [DIM_CN[d] for d, v in dim_avg.items() if v < 3.0]
    if percentile >= 70:
        v = "PASS_HIGH"
    elif percentile >= threshold:
        v = "PASS"
    else:
        v = "LOW"
    return v, weak


def load_queue():
    if os.path.exists(QUEUE_PATH):
        return load_json(QUEUE_PATH)
    return {"note": "WebNovelBench 低分重写队列（分数越低越靠前；attempts 达上限则锁定）", "books": []}


def save_queue(q):
    with open(QUEUE_PATH, "w", encoding="utf-8") as f:
        json.dump(q, f, ensure_ascii=False, indent=2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("novel", nargs="?", help="书名，如 033_穿越_错位的灯")
    ap.add_argument("--threshold", type=float, default=35.0,
                    help="percentile 低于该值触发重写（默认 35）")
    ap.add_argument("--list", action="store_true", help="查看重写队列")
    args = ap.parse_args()

    fixed = load_json(os.path.join(BASE, "webnovelbench", "fixed_parameters.json"))

    if args.list:
        q = load_queue()
        for b in q["books"]:
            print(f"{b['novel']}: percentile={b.get('percentile')} attempts={b.get('attempts',0)} "
                  f"status={b.get('status','pending')} weak={','.join(b.get('weak_dims', []))}")
        if not q["books"]:
            print("（重写队列为空）")
        return

    if not args.novel:
        ap.error("需要书名或 --list")

    score_path = os.path.join(BASE, "scores", f"{args.novel}.score.json")
    if not os.path.exists(score_path):
        sys.exit(f"找不到 {score_path}，请先由评委 Agent 按 WEBNOVEL_RUBRIC.md 打分")
    score_json = load_json(score_path)

    dim_avg, normalized, percentile = compute(score_json, fixed)
    v, weak = verdict(percentile, args.threshold, dim_avg)

    score_json["dim_avg"] = dim_avg
    score_json["normalized_score"] = normalized
    score_json["percentile"] = percentile
    score_json["threshold"] = args.threshold
    score_json["verdict"] = v
    score_json["weak_dims"] = weak
    with open(score_path, "w", encoding="utf-8") as f:
        json.dump(score_json, f, ensure_ascii=False, indent=2)

    q = load_queue()
    entry = next((b for b in q["books"] if b["novel"] == args.novel), None)
    if v == "LOW":
        if entry is None:
            entry = {"novel": args.novel, "attempts": 0, "history": []}
            q["books"].append(entry)
        entry["percentile"] = percentile
        entry["weak_dims"] = weak
        entry["advice"] = score_json.get("rewrite_advice", "")
        if entry["attempts"] >= MAX_REWRITE_ATTEMPTS:
            entry["status"] = "locked"
        else:
            entry["status"] = "pending"
    elif entry is not None:
        entry["status"] = "resolved"
        entry["percentile"] = percentile
    save_queue(q)

    print(f"{args.novel}")
    for d in DIM_ORDER:
        print(f"  {DIM_CN[d]}: {dim_avg[d]}")
    print(f"  normalized={normalized}  percentile={percentile}")
    print(f"  verdict={v}  weak_dims={weak or '无'}")
    if v == "LOW":
        e = entry
        if e["status"] == "locked":
            print(f"  已达重写上限({MAX_REWRITE_ATTEMPTS}次)，锁定不再重写，仅保留低分记录")
        else:
            print(f"  → 已加入重写队列（已重写 {e['attempts']} 次，上限 {MAX_REWRITE_ATTEMPTS}）")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""WebNovelBench 评分适配版：DeepSeek 评委直连打分 + 本脚本定量归一。

流程：
1. `python3 webnovel_score.py <书名> --judge`：读取 books/<书名>.md 按 8 章切分，
   用 WebNovelBench 论文原版评委提示词逐章调 DeepSeek（OpenAI 兼容接口）打 8 维分（1-5），
   写 _llm_work/scores/<书名>.score.json
2. 随后自动用论文公开的 fixed_parameters.json（均值/标准差/PCA 权重/4000 部网文分布）
   换算 normalized score 与 percentile（百分位，越高越好，50 ≈ 网文中位线）
3. 按 --threshold（默认 35）给出 verdict，并登记 _llm_work/rewrite_queue.json

评委配置（优先级从高到低）：
  a) _llm_work/webnovelbench/judge_config.json  {"api_key": "...", "url": "...", "model": "..."}
  b) 环境变量 DEEPSEEK_API_KEY（默认 url=https://api.deepseek.com, model=deepseek-chat）
注意：judge_config.json 含密钥，已加入 .gitignore，禁止提交推送。

不带 --judge 时只做定量计算（score.json 已存在，如评委手动产出）。

8 维固定顺序（与论文一致）：
rhetoric, sensory, character_balance, dialogue_uniqueness,
character_consistency, atmosphere, context, scene_transition
"""
import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime

BASE = os.path.dirname(os.path.abspath(__file__))
DIM_ORDER = ["rhetoric", "sensory", "character_balance", "dialogue_uniqueness",
             "character_consistency", "atmosphere", "context", "scene_transition"]
DIM_TAGS = {"rhetoric": "修辞手法评分", "sensory": "感官描述丰富度评分",
            "character_balance": "角色平衡度评分", "dialogue_uniqueness": "角色对白独特性评分",
            "character_consistency": "角色一致性评分", "atmosphere": "意境匹配度评分",
            "context": "语境适配度评分", "scene_transition": "跨场景衔接度评分"}
DIM_CN = {"rhetoric": "修辞手法", "sensory": "感官描述丰富度",
          "character_balance": "角色平衡度", "dialogue_uniqueness": "角色对白独特性",
          "character_consistency": "角色一致性", "atmosphere": "意境匹配度",
          "context": "语境适配度", "scene_transition": "跨场景衔接度"}
QUEUE_PATH = os.path.join(BASE, "rewrite_queue.json")
BOOKS_DIR = os.path.join(os.path.dirname(BASE), "books")
MAX_REWRITE_ATTEMPTS = 2  # 同一本书最多重写次数，超过则锁定并保留警告，防死循环烧额度
JUDGE_RETRIES = 2  # 每章评委调用失败重试次数

# WebNovelBench 论文原版评委提示词（novel_original_critic.py 提取）
JUDGE_PROMPT = """你的任务是根据给定的指标规则对小说进行评分(1-5)。请仔细阅读以下小说文本：<小说> {chapter} </小说> 在提取信息时，请遵循以下步骤：
1. 仔细通读整个小说文本
2. 识别出主要人物，主要人物是在小说中起到关键作用、有较多情节围绕的角色
3. 梳理主要情节，主要情节是推动故事发展的核心事件和关键转折
4. 确定重要场景，重要场景是故事发生的关键地点和环境
5. 检查提取的信息是否准确和完整
请在<提取结果>标签内输出你的提取结果，格式如下：
<主要人物及其对白>[列出主要人物的名字和对白]</主要人物及其对白>
<主要情节>[详细描述主要情节，按照事件发展顺序]</主要情节>
<重要场景>[列出重要场景的名称]</重要场景>
请确保提取的信息丰富、全面且准确。在评分时，请遵循以下步骤：
1. 根据复杂修辞（隐喻/象征/悖论）的数量与质量提炼度，给出修辞手法评分
2. 根据文本中的视觉、听觉、嗅觉等描写数量，给出感官描述丰富度评分
3. 统计每个角色在生成内容中的出现频率、对话占比、心理描写和评估人物描述的平衡度，给出角色平衡度评分
4. 查看角色台词是否能反映本身个性，遮住名字后是否有区分度，给出角色对白独特性评分
5. 分析角色语言、动作是否匹配其身份和背景，给出角色一致性评分
6. 通过情感色谱分析，检查场景描写是否服务于整体氛围，给出意境匹配度评分
7. 通过分析环境细节是否适应时代/地域背景，给出语境适配度评分
8. 评估生成内容是否自然衔接不同场景从而避免场景割裂，给出跨场景衔接度评分。
请在<评分结果>标签内输出你的评分结果，格式如下：
<修辞手法评分>1</修辞手法评分> <感官描述丰富度评分>1</感官描述丰富度评分> <角色平衡度评分>1</角色平衡度评分> <角色对白独特性评分>1</角色对白独特性评分> <角色一致性评分>1</角色一致性评分> <意境匹配度评分>1</意境匹配度评分> <语境适配度评分>1</语境适配度评分> <跨场景衔接度评分>1</跨场景衔接度评分>  请确保评分全面且准确符合要求。"""


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def load_judge_config():
    """评委 API 配置：judge_config.json 优先，否则环境变量，默认 DeepSeek 官方端点。"""
    cfg_path = os.path.join(BASE, "webnovelbench", "judge_config.json")
    cfg = {"url": "https://api.deepseek.com", "model": "deepseek-chat",
           "temperature": 0.6, "max_tokens": 1024, "api_key": None}
    if os.path.exists(cfg_path):
        cfg.update(load_json(cfg_path))
    if not cfg.get("api_key"):
        cfg["api_key"] = os.environ.get("DEEPSEEK_API_KEY")
    if not cfg.get("api_key"):
        sys.exit("缺少评委 API key：请配置 webnovelbench/judge_config.json 或环境变量 DEEPSEEK_API_KEY")
    return cfg


def call_judge(cfg, chapter_text):
    """调用 OpenAI 兼容 chat/completions 接口，返回评委原始输出。带重试。"""
    url = cfg["url"].rstrip("/") + "/chat/completions"
    payload = json.dumps({
        "model": cfg["model"],
        "messages": [{"role": "user", "content": JUDGE_PROMPT.format(chapter=chapter_text)}],
        "temperature": cfg.get("temperature", 0.6),
        "max_tokens": cfg.get("max_tokens", 4096),
    }).encode("utf-8")
    last_err = None
    for attempt in range(1, JUDGE_RETRIES + 1):
        req = urllib.request.Request(url, data=payload, headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {cfg['api_key']}"})
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            return data["choices"][0]["message"]["content"]
        except Exception as e:  # noqa: BLE001 网络/限流/超时统一处理
            last_err = e
            print(f"    评委调用失败(第{attempt}次): {e}", flush=True)
            if attempt < JUDGE_RETRIES:
                time.sleep(15)
    raise RuntimeError(f"评委连续 {JUDGE_RETRIES} 次失败: {last_err}")


def parse_scores(judge_output):
    """从评委输出中提取 8 维分数标签（论文原版解析逻辑）。"""
    scores = {}
    for dim, tag in DIM_TAGS.items():
        m = re.search(rf"<{tag}>(\d+)</{tag}>", judge_output)
        if not m:
            raise ValueError(f"评委输出缺少 <{tag}> 标签")
        scores[dim] = int(m.group(1))
    return scores


def split_chapters(book_path):
    """从成稿 markdown 切分 8 章正文（排除文首元信息与文末词表附录）。"""
    text = open(book_path, encoding="utf-8").read()
    parts = re.split(r"^## 第(\d+)章\s*$", text, flags=re.M)
    chapters = []
    for i in range(1, len(parts) - 1, 2):
        no = int(parts[i])
        body = parts[i + 1]
        cut = body.find("### 词表")
        if cut >= 0:
            body = body[:cut]
        chapters.append((no, body.strip()))
    if not chapters:
        sys.exit(f"{book_path} 中未找到 '## 第N章' 分章标记")
    return chapters


def judge_novel(novel, cfg):
    book_path = os.path.join(BOOKS_DIR, f"{novel}.md")
    if not os.path.exists(book_path):
        sys.exit(f"找不到成稿 {book_path}")
    chapters = split_chapters(book_path)
    print(f"评委={cfg['model']}  端点={cfg['url']}  共 {len(chapters)} 章，开始逐章打分…", flush=True)
    per_chapter = []
    failed = []
    for no, body in chapters:
        try:
            output = call_judge(cfg, body)
            scores = parse_scores(output)
            per_chapter.append({"chapter": no, "scores": scores})
            print(f"  第{no}章: {scores}", flush=True)
        except Exception as e:  # noqa: BLE001
            failed.append(no)
            print(f"  第{no}章: 评分失败，跳过（{e}）", flush=True)
    score_json = {
        "novel": novel,
        "scored_at": datetime.now().strftime("%Y-%m-%dT%H:%M"),
        "judge": cfg["model"],
        "judge_url": cfg["url"],
        "incomplete_chapters": failed,
        "per_chapter": per_chapter,
        "rewrite_advice": "",
    }
    os.makedirs(os.path.join(BASE, "scores"), exist_ok=True)
    out_path = os.path.join(BASE, "scores", f"{novel}.score.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(score_json, f, ensure_ascii=False, indent=2)
    print(f"已写入 {out_path}" + (f"（不完整：缺 {failed} 章）" if failed else ""), flush=True)
    if failed:
        raise RuntimeError(f"{len(failed)} 章评分失败，不进入定量归一，请稍后重跑 --judge")
    return score_json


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


def update_queue(novel, percentile, v, weak, advice):
    """带 flock 的读-改-写，防止多进程并行评分时互相覆盖登记。"""
    import fcntl
    os.makedirs(os.path.dirname(QUEUE_PATH), exist_ok=True)
    with open(QUEUE_PATH, "a+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        content = f.read().strip()
        q = json.loads(content) if content else load_queue()
        entry = next((b for b in q["books"] if b["novel"] == novel), None)
        # 分层质量治理：<35 整书重写；35–70 定向改进；≥70 视为达标（已有队列项则 resolved）
        if v == "LOW":
            action = "rewrite"
        elif v == "PASS" and percentile < 70:
            action = "improve"
        else:
            action = None
        if action:
            if entry is None:
                entry = {"novel": novel, "attempts": 0, "history": []}
                q["books"].append(entry)
            entry["percentile"] = percentile
            entry["weak_dims"] = weak
            entry["advice"] = advice
            entry["action"] = action
            entry["status"] = "locked" if entry["attempts"] >= MAX_REWRITE_ATTEMPTS else "pending"
        elif entry is not None:
            entry["status"] = "resolved"
            entry["percentile"] = percentile
        f.seek(0)
        f.truncate()
        json.dump(q, f, ensure_ascii=False, indent=2)
        fcntl.flock(f, fcntl.LOCK_UN)
        return entry if v == "LOW" else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("novel", nargs="?", help="书名，如 033_穿越_错位的灯")
    ap.add_argument("--judge", action="store_true",
                    help="先调 DeepSeek 评委逐章打分（score.json 不存在或需重评时使用），再定量归一")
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
    if args.judge or not os.path.exists(score_path):
        cfg = load_judge_config()
        judge_novel(args.novel, cfg)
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

    entry = update_queue(args.novel, percentile, v, weak, score_json.get("rewrite_advice", ""))

    print(f"{args.novel}")
    for d in DIM_ORDER:
        print(f"  {DIM_CN[d]}: {dim_avg[d]}")
    print(f"  normalized={normalized}  percentile={percentile}")
    print(f"  verdict={v}  weak_dims={weak or '无'}")
    if entry is not None:
        e = entry
        if e["status"] == "locked":
            print(f"  已达调整上限({MAX_REWRITE_ATTEMPTS}次)，锁定不再处理，仅保留低分记录")
        else:
            print(f"  → 已加入调整队列（action={e.get('action')}，已处理 {e['attempts']} 次，上限 {MAX_REWRITE_ATTEMPTS}）")


if __name__ == "__main__":
    main()

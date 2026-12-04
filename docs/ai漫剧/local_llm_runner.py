#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""本地大模型驱动器：逐章生成「融入式」章节草稿，自检重试，可选组装验收。

用法（先起本地 OpenAI 兼容服务，如 ollama serve）：
  python docs/ai漫剧/local_llm_runner.py --batch 1 \
      --base-url http://127.0.0.1:11434/v1 --model qwen3:30b-a3b-instruct-2507-q4_K_M
可选：
  --start N          从本批第 N 部开始（断点续跑）
  --no-assemble      只写草稿不组装进 books/
  --max-retry 2      每章自检失败后的最大重写次数
"""
import argparse
import contextlib
import hashlib
import io
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)                      # docs/ai漫剧
DRAFTS = os.path.join(HERE, "_llm_work", "agent_drafts")
TASKS = os.path.join(HERE, "_llm_work", "agent_tasks")
BATCHES = os.path.join(HERE, "_llm_work", "batches")
SIGS = os.path.join(HERE, "_llm_work", "draft_signatures.json")
SKIP_LIST = os.path.join(HERE, "_llm_work", "skip_delisted_books.json")
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "_llm_work"))

MIN_HAN = 1400


def load_skip_stems() -> set[str]:
    """已下架词书对应小说 stem，生成时一律跳过。"""
    if not os.path.exists(SKIP_LIST):
        return set()
    try:
        data = json.load(open(SKIP_LIST, encoding="utf-8"))
    except Exception as e:
        print(f"警告：无法读取跳过清单 {SKIP_LIST}: {e}", flush=True)
        return set()
    stems = set(data.get("stems") or [])
    # 兼容仅提供 book_titles 的清单：从 task 内 book_title 再判断
    return stems


SKIP_STEMS = load_skip_stems()
SKIP_TITLES = set()
if os.path.exists(SKIP_LIST):
    try:
        SKIP_TITLES = set(json.load(open(SKIP_LIST, encoding="utf-8")).get("book_titles") or [])
    except Exception:
        SKIP_TITLES = set()

SYSTEM = (
    "你是中文小说作者，为英语学习 App 写「中英夹杂」连载小说：中文叙事为主，"
    "指定英文词以标注形态自然嵌入。铁律：每个英文词必须长在故事里——物件被人物看见/拿起/使用/损坏，"
    "动作由人物做出并带来后果，抽象词落在判断、犹豫、批注、对白、回忆里，词与词之间有因果、时间或空间关系。\n"
    "绝对禁止：整行/整段词表罗列；一行出现 ≥3 个标注词；「想起 X；想起 Y」排比；"
    "拿手册/清单/账册当借口把词念出来抄出来；串题材（修仙故事出现办公室/地铁等现代物）；"
    "空洞句式（像石头落进水里/谁也没有动/一切看上去都还正常/这是他唯一记住的）。\n"
    "只输出正文本身，不要任何标题、序号、markdown、说明文字。"
)

REQ = (
    "\n\n写作要求：\n"
    "- 正文 ≥1400 个汉字，自然段数量以能自然安置所有词为准（词多的章 16–24 段也允许）；\n"
    "- 上面列出的每个词都必须用掉，一个不漏，每词只标注一次，标注形态严格照给定的样子原样嵌入；\n"
    "- 任意一行最多 2 个标注词；只用词表内英文，不写裸英文、不写词表外专名；\n"
    "- 对白像真人说话，场景有具体细节，情节有因果推进；开头直接进场景或动作；章末留一个具体钩子；\n"
    "- 每个词都要能回答：它此刻在故事里是什么、谁碰了它、带来什么后果。\n"
    "只输出正文。"
)


def han_count(t: str) -> int:
    return len(re.findall(r"[\u4e00-\u9fff]", t))


def _is_ollama(base_url: str) -> bool:
    u = (base_url or "").lower()
    return ":11434" in u or "ollama" in u


def chat(base_url: str, model: str, messages: list, temperature: float = 0.8,
         timeout: int = 900, api_key: str = "", max_tokens: int = 0,
         think: bool = False) -> str:
    base = base_url.rstrip("/")
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = "Bearer " + api_key

    # Ollama OpenAI 兼容口对 Qwen3.x 的 think=false 不可靠，会把正文吞进 reasoning。
    # 原生 /api/chat 能正确关闭 thinking。
    if _is_ollama(base):
        root = base[:-3] if base.endswith("/v1") else base
        payload = {
            "model": model,
            "messages": messages,
            "stream": False,
            "think": bool(think),
            "options": {
                "temperature": temperature,
                "top_p": 0.95,
                # CPU 模式控内存；GPU 恢复后可提到 16384
                "num_ctx": 4096,
            },
        }
        if max_tokens and max_tokens > 0:
            payload["options"]["num_predict"] = max_tokens
        req = urllib.request.Request(
            root + "/api/chat", data=json.dumps(payload).encode("utf-8"), headers=headers,
        )
        with urllib.request.urlopen(req, timeout=timeout) as r:
            data = json.loads(r.read().decode("utf-8"))
        msg = data.get("message") or {}
        content = msg.get("content") or ""
        if not content.strip():
            content = msg.get("thinking") or msg.get("reasoning") or ""
        return content

    payload = {
        "model": model, "messages": messages, "temperature": temperature,
        "top_p": 0.95, "stream": False, "think": bool(think),
    }
    if max_tokens and max_tokens > 0:
        payload["max_tokens"] = max_tokens
    req = urllib.request.Request(
        base + "/chat/completions",
        data=json.dumps(payload).encode("utf-8"), headers=headers,
    )
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.loads(r.read().decode("utf-8"))
    msg = data["choices"][0]["message"]
    content = msg.get("content") or ""
    if not content.strip():
        content = msg.get("reasoning") or msg.get("reasoning_content") or ""
    return content


def strip_fence(t: str) -> str:
    t = t.strip()
    # Qwen3 / thinking 模型偶发把推理标签夹进正文
    t = re.sub(r"<think>[\s\S]*?</think>", "", t, flags=re.I)
    t = re.sub(r"<thinking>[\s\S]*?</thinking>", "", t, flags=re.I)
    t = t.strip()
    if t.startswith("```"):
        t = re.sub(r"^```[a-z]*\s*", "", t)
        t = re.sub(r"\s*```$", "", t)
    return t.strip()


def word_ok(txt: str, w: str) -> bool:
    return bool(re.search(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", txt, re.I))


def load_sigs() -> dict:
    try:
        return json.load(open(SIGS, encoding="utf-8"))
    except Exception:
        return {}


def save_sig(stem: str, ch_no: int, txt: str) -> None:
    sigs = load_sigs()
    sigs.setdefault(stem, {})[str(ch_no)] = hashlib.sha1(txt.encode("utf-8")).hexdigest()
    with open(SIGS, "w", encoding="utf-8") as f:
        json.dump(sigs, f, ensure_ascii=False, indent=1)


def chapter_reusable(path: str, ch: dict, stem: str) -> bool:
    """断点续跑判定：必须同时满足 ①有本 runner 写出的签名 ②硬指标过关 ③文学性过关。
    旧模板稿没有签名，一律视为 stale 并重写。"""
    txt = open(path, encoding="utf-8").read()
    sig = load_sigs().get(stem, {}).get(str(ch["no"]))
    if not sig or sig != hashlib.sha1(txt.encode("utf-8")).hexdigest():
        return False
    if han_count(txt) < MIN_HAN:
        return False
    if not all(word_ok(txt, w["word"]) for w in ch["words"]):
        return False
    try:
        import check_literary as cl
        return cl.check(txt).get("verdict") == "PASS"
    except Exception:
        return True  # 验收器不可用时退回硬指标判定


def build_chapter_prompt(task: dict, ch: dict) -> str:
    meta = (
        f"书名《{task.get('novel_title','')}》，题材：{task.get('genre','')}。"
        f"共 8 章，现在写第 {ch['no']} 章。"
    )
    wl = ["必须用掉的英文词（格式：词 | 释义 | 形态 | 原样嵌入的标注）："]
    for w in ch["words"]:
        wl.append(f"- {w['word']} | {w['gloss']} | "
                  f"{'首现' if w.get('first') else '复现'} | {w['mark']}")
    return meta + "\n" + "\n".join(wl) + REQ


def validate(txt: str, ch: dict) -> list:
    issues = []
    if han_count(txt) < MIN_HAN:
        issues.append(f"汉字数 {han_count(txt)} < {MIN_HAN}")
    miss = [w["word"] for w in ch["words"] if not word_ok(txt, w["word"])]
    if miss:
        issues.append("漏词: " + "、".join(miss[:8]))
    for line in txt.split("\n"):
        if line.count("【") >= 3:
            issues.append("一行 ≥3 个标注词: " + line[:40])
            break
    return issues


def write_chapter(task: dict, ch: dict, args) -> str:
    prompt = build_chapter_prompt(task, ch)
    messages = [{"role": "system", "content": SYSTEM},
                {"role": "user", "content": prompt}]
    txt = ""
    for attempt in range(1 + args.max_retry):
        for i in range(3):  # 网络级重试
            try:
                txt = strip_fence(chat(
                    args.base_url, args.model, messages,
                    api_key=args.api_key, max_tokens=args.max_tokens,
                    think=args.think,
                ))
                break
            except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError, OSError) as e:
                wait = 15 * (i + 1)
                print(f"    [网络/服务错误 {e}] {wait}s 后重试", flush=True)
                time.sleep(wait)
        issues = validate(txt, ch)
        if not issues:
            return txt
        print(f"    ch{ch['no']:02d} 自检未过(第{attempt+1}次): {'; '.join(issues[:3])} → 重写", flush=True)
        messages.append({"role": "assistant", "content": txt})
        messages.append({"role": "user", "content":
                         "重写本章。上一稿的问题：" + "；".join(issues) +
                         "。把标注词分散到不同句子和情节节点，每行最多 2 个标注。只输出正文。"})
    return txt  # 最后一稿，即使仍有问题也落盘，留给人工/验收


def assemble_book(stem: str) -> bool:
    from fix_nested import fix as f_nested
    from fix_marks_agent import fix as f_marks
    from agent_assemble import assemble
    sink = io.StringIO()
    with contextlib.redirect_stdout(sink):
        f_nested(stem)
        f_marks(stem)
        r = assemble(stem)
    if r.get("ok"):
        mark_done(stem)
    return bool(r.get("ok"))


def mark_done(stem: str) -> None:
    """组装成功后登记进度（progress_check.py 依赖此清单，clone 后仍可靠）。"""
    pf = os.path.join(HERE, "_llm_work", "handover_progress.json")
    try:
        data = json.load(open(pf, encoding="utf-8"))
    except Exception:
        data = {"note": "融入式重写已完成的书", "done": []}
    if stem not in data["done"]:
        data["done"].append(stem)
        with open(pf, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)


def run_batch(batch_no: int, args) -> None:
    bf = os.path.join(BATCHES, f"batch_h_{batch_no:02d}.txt")
    if not os.path.exists(bf):
        print(f"跳过：找不到 {bf}", flush=True)
        return
    with open(bf, encoding="utf-8") as f:
        books = [l.strip() for l in f if l.strip()]
    start = args.start if batch_no == args.batch else 1
    print(f"\n######## batch_h_{batch_no:02d} · {len(books)} 部 · start={start} ########",
          flush=True)
    for bi, task_path in enumerate(books[start - 1:], start=start):
        stem = os.path.basename(task_path).replace(".json", "")
        print(f"\n=== batch{batch_no:02d} [{bi}/{len(books)}] {stem} ===", flush=True)
        task = json.load(open(task_path, encoding="utf-8"))
        title = task.get("book_title") or ""
        if stem in SKIP_STEMS or title in SKIP_TITLES:
            print(f"  跳过：词书已下架（{title or stem}）", flush=True)
            continue
        for ch in task["per_chapter"]:
            out = os.path.join(DRAFTS, f"{stem}.ch{ch['no']:02d}.md")
            if os.path.exists(out) and chapter_reusable(out, ch, stem):
                continue  # 断点续跑（有签名+达标的新稿才可复用，旧模板稿一律重写）
            print(f"  写 ch{ch['no']:02d}（{len(ch['words'])} 词）...", flush=True)
            txt = write_chapter(task, ch, args)
            with open(out, "w", encoding="utf-8") as f:
                f.write(txt)
            save_sig(stem, ch["no"], txt)
            print(f"    落盘 {han_count(txt)} 汉字", flush=True)
            # 章间冷却，降低显卡持续满载导致掉驱动的风险
            pause = max(0, int(getattr(args, "pause_sec", 0) or 0))
            if pause:
                print(f"    冷却 {pause}s …", flush=True)
                time.sleep(pause)
        # 整部文学性自检
        try:
            import check_literary as cl
            full = "\n".join(open(os.path.join(DRAFTS, f"{stem}.ch{c:02d}.md"),
                                  encoding="utf-8").read() for c in range(1, 9)
                             if os.path.exists(os.path.join(DRAFTS, f"{stem}.ch{c:02d}.md")))
            r = cl.check(full)
            ok_all = r.get("verdict") == "PASS"
            print(f"  文学性: {r.get('verdict')} (清单{r.get('real_list',0)} "
                  f"高密{r.get('hi_lines',0)} 排比{r.get('parallel',0)} 空洞{r.get('hollow',0)} "
                  f"重复{r.get('dup_sents',0)})", flush=True)
            if not ok_all:
                print("  ⚠ 建议按 HANDOVER_LOCAL_LLM.md 第六节重写问题章节", flush=True)
        except Exception as e:
            print("  文学性自检跳过:", e, flush=True)
        if not args.no_assemble:
            ok = assemble_book(stem)
            print("  组装:", "OK" if ok else "FAIL", flush=True)
        print(f"=== {stem} 完成 ===", flush=True)
        book_pause = max(0, int(getattr(args, "pause_book_sec", 0) or 0))
        if book_pause:
            print(f"  书间冷却 {book_pause}s …", flush=True)
            time.sleep(book_pause)
    print(f"\nbatch_h_{batch_no:02d} 结束。", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--batch", type=int, required=True, help="batch_h_NN.txt 的起始 NN")
    ap.add_argument("--batch-end", type=int, default=0,
                    help="连续跑到 batch_h_NN（含）；0 表示只跑 --batch")
    ap.add_argument("--base-url", default="http://127.0.0.1:11434/v1")
    ap.add_argument("--model", default="qwen3:30b-a3b-instruct-2507-q4_K_M")
    ap.add_argument("--api-key", default="ollama")
    ap.add_argument("--start", type=int, default=1, help="起始批次的第几部开始")
    ap.add_argument("--max-retry", type=int, default=2)
    ap.add_argument("--max-tokens", type=int, default=3500)
    ap.add_argument("--pause-sec", type=int,
                    default=int(os.environ.get("AE_PAUSE_SEC", "0") or "0"),
                    help="每章写完后冷却秒数（护卡，建议 15–30）")
    ap.add_argument("--pause-book-sec", type=int,
                    default=int(os.environ.get("AE_PAUSE_BOOK_SEC", "0") or "0"),
                    help="每部书完成后冷却秒数（建议 60）")
    ap.add_argument("--think", action="store_true",
                    help="开启模型 thinking（默认关，写小说更稳更快）")
    ap.add_argument("--no-assemble", action="store_true")
    args = ap.parse_args()

    os.makedirs(DRAFTS, exist_ok=True)
    end = args.batch_end if args.batch_end and args.batch_end >= args.batch else args.batch
    print(f"runner start batches={args.batch}..{end} model={args.model} base={args.base_url}",
          flush=True)
    if args.pause_sec or args.pause_book_sec:
        print(f"gentle cool-down: chapter={args.pause_sec}s book={args.pause_book_sec}s",
              flush=True)
    if SKIP_STEMS or SKIP_TITLES:
        print(f"skip delisted: {len(SKIP_TITLES)} 词书 / {len(SKIP_STEMS)} 小说", flush=True)
    for bn in range(args.batch, end + 1):
        run_batch(bn, args)
    print("\n全部批次结束。收尾：python docs/ai漫剧/verify.py 后精确 git add 提交。", flush=True)


if __name__ == "__main__":
    main()

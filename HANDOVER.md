# 交接文档 · 在 AcquireEnglish 项目下继续 AI 漫剧重写

> 交接日期：2026-12-03　·　目标机器：局域网 7900 XTX（24GB 显存 + 32GB 内存）本地大模型
> 详细写作标准见 `docs/ai漫剧/HANDOVER_LOCAL_LLM.md`；本文件是**可直接照做的操作手册**。

---

## 0. 当前进度（一句话）

中文线 467 部「中英夹杂」连载小说，已完成融入式重写 **20 部**，**剩余 429 部**
（队列：`docs/ai漫剧/_llm_work/batches/batch_h_01.txt` ~ `batch_h_72.txt`，每批 6 部，每部 8 章）。
已完成的 20 部：004/007/008/009/010/011/012/013/014/015/016/017/018/019/024/025/026/027/045/046。

每部任务：读任务包 JSON → 按 8 章逐章写 ≥1400 汉字正文 → 英文词以标注形态自然嵌入情节
→ 自检（字数/漏词/每行 ≤2 标注/无清单句式）→ 组装进 `books/` → `verify.py` 全绿 → git 提交。

## 1. 新机器环境准备（一次性）

```bash
# 1) 克隆仓库
git clone git@github.com:waywaycoffee/AcquireEnglish.git
cd AcquireEnglish

# 2) Python ≥3.10（无第三方依赖，脚本只用标准库）
python --version

# 3) 安装 Ollama（对 7900 XTX 的 ROCm 支持现成），拉模型
ollama pull qwen3:30b-a3b-instruct-2507-q4_K_M     # 首选，约18GB，整体进显存
# 质量备选（文笔更细、速度慢3-4倍，二选一即可）：
# ollama pull qwen3:32b-q4_K_M        或 glm4:32b-q4_K_M
ollama serve                                       # 默认 11434 端口，OpenAI 兼容
```

不用 Strata 也能跑（首选模型整体装得进 24GB 显存，且这是最快路线）。
若用 Strata：它同样暴露 OpenAI 兼容 API，把下面所有命令里的
`--base-url http://127.0.0.1:11434/v1` 换成 Strata 的端口即可。
**不要用任何 IQ2 量化模型**（实测质量合格率约一半，写小说不能要）。

## 2. 开跑（每批一条命令）

```bash
python docs/ai漫剧/local_llm_runner.py --batch 1 \
    --base-url http://127.0.0.1:11434/v1 --model qwen3:30b-a3b-instruct-2507-q4_K_M
```

脚本自动完成：读任务包 → 逐章生成 → 汉字数/漏词/行密度自检 → 带反馈重试（最多 2 次）
→ 整部文学性自检 → 组装进 `books/`。中断后重跑同一命令即断点续写（已合格的章自动跳过）。

常用参数：
- `--start N`：从本批第 N 部开始续跑
- `--no-assemble`：只写草稿不组装（想攒一批统一组装时用）
- `--max-retry 2`：每章最大重写次数

批量循环（bash 示例，跑完一批验收提交后自动下一批）：

```bash
for i in $(seq -w 1 72); do
  python docs/ai漫剧/local_llm_runner.py --batch $i --base-url http://127.0.0.1:11434/v1 \
      --model qwen3:30b-a3b-instruct-2507-q4_K_M || break
  python docs/ai漫剧/verify.py || break
done
```

## 3. 每批收尾（必须做）

```bash
# 1) 严格验收（必须 errors: 0 / ALL PASS）
python docs/ai漫剧/verify.py

# 2) 只精确 add 本次完成的书 + 索引 + 进度文件（仓库有大量无关未跟踪文件，禁止 git add -A）
git add docs/ai漫剧/books/<本次完成的6部>.md docs/ai漫剧/books_index.json \
        docs/ai漫剧/_llm_work/handover_progress.json docs/ai漫剧/_llm_work/draft_signatures.json
git commit -m "feat(ai漫剧): 融入式重写 batch_h_NN 六部"
git push origin main        # push 被拒就先 git pull --rebase 再 push

# 3) 抽读 1-2 章人工确认：词长在情节里、无清单感（自动验收查不出文笔问题）
```

## 4. 进度查询

```bash
python docs/ai漫剧/progress_check.py          # 各批次完成情况 + 下一个该跑的批次
python docs/ai漫剧/progress_check.py --json   # 机器可读输出
```

状态含义：
- `done`　：已登记完成（`_llm_work/handover_progress.json`，runner 组装成功后自动登记）
- `drafts`：runner 写的 8 章新稿齐全、文学性达标，只差组装（`--no-assemble` 模式后出现）
- `stale`/`none`：旧模板稿或空白，runner 会自动整部重写，无需手工干预
- 断点续跑有**签名校验**（`draft_signatures.json`）：只有 runner 亲自写出且达标的章才可复用，
  旧稿不会被误跳过

## 5. 写作标准（红线，自动验收查不出的部分靠它）

核心铁律：**每个英文词必须长在故事里**——物件被人物看见/拿起/使用/损坏，动作有后果，
抽象词落在判断、犹豫、批注、对白、回忆里。

**绝对禁止**（用户明确否定过，一条都不许出现）：
1. 整行/整段词表罗列（「她一行行读下去：【adverb 副词】、【africa 非洲】…」）
2. 一行 ≥3 个标注词（分号串词）
3. 「想起 X；想起 Y；想起 Z」排比句
4. 拿「手册/清单/账册/词表」当借口把词一次性念出来、抄出来
5. 串题材凑字数（修仙故事出现办公室/地铁）
6. 空洞句式（像石头落进水里/谁也没有动/一切看上去都还正常）

动笔前先读：
- 标准：`docs/ai漫剧/_llm_work/WRITING_GUIDE.md`（v2 融入式）
- 范例：`docs/ai漫剧/books/018_校园_晚自习的纸条.md`、`books/009_都市_二十四小时地铁.md`、`books/007_穿越_借来账册.md`

任务包结构（`_llm_work/agent_tasks/<书名>.json`）：`per_chapter` 8 项，每项 `no` + `words` 列表；
每词含 `word/gloss/first/mark`。标注形态**原样嵌入**：首现 `【word 释义】`，复现 `word【释义】`，
不改释义、不改词形、每词每章只标一次。只写词表内英文。

## 6. 已知坑（前人踩过，别再踩）

1. 组装链是 `fix_nested.py → fix_marks_agent.py → agent_assemble.py`（runner 已封装）。
   **不要用 `patch_missing.py`**——它往章末追加模板句，会毁掉文学性；漏词应重写补句。
2. 段落数与词密度：每章 29–40 词 × 每行最多 2 标注 ⇒ 需要 16–24 段才装得下，这是允许的
   （禁清单优先于段落数）。
3. `check_literary.py` 全量跑会覆盖 `_llm_work/literary_report.csv`，别多进程同时跑。
4. `verify.py` 报章数不符 → 检查 `books_index.json` 该条 `chapters` 是否为 8。
5. push 被拒 → `git pull --rebase` 再 push（远程常有 Flutter 侧新提交）。
6. 首选模型是 MoE，若文笔偏平，先只重跑当前一批换 32B 稠密模型对比，别一次切全部。

## 7. 全部完成后的最终收尾

1. `python docs/ai漫剧/verify.py` 全量严格验收 ALL PASS
2. 刷新目录：`python docs/ai漫剧/refresh_catalog.py`（更新 `books_catalog.md` / `all_books_catalog.csv`）
3. 更新 `docs/ai漫剧/README.md` 的统计口径（成稿部数/文学基线 PASS 数）
4. 最后一次提交推送，本任务关闭

# Literary rewrite queue status

Updated: 2026-12-06 10:05

## Current process

- **batch_h_01 已收官：6/6 部完成**（020/023/028/029/030/031）
- **batch_h_02 进行中：1/5 完成**（032_重生_错过的的雨 已验收）
  - 组装结果：34 词｜每章≤30｜跨章 7｜全书 17159 字｜check_literary PASS｜verify.py 无 032 相关错误
- 下一步：**033_穿越_错位的灯**（batch_h_02，尚未动笔）
- 本机模式：无本地 LLM，由 AI 按 `_llm_work/WRITING_GUIDE.md` v2 直接创作
- 提交记录：`70d38124 feat(ai漫剧): 融入式重写 029/030/031 三部，batch_h_01 收官（6/6）`

## 本轮创作经验（给下一轮的自己/子代理）

1. **标注形态铁律**：首现词一律 `【word 释义】`，复现词一律 `word【释义】`，逐字照任务包 `mark` 字段。
   写完先跑形态修正（复现误写首现 → `/tmp/fix_marks_v3.py`；首现误写复现 → `/tmp/fix_first_v3.py`）再校验。
   注意 check_novel 的「行峰」只统计首现标注；check_literary 统计一行内全部 `【`（含复现），
   两边都要看——032 初稿 check_novel 行峰 0–2 仍被 check_literary 判 FAIL，靠拆段修复。
2. **每章词数上限 30 按核心词池(34)算**：`agent_assemble` 统计正文出现的核心词总数（不管有没有标注）。
   本章词表没有的词不能出现在正文（哪怕中文语境顺手写了英文也不行）。032 第 7 章曾混入 infect 被打回。
3. **同词每章只标一次**：重复标注会让组装计数超限；已出现过的词再用时写纯中文释义。
4. **文学性口径（check_literary.py）**：一行 ≥4 个标注即高密行（全书累计 ≥3 判 FAIL）；
   高密行 + 顿号≥2/分号≥2/清单信号词 = 真清单行（≥1 即 FAIL）；"想起…；想起…"排比禁用。
   安全写法：每自然段 ≤2 个标注；地名/物品并列时拆段，不用顿号串联标注词。
5. **每章 ≥1400 汉字**（注意是纯汉字数）；留 ~5% 余量防删改后掉线。
6. 校验工具链：`python3 /tmp/check_novel_v2.py <书名>`（字数/漏词/行峰/裸英文/禁句）→
   `python3 check_literary.py --drafts <书名>` → `python3 agent_assemble.py <书名>` → `python3 verify.py`。
7. verify.py 全量对旧模板稿仍报 ~409 条历史错误，属旧稿遗留；只要新稿书名不出现在错误列表即达标。
8. **任务包按章分配表要先抄下来再动笔**：每章"缺席词"必须整章绝不出现英文词形（032 每章缺席 4 词），
   写完用脚本比对 per_chapter 与 all_words 求差集逐章查泄漏。

## Hardware / 护卡（Windows 7900 XTX 路线，仅切换本地 LLM 时参考）

见 git 历史 `QUEUE_STATUS.md` 旧版本与 `_start_llama_gentle.ps1`。

## How to resume（本机 AI 模式）

```bash
# 1. 读取下一批清单
cat docs/ai漫剧/_llm_work/batches/batch_h_02.txt
# 2. 按 WRITING_GUIDE.md v2 逐章创作 → agent_drafts/<书名>.chNN.md
# 3. 校验+组装+验收+登记+提交（同上一节工具链）
```

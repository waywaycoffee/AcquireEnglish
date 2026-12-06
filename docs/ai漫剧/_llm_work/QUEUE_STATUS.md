# Literary rewrite queue status

Updated: 2026-12-06 13:47

## Current process

- **batch_h_02 进行中：5/6 完成**（032/033/034/035/036 已验收，037_穿越_回到的灯 进行中）
- **WebNovelBench 打分闭环进度**：
  - 032：已出分（另一运行实例补打，见 scores/）——percentile 见其 score.json
  - 033：已出分（另一运行实例补打，judge=deepseek-chat）
  - 034：percentile=64.08，verdict=PASS（弱项：修辞、对白独特性，建议见 score.json）
  - 035：初版 percentile=0.35 → LOW → 已按 weak_dims 全书重写 → percentile=93.91，PASS_HIGH（重写 attempts=1，队列已 resolved）
  - 036：percentile=91.20，verdict=PASS_HIGH
- 下一步：**037_穿越_回到的灯**（39–40 词/章，B2，cap 40——注意 check_literary 按每行全部【统计，≥4 判高密，须保证每行 ≤3 个标注）
- 本机模式：无本地 LLM，由 AI 按 `_llm_work/WRITING_GUIDE.md` v2 直接创作

## 本轮创作经验（给下一轮的自己/子代理）

1. **标注形态铁律**：首现词一律 `【word 释义】`，复现词一律 `word【释义】`，逐字照任务包 `mark` 字段。
   注意 check_novel 的「行峰」只统计首现标注；check_literary 统计一行内全部 `【`（含复现），
   两边都要看——硬指标全过仍可能被 check_literary 判 FAIL，需把每行标注总数压到 ≤2。
2. **每章词数上限 30 按核心词池(34)算**：本章词表没有的词不能以任何形式出现在正文
   （连未标注的英文单词也不行，033 曾混入 urgent/wallet/opinion 被 agent_assemble 打回）。
   写完用脚本比对 per_chapter 与 all_words 求差集逐章查泄漏。
3. **verify.py 的「标注叠加」**= 正文中出现 `】\s*【` 相邻标注（如 nephew【侄子】【remind 提醒】），
   两个标注之间必须隔着文字。
4. **同词每章只标一次**；已出现过的词再用时写纯中文释义。
5. **文学性口径**：一行 ≥4 标注即高密行（≥3 判 FAIL）；高密行 + 顿号≥2/分号≥2/清单信号词 = 真清单行。
   安全写法：每自然段 ≤2 个标注；并列内容拆段，不用顿号串联标注词。
6. **每章 ≥1400 汉字**（纯汉字数）；留 ~5% 余量防删改后掉线。
7. 校验工具链：`python3 /tmp/check_novel_v2.py <书名>` →
   `python3 check_literary.py --drafts <书名>` → `python3 agent_assemble.py <书名>` → `python3 verify.py`。
   verify.py 全量对旧稿仍报 ~409 条历史错误；只要新稿书名不出现在错误列表即达标。
8. **写作时不要把草稿笔记写进正文文件**（033 两章曾混入作者占位残句，靠 grep 清理）。
9. 任务包 JSON 很长（1600+ 行），先用脚本提取逐章 mark 清单再动笔，不要整读。

## Hardware / 护卡（Windows 7900 XTX 路线，仅切换本地 LLM 时参考）

见 git 历史 `QUEUE_STATUS.md` 旧版本与 `_start_llama_gentle.ps1`。

## How to resume（本机 AI 模式）

```bash
# 1. 读取下一批清单
cat docs/ai漫剧/_llm_work/batches/batch_h_02.txt
# 2. 按 WRITING_GUIDE.md v2 逐章创作 → agent_drafts/<书名>.chNN.md
# 3. 校验+组装+验收+登记+提交（同上一节工具链）
```

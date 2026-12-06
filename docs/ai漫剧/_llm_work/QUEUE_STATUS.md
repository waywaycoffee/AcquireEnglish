# Literary rewrite queue status

Updated: 2026-12-06 17:45

## Current process

- **batch_h_04 进行中：2/6**（047/048 本机收官；049/050/051/053 待做）
- **rewrite_queue 处理：041 重写完成**（37.56→99.77 PASS_HIGH，弱项清零：固定 1 主角（陈树）+2 配角（蒋小满/老韩）贯穿 8 章、孔雀叼牌反转、对白逐角色重写）。剩 pending：030（61.93）、034（64.08）
- 经验（041 小词池书）：词池仅 11 词、每章 9–10 标注时，漏标主因是"写了对应中文却忘嵌标注"；每章写完按 mark 精确串 count 校验比肉眼可靠
  - 047：percentile=99.98，PASS_HIGH（接管上一实例断点：草稿与组装已完成但未打分/未登记/未提交，本轮补齐全流程）
  - 048：percentile=99.88，PASS_HIGH（全新创作，全 8 章一次过；本章 34 词：ch4 缺 beeves/cloths/farmer/injure、ch5 缺 bricks/county/fridge/insect、ch7 缺 camera/devote/hanged/labour、ch8 缺 cancer/dialog/heater/lately——按 JSON 矩阵核对，勿凭记忆）
  - 注意：books/ 下 048/049/050/051/053 存在 12-05 前旧版文件但均未验收登记（verify 报错），属历史废稿，按新管线重做，组装时直接覆盖
- **WebNovelBench 打分闭环进度（batch_h_03）**：
  - 038：percentile=99.91，PASS_HIGH
  - 039：percentile=99.65，PASS_HIGH
  - 040：percentile=100.0，PASS_HIGH
  - 041：另一实例完成，score=37.56 PASS（其 books/*.md 含泄漏的思考文本，信息记录，未在本轮修复范围）
  - 042：percentile=100.0，PASS_HIGH
  - 044：硬检查/文学性/组装/verify 全过；judge 第 6 章输出缺标签导致打分失败（按规则未重试），**未出分**，score.json 不完整（缺 ch6）
- 本轮经验：一次写完 8 章后，ch6–8 词表里 `first=False` 全为复现形态；任务包池 22 词、每章 19/20 词，
  每词恰好缺席 1–3 章，缺章词（camera 缺 ch7、canada/farmer 缺 ch8、by sea/dollar/helmet 缺 ch6 等）
  绝不能出现在对应章（含裸英文）。judge 失败章按规则跳过不重试，交由后续轮次补打。
- 下一步：按 books_catalog 差集开新批次（batch_h_04 或 equivalent）；开写前先查 rewrite_queue.json 是否有 pending
- 本机模式：无本地 LLM，由 AI 按 `_llm_work/WRITING_GUIDE.md` v2 直接创作

## 本轮新增经验（037）

1. **agent_assemble 的每章上限按"出现的核心词去重数"算**：本章词表外的复现词（哪怕标注规范）也会计入，
   超 cap 40 即 FAIL。修复方式：把多出的标注句改成纯中文表述（如 canyon【峡谷】→峡谷），
   删前先核算该词剩余跨章数 ≥7。
2. 逐句扩写补词时易产生重复句残渣（同句连写两遍/三遍），交稿前用 10–12 字滑动窗口
   自查段内重复片段（037 ch4–ch6 共清出 5 处）。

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

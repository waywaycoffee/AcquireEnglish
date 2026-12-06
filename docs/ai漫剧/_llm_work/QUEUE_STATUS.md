# Literary rewrite queue status

Updated: 2026-12-06 20:40

## Current process

Updated: 2026-12-06 20:40

- **batch_h_05 进行中：1/6**（054 收官；055/056/057/058/060 待做）
- **054 首创新书 97.69 PASS_HIGH（弱项无）**：重生·省博物馆书画修复师沈砚秋回到 2016 年《寒江帖》送展前夜，反制师弟孟叙与海外姑父的调包局（反转：判他"有罪"的鉴定会主笔收过姑父顾问费；侄子纪澄反水作证；工党回流法案促成散页公示）。主线证据链：恒温柜断电日志（itself）、蛀孔坐标、托架螺丝、支票票号流水对账。
  - 写作教训：34 词池全复现章（ch3/ch8）最容易把"本章缺席词"顺手标进正文——ch3 漏进 county【郡】、ch8 漏进 museum【博物馆】，agent_assemble 按英文 token 计数（不管有无标注）判 31>30；写完每章要用"缺席词=词池−本章清单"逐个 grep 英文 token。
  - 首现章（ch1/ch2）批量把首现式写成复现式是大头，写完先跑 mark 精确串 count，再跑 word【释义】→【word 释义】批量转形。
  - 检验记录类段落是"清单行"重灾区（分号串 3+ 标注被判 FAIL），务必拆段改叙述式。
- **051 打分放弃补跑**：第三轮评委调用 ch6 仍缺 <修辞手法评分> 标签（连续三轮同一章，非长度问题），按不重试规则停止；score.json 保持缺 ch6 的不完整状态，051 未进定量归一、未登记 rewrite_queue。后续如需，可对 ch6 略删改后整书重评。
- **rewrite_queue 4/4 resolved 保持**（035/041/030/034），无 pending、无锁定；batch_h_04 6/6 收官。
- **验证过的流程**：check_novel_v2 → check_literary → 标注重复/超纲/缺席词自查 → agent_assemble → verify → webnovel_score --judge → 签名/队列/进度登记 → 精确 git add + commit + push
- 下一步：batch_h_05 剩 055_逆袭_第七名最后一页 / 056_重生_回到之后 / 057_重生_考试前一晚以后 / 058_职场_第一课的规则 / 060_校园_同桌之后；开写前先取任务包逐章 mark 清单。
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

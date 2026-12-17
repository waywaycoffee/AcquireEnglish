# 百度网盘英语试卷入库工作记录

记录 2026-12-15 ～ 12-16 期间，把百度网盘同步到移动硬盘的英语试卷 PDF 自动拆卷、写入本机试卷库的工作过程、当前结果和遗留事项。

本地试卷库目录：`/Volumes/HIKVISION/AcquireEnglish/处理结果`（移动硬盘 `HIKVISION`，exFAT）。
源目录：`/Volumes/HIKVISION/AcquireEnglish/英语资料`。

## 1. 当前结果

| 项目 | 数值 |
| --- | --- |
| 源目录 PDF | 2 份（KET 目录为空） |
| 题库题目 | 197 题 |
| 可自动判分 | 67 题（四年级 49 / 144，雅思 18 / 53） |
| 四年级分卷 | 21 卷，其中 20 卷挂了参考答案 |
| 随机练习池 | 67 题 |

已入库资料：

- `26秋季学霸提优大试卷 英语人教四年级.pdf`：71 页扫描件，无文字层，一页 PDF 是 3～4 页书页拼版；拆出 21 卷、144 题，全部 `needs_review`（人工/整组核对后才可判分）。
- `IELTS/IELTS Academic 阅读官方样题和答案.pdf`：46 页，有文字层；拆出 53 题，18 题带官方答案可判分，35 题待复核。

输出文件（都在 `处理结果/` 下）：

- `试卷库.html`：索引页，含每份资料的卷数、页数、题数、可判分/待复核数，以及分卷目录深链。
- `papers/<试卷>.html`：离线答题页；按卷分节，卷标题下有「本卷参考答案（扫描件识别）」折叠块。
- `questions.jsonl` / `papers.jsonl` / `manifest.jsonl` / `corpus.jsonl` / `practice.html`。
- 夜间作业目录 `夜间拆题-20261215/`：`bin/vision-ocr`、`pages/`（整页 + 分栏 PNG）、`ocr/`（整页 + 分栏 txt）、`ingest.log`、`runner.log`、`report.json`、`复核记录.txt`。

## 2. 处理管线与文件

全部代码在 `tools/netdisk/`：

| 文件 | 作用 |
| --- | --- |
| `vision_ocr.swift` | macOS Vision 本地 OCR。只传 `["zh-Hans"]`，`usesLanguageCorrection=false`；已有 txt 的图会跳过，可续跑 |
| `night_ingest.py` | 编排器。找 PDF → 文字层优先 `split_booklet`，否则渲染分栏 + OCR → `scan_paper.extract`；写原卷旁 `.questions.jsonl`；调 `english_materials.prepare()` 重建；每轮检查新文件，到 `--until` 退出 |
| `scan_paper.py` | OCR 文本 → 客观题。按「考试时间：xx 分钟」「专项突破提优卷」标题切卷；OCR 纠错；括号二选一填空转 `choice_pair`；听力分节识别（含「听两遍」）；发音/单选类无题干用大题要求兜底 |
| `answer_book.py` | 答案页切块：按卷名切出【听力答案】【笔试答案】，挂 `paper_reference`；`verify_groups()` 对题号、选项、答案完整一致的笔试单选整组核准 |
| `verified_answers.py` | 已核准答案独立存到原卷旁 `.verified-answers.jsonl`，绑定原卷 SHA-256；重拆时只恢复卷/题号/题干/选项/材料完全一致的唯一题 |
| `review_batch.py` | 批量复核入口：保留已核准答案 + 整组核准 + 重建试卷库 |
| `english_materials.py` | 生成 `questions.jsonl`、`papers.jsonl`、答题页、`practice.html`、`试卷库.html` |
| `ielts_reading.py` | 雅思阅读 7 类题型解析，仅整组题号与官方答案一一对应才写入 |
| `README.md` | 使用说明（含夜间批量拆卷、批量复核、launchd 限制） |

## 3. 关键实现与踩坑

### 3.1 OCR 语言

Vision 同时传 `["en-US","zh-Hans"]` 会输出乱码，实测复现；只传 `["zh-Hans"]` 识别中英文混排正常。已有 txt 不再重识别，便于断点续跑。

### 3.2 拼版切栏

这本教辅一页 PDF 是 3～4 页书页拼在一起：

- 第 2–53 页为 3 栏（每栏一页书），第 54–70 页为 4 栏（2 列 × 2 页）；
- 整页送 OCR 会把相邻页同一行文字串在一起，题干/选项错乱；
- `page_columns()` 用 110dpi 灰度图统计每列墨迹密度，找竖向空白缝隙（`ink<0.004`，连续 ≥ 2 像素，按 0.05 聚类），120 张左右拼版页里 50 页 3 栏、18 页 4 栏，封面/版权页 1 栏；
- 分栏后每栏按 300dpi 裁剪渲染为 `page-XXX-cN.png`，再逐栏 OCR，按栏顺序拼文本；旧的 200dpi 整页图与整页 txt 保留做兜底。

### 3.3 答案页

此前以为扫描件没有答案页，实际书末 PDF 第 54–70 页（书页 151 起）是 4 栏排版的【听力材料】【听力答案】【笔试答案】。

- `answer_book.blocks()` 从首个答案/材料标记所在页开始按卷名行切块；
- 用卷名做键：`Unit 4 素养达标（A卷）` → `U4A`，`期中能力提优（B卷）` → `MIDB`，`专项突破提优卷（二）` → `Z二`，`期末真题优化卷（一）` → `QP一`，`期末趋势创新卷（一）` → `QT一`；
- 书末第一块卷名 OCR 花掉（`（，蒸养达保（A卷）`），按相邻已知卷的位置唯一候选补配；
- 21 卷中 20 卷匹配到参考答案；最后一卷「期末统考 综合优」在答案页没有对应卷名，未挂；
- 答案只挂 `paper_reference` 展示，**不写 `answer`、不降 `needs_review`**，因为答案页 OCR 有噪声、分节编号缺失；宁可少判分也不误判。

### 3.4 自动判分的边界

`answer_book.verify_groups()` 只核准同时满足以下条件的笔试单选整组：

- 大题标题能识别成「九单项选择。（8分）」这种“编号 + 单项选择 + 分值”；
- `paper_reference` 的【笔试答案】里恰好有该大题号 + 1..N 的答案序列；
- 本组题号集合正好是 1..N；
- 每题是 `choice` 类型、题干含 `____`、选项字母连续完整、答案字母在选项内；
- 已被人工核准且答案不同的题会阻止整组通过。

不满足的题保留 `review_reason`。人工复核后的结果写入 `.verified-answers.jsonl`，重拆/重建不会丢。

### 3.5 填空、听力与跳过的题

- 括号二选一填空（如 `（sweep/cook）`）转成 A/B 两选项题 `choice_pair`，带三道过滤闸（括号成对、无残留 `/`、`____` 不落在句号后）。
- 听力题跳过（无音频）；分节标题被切碎时要靠「听两遍」这类词判断听力，已加入 `LISTENING`。
- 约 760 道题的选项不完整或不是客观题，被跳过并记入 `issues`。

### 3.6 守护进程

- `~/.acquireenglish/night-ingest/runner.sh` 是看门狗：`while true` 里跑 `caffeinate -i python tools/netdisk/night_ingest.py ... --until 08:00 --interval 10`；异常退出 30 秒后重启，正常走到 08:00 且本机时间为 8–20 点则收尾退出。
- 启动：`nohup bash ~/.acquireenglish/night-ingest/runner.sh >/dev/null 2>&1 </dev/null &`
- 停止：`pkill -9 -f "runner.sh"; pkill -9 -f "night_ingest.py"`
- **不要改用 LaunchAgent**：`launchctl submit` 拉起的进程访问 `/Volumes/HIKVISION` 报 `Operation not permitted`（macOS 可移动卷 TCC 限制），plist 已改名为 `~/Library/LaunchAgents/com.acquireenglish.netdisk-night-ingest.plist.disabled`。
- 本机时区 +0800，`--until 08:00` 按本机时间判断。

## 4. 常用命令

```sh
# 编译 OCR（首次或 vision_ocr.swift 变动后自动触发）
xcrun --sdk macosx swiftc -O -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  -target arm64-apple-macosx15.0 -module-cache-path <job>/module-cache \
  tools/netdisk/vision_ocr.swift -o <job>/bin/vision-ocr

# 跑一轮夜间拆卷（前台调试用，去掉 --until 可只跑一轮）
services/api/.venv/bin/python tools/netdisk/night_ingest.py \
  --source "/Volumes/HIKVISION/AcquireEnglish/英语资料" \
  --output "/Volumes/HIKVISION/AcquireEnglish/处理结果" \
  --job "/Volumes/HIKVISION/AcquireEnglish/处理结果/夜间拆题-20261215" \
  --until 08:00 --interval 10

# 批量复核并重建试卷库
services/api/.venv/bin/python tools/netdisk/review_batch.py \
  "/Volumes/HIKVISION/AcquireEnglish/英语资料" \
  "/Volumes/HIKVISION/AcquireEnglish/处理结果"
```

Python 环境用 `services/api/.venv/bin/python`（含 pymupdf、PIL、numpy）；系统 `python3` 没有 pymupdf。

## 5. 相关提交

```
e7025f58 Add overnight paper ingestion pipeline for scanned English exam PDFs
17bb5a61 Document night ingest watchdog and launchd volume limitation
6713eb41 Split scanned booklets into individual papers
c2d22909 Convert bracketed two-choice blanks into answerable questions
b01015af Keep page counts in the catalog when a sidecar already holds the questions
5b9e1f23 netdisk: 拼版扫描页按栏切分后 OCR，避免多栏串行
9a2f81ca netdisk: 从扫描件答案页抽取逐卷参考答案并挂到答题页
aafac078 netdisk: 听力分节识别补听两遍，发音选择题用大题要求兜底题干
eb25a3ff netdisk: README 补分栏 OCR 与参考答案说明
0531ca83 Preserve verified exam answers and batch review complete groups
```

## 6. 待办与限制

- **没有更多试卷可入库**：截至 2026-12-16 晚，移动硬盘 `英语资料` 里仍只有上述 2 份 PDF，`KET/` 为空。百度网盘客户端 GUI 自动化点击不稳定（点文件夹后页面回跳、截图不刷新），无法用脚本可靠下载；网盘容器目录访问被拒。需要手动把试卷下载/拷贝到 `/Volumes/HIKVISION/AcquireEnglish/英语资料/`，守护进程下一轮会自动接力。
- 四年级还有 95 题待复核（多为题干/选项 OCR 噪声、缺选项、阅读任务题无完整短文）。复核结果写入 `.verified-answers.jsonl`。
- 部分卷名识别有截断/误判（如「期末统考 综合优」），对应答案块未匹配。
- 扫描卷的答案页 OCR 文本只作展示参考，可能含错字（如 `doctor; nurse` 粘连、选项字母错位）。
- 本地题库未导入线上 App 的 `services/api/data/exam_packs/`（需要另行决定是否导入）。
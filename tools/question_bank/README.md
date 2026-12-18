# 剑桥题库工具（独立验收）

KET / PET / FCE 题库的样本结构、结构校验与逐项校对台账。与 `tools/cambridge/papers.py` 解耦：这里的期望值来自 `spec.py`（手工转写自 `cambridge_catalog.dart`），解析结果只作为被检查的候选，不能充当预期值。

## 为什么单独一套

`papers.py` 的 `definition()` 同时承担"生成"和"答案来源"两个角色。若用它自己的输出核对它自己，错误会自洽。本目录改成：

- `spec.py`：47 个 Part 的题型顺序、题量、选项宽度（KET 14 / PET 16 / FCE 17）。
- `catalog_audit.py`：回读 Dart 目录，逐字段比对 `spec.py`，防止转写漂移。
- `validate.py`：检查索引结构、套数、模式、答案字母范围、媒体命名、重名与重复题页。
- `items.py`：每个 Part 的校对记录（来源摘要、页码、区域、共用材料、题干选项、接受的答案变体、音轨区间、主观题要求、校对结论）。
- `audit.py`：汇总两个门槛并输出报告。

## 门槛

| 门槛 | 含义 | 当前 |
| --- | --- | --- |
| 结构 | 16 套、58 份分卷、47 个 Part 与目录一致，答案与模式自洽 | 47/47 |
| 47 题型标准样本 | 每个 Part 至少一组真实授权原卷/答案/音轨/原文逐项核对通过 | 47/47（KET 14、PET 16、FCE 17） |
| 逐套逐 Part 校对 | 每个套卷的每个 Part 都有 `passed` 记录，逐项对照原卷 | 0/248 |

结构通过只说明数据成形，不说明答案对。批量拆题、入库与发布以“47 题型标准样本”门槛为入口，由 `batch.py` 强制检查；全部 248 个套卷 Part 的校对记录仍需后续逐套补齐。

## 剑桥解析与 47 题型样本验收

| 文件 | 作用 |
| --- | --- |
| `cambridge_parse.py` | 解析原卷与答案 PDF 文本层：Part 页跨度、跨页材料、题号与题页定位、选项检测、答案变体、字数限制、口语时长、听力音轨与原文结束页 |
| `ocr_backend.py` | PaddleOCR-VL 封装（扫描页 OCR、版面块转 PDF 点坐标），记录第三方许可证元数据；懒加载，CPU 推理很慢，按需单页调用 |
| `fixtures/specimens_47.json` | 47 个 Part 的独立预期值：原卷/答案/原文 SHA-256、页码、题号、题页、选项数、答案原文、字数/分钟、音频文件与时长；不含题干正文、原文或原卷 |
| `specimens.py` | 逐项验收并生成 JSON/Markdown 报告；缺原件、校验失败或未验证均不计通过 |
| `extractor.py` | 从解析版面提取题干、选项、选项库（匹配题）、共用材料、主观题要求；图片题如实标注页码引用，不编造文本 |
| `bank_store.py` | SQLite 题库（papers/parts/questions/media/audio_links/review_queue/ingest_runs），单事务写库并逐字段回读校验，失败回滚 |
| `batch_processor.py` | 批量处理：按级别/套卷/分卷/Part 与题号关联跨页材料、答案、变体、音轨与原文；缓存隔离/哈希去重/扫描件转复核/断点续跑；仅校验并回读成功后计入库 |
| `batch.py` | 批量入口门槛：仅当报告 `total=47` 且 `passed=47`、无失败/阻塞时放行；`--execute` 执行真实解析、校验、入库与复核任务 |
| `oss_publish.py` | 复用 `tools/cambridge/papers.py` 生成索引与媒体；按内容哈希增量上传、逐对象回读、索引最后写入并校验；默认不覆盖既有 FCE 索引 |
| `reports/specimens_report.md` | 本次 47/47 验收报告存档（JSON 版同目录） |
| `reports/batch_report.md` | 真实批量入库、去重、复核与 OSS 发布脱敏报告（JSON 版同目录） |

第三方组件（详见 `ocr_backend.py` 的 `THIRD_PARTY`）：

- PaperCutter-VL：MIT，commit `8838a5fd432de9e37b0ce7bdc7b47b3bdad88326`；仅参考/预留其题目级 JSON 字段，尚未接入其 LLM 抽取阶段。
- PaddleOCR：Apache-2.0，`paddleocr 3.8.0` + `paddlepaddle 3.3.0`（CPU），PP-DocLayoutV2 + PaddleOCR-VL 权重，`pipeline_version="v1"`；已在开发机对 FCE Reading 第 2 页单页实跑通过，尚未对全部样本启用 OCR。

真实样本与验收命令（样本在 `.tmp/cambridge/samples`，不入 Git；需 Python 内置 `pymupdf`、`mutagen`）：

```powershell
# 47 题型逐项验收（真实授权样本）
python -X utf8 -m tools.question_bank.specimens --samples .tmp/cambridge/samples --out .tmp/cambridge/acceptance

# 批量入口门槛与真实入库（--execute；不带 --execute 仅演练计划）
python -X utf8 -m tools.question_bank.batch --samples .tmp/cambridge/samples --inventory .tmp/cambridge/samples/inventory.json --report .tmp/cambridge/acceptance/specimens_report.json --work-dir .tmp/cambridge/batch_v2 --db .tmp/cambridge/batch_v2/bank.sqlite --execute

# 断点续跑：同一 --work-dir/--db 再跑一次，已完成的套卷凭 state.json 跳过，只重试未完成项
python -X utf8 -m tools.question_bank.batch --samples .tmp/cambridge/samples --inventory .tmp/cambridge/samples/inventory.json --report .tmp/cambridge/acceptance/specimens_report.json --work-dir .tmp/cambridge/batch_v2 --db .tmp/cambridge/batch_v2/bank.sqlite --execute

# OSS 增量发布（在已配置项目 .env 的运行环境中执行；KET/PET 发布，保护既有 FCE 索引）
python -X utf8 -m tools.question_bank.oss_publish --samples .tmp/cambridge/samples --work-dir .tmp/cambridge/publish-work --levels ket pet --preserve-existing fce

# 解析、验收、门槛与批量/OSS 流水线单测
python -X utf8 -m unittest discover -s tools/question_bank -p "test_*.py"
```

已知差异：`papers.py` 中口语页多借用其他文件或为空，实际原卷页码以解析结果为准（KET P1 `[2,3]`/P2 `[4,5]`；PET P1 `[4,5]`/P2 `[6,7]`/P3–4 `[8,9]`；FCE P1 `[1]`/P2 `[2,3,4]`/P3–4 `[5,6]`）。KET/PET 听力为整卷单文件 MP3，无逐题时间戳；FCE 为 11 个分段文件（Part1 `fce-00..07`、Part2 `fce-08`、Part3 `fce-09`、Part4 `fce-10`）。FCE 听力原文取自授权教材 `B2 First for Schools Handbook.pdf` 第 60–63 页。

## 用法

```powershell
# 1. 结构核对（候选定义，不需要原卷）
python -X utf8 -B -m tools.question_bank

# 2. 结构核对（线上已发布索引，需先下载 fce.json 等）
python -X utf8 -B -m tools.question_bank --levels fce --index-dir .tmp/cambridge/check

# 3. 生成待校对台账（每套每 Part 一份，状态 pending）
python -X utf8 -B -m tools.question_bank --init-records .tmp/cambridge/records

# 4. 带台账复查
python -X utf8 -B -m tools.question_bank --records .tmp/cambridge/records

# 5. 流水线计数台账（发现/解析/去重/缺失/入库/发布/可访问）
python -X utf8 -B -m tools.question_bank --records .tmp/cambridge/records --pipeline .tmp/cambridge/pipeline.json

# 6. 单测
python -X utf8 -B -m unittest tools.question_bank.test_spec tools.question_bank.test_validate tools.question_bank.test_items tools.question_bank.test_pipeline

# 7. 只核对目录转写
python -X utf8 -B -m tools.question_bank.catalog_audit
```

退出码：`0` 两个门槛都通过；`1` 仍有缺项或错误（报告照常写出）。

## 记录格式

文件名 `<code>.<paper>.<part>.json`，`code` 为 `ket`、`ket2` … `fce4`。核心字段：

```json
{
  "schema": 1, "level": "ket", "code": "ket2", "paper": 1, "part": 1,
  "source": {"inventory_path": "…/KET阅读.pdf", "sha256": "…",
             "answer_key_path": "…/答案.pdf", "pages": [14, 15]},
  "shared_material": ["notice-1"],
  "items": [{
    "number": 1, "page": 14, "region": [60, 100, 540, 130],
    "stem": "What does the notice say?", "options": ["A", "B", "C"],
    "accepted": ["B"], "audio": null, "subjective": null,
    "proofread": {"result": "passed", "by": "codex", "at": "2026-12-18"}
  }],
  "proofread": {"status": "passed", "by": "codex", "at": "2026-12-18"}
}
```

- `pending` 记录只校验形状，允许证据为空；`passed` 记录会全量校验页码、区域、选项数量、答案变体、音轨顺序和字数要求，且每个题目的 `proofread.result` 必须是 `passed`。
- `accepted` 用 `/` 分隔可接受答案，例如 `"colour/color"`、`"didn't/did not turn up"`；选择题只能填本题打印出的选项字母。
- 听力题必须给 `audio`：`{"file": "ket2-listening-1.mp3", "start": 12.0, "end": 55.5}`，同 Part 内按题号递增，不允许重叠。
- 写作/口语题给 `subjective`：`{"min_words": 25, "max_words": null, "requirement": "…"}`，口语另需 `seconds`。
- 跨页材料、PET 讨论图等共用素材登记在 `shared_material`，题目通过同名键引用。

## 流水线台账

`pipeline.json` 按素材文件记录流转阶段（一个文件一条，`inventory_path` 去重），验收报告据此汇总七类计数：发现、已解析、去重、缺失、入库、发布、可访问。条目只存来源、阶段和备注，不存题目内容；台账在 `.tmp/` 下，不随 Git 同步。

## 边界

- 只读 `spec.py` 与记录文件，不改 `papers.py`、移动端代码或线上索引。
- 不下载整本 PDF；样本按需取单页，扫描件走 OCR 后仍要人工比对。
- 音视频不入 APK，媒体只按哈希引用。

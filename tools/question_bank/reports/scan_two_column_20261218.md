# 扫描卷双栏选项恢复阶段报告（2026-12-18）

## 结论

- 基线分支：`codex/cambridge-question-bank-handoff`，核查时本地 HEAD 与 `FETCH_HEAD` 均为 `38c411e4750446843519a6eff90ff47ec1b406f7`。
- 本阶段仅修改扫描 OCR 抽取器与对应单元测试；未提交原卷、音频、OCR 缓存、密钥或 `.tmp` 运行库。
- 当前完整工作区 `tools.question_bank` 测试：**129/129 通过**；其中包含另一项尚未提交的 `library_import.py` 并行改动及其测试。与本提交直接相关的 `test_scan_extract` 和 `test_batch_processor` 共 **18/18 通过**。
- 新增能力：对“左材料 + 右 A/B/C 选项”的扫描页按 OCR 行框坐标分栏；仅当题号区间、选项标签和选项文本完整时覆盖通用抽取结果，并记录 `ocr_two_column_recovered`。无法完整恢复时仍保留 `ocr_options_incomplete` 与原页引用，不把占位内容当作已核对选项。

## 8 套 KET/PET 隔离候选库复跑

运行目录：`.tmp/cambridge/run_ketpet8_v3/`（本地候选 SQLite，不覆盖历史库，未发布 OSS）。

| 指标 | 数量 |
|---|---:|
| papers | 28 |
| parts | 120 |
| 客观题行 | 448 |
| 主观任务行 | 40 |
| 音频关联 | 200 |
| 来源 PDF 哈希 | 24 |
| 音频哈希 | 36 |
| sets complete / blocked | 8 / 0 |

上述数量表示批处理事务写入和回读的候选行；由于仍有开放 OCR 复核项，不等同于 448 题均已人工验收或可直接发布。

## 开放复核分类

| 原因 | 首轮 | 双栏修复后 |
|---|---:|---:|
| `ocr_options_incomplete` | 155 | 124 |
| `ocr_two_column_recovered` | — | 31 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 11 | 11 |
| 合计 | 326 | 326 |

`ocr_two_column_recovered` 是坐标重建痕迹，不是人工核对通过标记。`ocr_key_crosscheck_missing` 表示答案页 OCR 未确认独立定义答案；当前答案值来自既有题目定义，仍需按原答案页闭环。`ocr_anchor_recovered` 表示题号位置经过插值或恢复，也不能视为锚点已人工确认。

## ECS 只读快照

核查时间：2026-12-18 22:16（CST）。

- `batch_wal.py`、导入子进程与搜索进程均存活；未重复启动、未终止进程。
- `library.sqlite`：stored 861、queued 4513、active 3、retry 3、excluded 13。
- 资产：PDF 589、音频 123。
- 3 条 retry 均为 attempts=1 的超时类记录，由既有退避/批处理轮次处理。
- `search.sqlite` 表结构与 FTS 数据文件存在且在更新。

## 增量二：横排共用选项库

后续 v5 隔离复跑增加了 KET Part2 一类“裸 A/B/C 列 + 页首共用人物/材料标题”的坐标恢复，并兼容 OCR 小写或重复标签（如 `c`、`Cc`）。

| 原因 | v3 | v5 |
|---|---:|---:|
| `ocr_options_incomplete` | 124 | 99 |
| `ocr_two_column_recovered` | 31 | 33 |
| `ocr_shared_option_bank_recovered` | — | 23 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 11 | 11 |

v5 仍为 28 papers、120 parts、448 客观题行、40 主观任务行、200 音频关联；开放复核总数仍为 326，因为恢复动作本身也保留为可审计标记。抽查 KET3 Part2 q8–q13 已映射为 `A=Frank`、`B=Marc`、`C=Ivan`，共用人物长文仍保存在 Part 级 `material_pages`；q7 等同业首行题号粘连问题仍保留 `ocr_options_incomplete`，未标记通过。

当前完整工作区 `tools.question_bank` 测试为 **130/130 通过**，其中包含另一项未提交的 `library_import.py` 并行改动及其测试；本增量直接相关的 `test_scan_extract` 为 7/7 通过。

## 未完成边界

- 剩余选项缺失集中在匹配题、图片/图形选项、跨页选项及部分 OCR 严重丢字页；需要按题型增加坐标/图像裁剪策略或疑难页二次 OCR。
- 37 条答案页证据缺失、123 条锚点恢复和 11 条题干可疑项未闭环前，不应将该候选库作为“已逐题验收”的正式发布库。
- 本机无 OSS 凭据；本阶段未执行 OSS 上传、公网索引更新或 App 线上发布。

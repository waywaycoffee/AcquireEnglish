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

## 增量三：听力匹配词库与并发 OCR 实测

v8 增加 KET Listening Part5 一类“左侧人物/类别 + 右侧 A–H 共享词库”的整页匹配恢复。恢复器要求标签按 A–H 连续、每个选项文本非空且去重合理，并清理答案括号和页脚页码；成功时写入 `ocr_shared_matching_bank_recovered`，不把恢复标记等同于人工验收。

| 原因 | v5 | v8 |
|---|---:|---:|
| `ocr_options_incomplete` | 99 | 84 |
| `ocr_shared_matching_bank_recovered` | — | 15 |
| `ocr_two_column_recovered` | 33 | 33 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 11 | 11 |

v8 仍写入 28 papers、120 parts、448 条客观题候选行、40 条主观任务和 200 条音频关联；开放复核总数仍为 326，因为 15 条恢复痕迹也进入审计队列。回读 ket4/ket5/ket6 Listening Part5 各首题，A–H 选项分别为运动、活动和形容词词库，题干中的空答案框/OCR 括号噪声已清理；ket5 q22 等题号锚点或人名识别异常仍保留复核，未标记通过。

DirectML 并发小批实测：内存恢复后物理可用约 15.6GB、提交余量约 10.8GB；2 个 worker、每个 2 线程并行处理 ket4 reading/listening，分别为 10 页 5.9 秒和 6 页 3.3 秒，启动时提交余量最低约 9.6GB。未终止用户进程，未修改驱动或系统设置。

实验性 DML 覆盖层没有作为默认解析缓存：ket3/ket4 小批 v6 中选项缺失为 73、锚点恢复为 39、题干可疑为 11，差于 Codex 坐标缓存同两套的约 21、20、6。原因是当前 DML 词框由行宽按字符比例估算，多栏和题号坐标精度不足。DML 缓存仅保留在 `.tmp/cambridge/ocr_dml`，用于疑难页二次草稿，不提交 Git。

ECS 只读快照（2026-12-18 22:38 CST）：`job.pid=645277`、`search.pid=645278` 均存活约 23 分钟；`stored 1192`、`queued 4182`、`active 3`、`retry 3`、`excluded 13`，资产 PDF 589、音频 433。未重复启动或打断远端进程。

当前完整工作区 `tools.question_bank` 测试为 **131/131 通过**；其中本增量直接相关的 `test_scan_extract` 为 8/8 通过。

## 增量四：PET 完形四选词矩阵与选项噪声收严

v15 新增 PET Reading Part5 一类“每题一行、A/B/C/D 固定 x 列”的矩阵恢复。恢复器先以标签清晰的行估计列中心，再按 y 行对齐单元格；只有四列均有非空短词项时覆盖通用抽取结果。针对 OCR 把首格误成 `=A`、`23) A`、`¢ light` 的情况，清洗题号、标签、前导符号和页脚页码；清理后仍夹带独立标签、等号/竖线噪声或跨句长文时，整题退回 `ocr_options_incomplete`，不写入噪声选项。

| 原因 | v8 | v15 |
|---|---:|---:|
| `ocr_options_incomplete` | 84 | 108 |
| `ocr_two_column_recovered` | 33 | 30 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_shared_matching_bank_recovered` | 15 | 15 |
| `ocr_option_matrix_recovered` | — | 16 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 11 | 10 |
| 开放复核合计 | 326 | 362 |

v15 仍为 28 papers、120 parts、448 条客观题候选行、40 条主观任务和 200 条音频关联；候选库位于 `.tmp/cambridge/run_ketpet8_v15/`，未上传 OSS、未更新线上索引。选项缺失计数上升不是回退：旧版把部分跨栏正文、残留标签或页脚噪声保留为“已恢复”候选；v15 将这些格项退回复核。抽查 pet3 q22–q23、pet4 q21–q26、pet5 q21–q26 和 pet6 q21–q26，矩阵词项与原页行对齐；pet6 q26 已恢复为 `forbidden / absent / curious / unknown`，未再带入上一行 `show`。

当前完整工作区 `tools.question_bank` 测试为 **132/132 通过**；本增量直接相关的 `test_scan_extract` 为 **9/9 通过**。

ECS 只读快照（2026-12-18 23:10 CST）：既有 `batch_wal.py` 与 `library_search.py` 进程仍存活，未重复启动或打断。来源状态 stored 1567、queued 3807、active 3、retry 3、excluded 13；素材 SHA 去重后资产 1376 个，资产对象与元数据对象均已完成上传后回读校验；搜索 docs 1377、errors 0。3 条 retry 为单次超时/连接超时，保留给既有退避轮次处理。

## 增量五：匹配题人名噪声清理与可疑标记收严

v17 对 mode 8 匹配题做两项保守清理：人名题干尾部的空答案框/括号噪声不再保留为题干；`Amy`、`Tom`、`Dan` 这类 2–3 字母短人名不再误报 `ocr_stem_suspect`。共享词库选项去掉前导下划线和波浪号噪声；若括号清理后得到空串，保留原“图片/版面试题”占位符，不把占位文本误判成有效题干。

| 原因 | v15 | v17 |
|---|---:|---:|
| `ocr_options_incomplete` | 108 | 108 |
| `ocr_two_column_recovered` | 30 | 30 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_shared_matching_bank_recovered` | 15 | 15 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 10 | 7 |
| 开放复核合计 | 362 | 359 |

v17 全新隔离目录复跑仍为 28 papers、120 parts、448 条客观题候选行、40 条主观任务和 200 条音频关联；候选库位于 `.tmp/cambridge/run_ketpet8_v17/`，未上传 OSS、未更新线上索引。选项缺失、答案证据缺失和锚点恢复计数未扩大，7 条题干可疑项仍需对照原页或二次 OCR。

当前完整工作区 `tools.question_bank` 测试为 **133/133 通过**；本增量直接相关的 `test_scan_extract` 为 **10/10 通过**。真实 17 套基线复跑为 62 papers、264 parts、1057 客观题、90 主观任务、445 音频关联，17 套完成、0 套阻断。

ECS 只读快照（2026-12-18 23:17 CST）：PID `645277`、`645278` 仍存活。来源状态 stored 1658、queued 3716、active 3、retry 3、excluded 13；素材 SHA 去重后资产 1459 个，资产对象与元数据对象均完成上传后回读校验；搜索 docs 1452、errors 0。

## 增量六：PET 长描述匹配题跨页双栏词库

v22 扩展 mode 8 共享词库恢复器：支持题干页与选项页跨页分布、左右双栏坐标聚类，以及标签与首行标题同栏的 OCR 行；裸标签兼容重复字母和尾部 `_`/`~`/`)`/`|` 噪声。匹配词库结果优先补齐双栏恢复器留下的占位项；正文内部 OCR 波浪号规范为连接号，避免把长描述误判成拼接标记。恢复成功仍只写入 `ocr_shared_matching_bank_recovered`，不代表人工验收。

| 原因 | v18 | v22 |
|---|---:|---:|
| `ocr_options_incomplete` | 108 | 93 |
| `ocr_two_column_recovered` | 30 | 30 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_shared_matching_bank_recovered` | 15 | 30 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 7 | 7 |
| 开放复核合计 | 359 | 359 |

v22 全新隔离目录复跑仍为 28 papers、120 parts、448 条客观题候选行、40 条主观任务和 200 条音频关联；候选库位于 `.tmp/cambridge/run_ketpet8_v22/`，未上传 OSS、未更新线上索引。PET Reading Part2/4 长描述匹配题已不再出现在 `ocr_options_incomplete` 复核簇；剩余选项缺失主要集中在听力图片三选一、Reading Part1 文本选项和零散四选一页面。

当前完整工作区 `tools.question_bank` 测试为 **135/135 通过**；本增量直接相关的 `test_scan_extract` 为 **12/12 通过**。

ECS 只读快照（2026-12-18 23:31 CST）：PID `645277`、`645278` 仍存活。来源状态 stored 1841、queued 3533、active 3、retry 3、excluded 13；资产 1621 个，对象 key 与元数据 key 均齐备并完成上传后回读校验；搜索 docs 1614、errors 0。3 条 retry 为单次超时/连接超时，保留给既有退避轮次处理。

## 未完成边界

- 剩余选项缺失集中在图片/图形选项、跨页或复杂栏目标题页，以及部分 OCR 严重丢字页；需要按题型增加坐标/图像裁剪策略或疑难页二次 OCR。
- 37 条答案页证据缺失、123 条锚点恢复和 7 条题干可疑项未闭环前，不应将该候选库作为“已逐题验收”的正式发布库。
- 本机无 OSS 凭据；本阶段未执行 OSS 上传、公网索引更新或 App 线上发布。

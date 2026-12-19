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

## 增量七：选项噪声清洗与离群标签分栏保护

v23 在抽取选项格时统一清理 OCR 竖线、括号位置标记、答案框/页码页脚和尾部孤立小写残词；v26 进一步规范内部空白，并在标签横坐标收集时丢弃最左侧离群单字母残词，避免其把双栏分栏阈值拉到左侧材料区。v24 是一次坏对比：分栏正则/阈值未调好，选项缺失由 90 升至 103、共享选项词库恢复由 23 降至 6，不采用该目录作为基线。

| 原因 | v22 | v23/v25/v26 |
|---|---:|---:|
| `ocr_options_incomplete` | 93 | 90 |
| `ocr_two_column_recovered` | 30 | 33 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_shared_matching_bank_recovered` | 30 | 25 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 7 | 7 |
| 开放复核合计 | 359 | 354 |

v26 全新隔离目录 `.tmp/cambridge/run_ketpet8_v26/` 仍为 28 papers、120 parts、448 条客观题候选行、40 条主观任务、200 条音频关联和 60 条来源文件；未上传 OSS、未更新线上索引。剩余 90 条选项缺失中，48 条为听力 Part1 图片三选一，文本 OCR 无法恢复图内选项；其余 42 条集中在 Reading Part1/2/3 与少量听力四选一，仍需对照原页裁图或二次 OCR。

当前完整工作区 `tools.question_bank` 测试为 **137/137 通过**；本增量直接相关的 `test_scan_extract` 为 13/13 通过。

## 增量八：PET Reading Part3 2×2 描述框恢复

v31 增加 PET Reading Part3 末题一类“两列两行”描述框的坐标恢复：OCR 丢失 A/B/C/D 标签时可用窄竖线标记定位；标签保留为 `Cc` 这类重复字母时按裸标签识别；单元格按左上 A、右上 B、左下 C、右下 D 聚合。恢复器只接受四格非空、去重且词数在阈值内的候选；候选仍标为 `ocr_two_column_recovered`，不是人工验收通过标记。

| 原因 | v26 | v31 |
|---|---:|---:|
| `ocr_options_incomplete` | 90 | 87 |
| `ocr_two_column_recovered` | 33 | 36 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_shared_matching_bank_recovered` | 25 | 25 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 7 | 7 |
| 开放复核合计 | 354 | 354 |

v31 全新隔离目录 `.tmp/cambridge/run_ketpet8_v31/` 仍为 28 papers、120 parts、448 条客观题候选行、40 条主观任务、200 条音频关联和 60 条来源文件；未上传 OSS、未更新线上索引。已从 pet3、pet4、pet5 Reading Part3 末题恢复四格 OCR 候选；pet6 同页首行标签被 OCR 合并为 `AB`，当前仍保留 `ocr_options_incomplete`。

剩余 87 条选项缺失分组：听力 Part1 图片三选一 48、Reading Part1 19、Reading Part2 5、Reading Part3 10、听力 Part3 1、听力 Part4 4。48 条听力图片选项无法由纯文字 OCR 恢复，需要原页区域裁图或图像资产方案；其余文本/矩阵/零散题目仍需对照原页、答案页和音轨逐项核对。

当前完整工作区 `tools.question_bank` 测试为 **138/138 通过**；本增量直接相关的 `test_scan_extract` 为 14/14 通过。

## 增量九：双栏标签误识别过滤与 PET6 合并标签恢复

v33 收紧双栏选项标签识别：宽行选项标签必须为大写字母；窄裸标签宽度小于 14px 且匹配 A–D 字母，避免 OCR 左侧材料中的小写 `a` 被误当成选项标签、把分栏阈值拉到左侧材料区。选项格增加 OCR 货币/括号/花括号/斜杠/@ 等噪声符号拒绝；页脚页码和 `3/@p.93` 类残留进一步切尾。PET6 Reading Part3 顶部 `AB` 合并标签可按底部 C/D 标签的列中心补成左上 A、右上 B。

| 原因 | v31 | v33 |
|---|---:|---:|
| `ocr_options_incomplete` | 87 | 81 |
| `ocr_two_column_recovered` | 36 | 42 |
| `ocr_shared_option_bank_recovered` | 23 | 23 |
| `ocr_shared_matching_bank_recovered` | 25 | 35 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 123 | 123 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 7 | 7 |
| 开放复核合计 | 354 | 364 |

v33 全新隔离目录 `.tmp/cambridge/run_ketpet8_v33/` 为 28 papers、120 parts、448 条客观题候选行、40 条主观任务、200 条音频关联、200 条音频链接和 60 条来源文件；未上传 OSS、未更新线上索引。开放复核计数上升来自恢复痕迹本身仍保留审计标记，不表示候选已人工验收。

剩余 81 条选项缺失分组：听力 Part1 图片三选一 48、Reading Part1 13、Reading Part2 5、Reading Part3 10、听力 Part3 1、听力 Part4 4。48 条听力图片选项无法由纯文字 OCR 恢复，需要原页区域裁图或图像资产方案；其余文本/矩阵/零散题目仍需对照原页、答案页和音轨逐项核对。

当前完整工作区 `tools.question_bank` 测试为 **139/139 通过**。

ECS 只读快照（2026-12-19 09:14 CST）：library/search 完整性均为 `ok`；stored 4243、queued 1131、active 1、retry 5、excluded 13；资产 audio 2918、pdf 670；搜索 docs 3587、errors 0。导入、搜索与监督守护进程存活，未重复启动、未终止或打断。

## 增量十：小写裸标签对齐修复与 v39 基线复核

v37 曾出现候选恢复分类回归：共享选项词库恢复由 23 降到 6，选项缺失由 71 升到 86。排查确认回归点在于共享人物/材料词库页中，裸标签 `c`（小写 C）被宽度/大小写校验误拒；A/B 标签先被识别，C 列无法进入连续选项序列，导致页首 `Frank/Marc/Ivan` 标题不能回填。v39 将小写裸标签按标签列横坐标距离（容差 18px）纳入识别，材料中的离群小写残词仍不进入标签列。

| 原因 | v34 对照 | v37 回归 | v39 当前 |
|---|---:|---:|---:|
| `ocr_options_incomplete` | 71 | 86 | 68 |
| `ocr_two_column_recovered` | 43 | 45 | 46 |
| `ocr_shared_option_bank_recovered` | 23 | 6 | 23 |
| `ocr_shared_matching_bank_recovered` | 35 | 35 | 35 |
| `ocr_option_matrix_recovered` | 16 | 16 | 16 |
| `ocr_anchor_recovered` | 96 | 96 | 96 |
| `ocr_key_crosscheck_missing` | 37 | 37 | 37 |
| `ocr_stem_suspect` | 6 | 6 | 6 |
| 开放复核合计 | 327 | 327 | 327 |

v39 全新隔离目录 `.tmp/cambridge/run_ketpet8_v39/` 为 28 papers、120 parts、448 条客观题候选行、40 条主观任务、200 条音频关联、200 条音频链接和 60 条来源文件；未上传 OSS、未更新线上索引。pet5 Reading Part3 q11 已由双栏恢复器补齐 A/B/C/D 四个选项；该题答案页 OCR 证据仍缺失，保留 `ocr_key_crosscheck_missing` 复核。

剩余 68 条选项缺失分组：听力 Part1 图片三选一 48、Reading Part1 11、Reading Part2 5、听力 Part4 4。48 条听力图片选项无法由纯文字 OCR 恢复，需要原页区域裁图或图像资产方案；其余文本/矩阵/零散题目仍需对照原页、答案页和音轨逐项核对。

当前完整工作区 `tools.question_bank` 测试为 **140/140 通过**。

## 增量十一：共享词库整题回填与裸标签行宽修复

v40 修复 v39 中 KET3/KET4/KET5/KET6 Reading Part2 首题仍保留占位的问题：共享人物/材料标题一旦在标签列对齐，后续候选项按标题补齐无效选项格；同时修正双栏裸标签宽度误取外层行框的问题，窄标签行宽按当前 OCR 行框计算。新增回归用例覆盖首题小写 `c` 标签。

| 原因 | v39 | v40 |
|---|---:|---:|
| `ocr_options_incomplete` | 68 | 63 |
| `ocr_two_column_recovered` | 46 | 46 |
| `ocr_shared_option_bank_recovered` | 23 | 28 |
| `ocr_shared_matching_bank_recovered` | 35 | 35 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 96 | 96 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 6 | 6 |
| 开放复核合计 | 327 | 327 |

v40 全新隔离目录 `.tmp/cambridge/run_ketpet8_v40/` 为 28 papers、120 parts、448 条客观题候选行、40 条主观任务、200 条音频关联、200 条音频链接和 60 条来源文件；未上传 OSS、未更新线上索引。剩余 63 条选项缺失中，48 条为听力 Part1 图片三选一；其余 15 条集中在 Reading Part1 通知页与少量听力四选一，仍需对照原页裁图或疑难页二次 OCR。

当前完整工作区 `tools.question_bank` 测试为 **140/140 通过**。

## 增量十二：通知码锚点、6↔8 题号兼容与双栏页脚噪声过滤

v42 针对 ket6 Reading Part1 末题和相邻通知页做四类保守修复：跳过形如 `08:21` 的通知/聊天码，避免其前导数字被误判为题号；兼容 OCR 将题号 6 识别为 8 的窄范围锚点错误；标签列排除左侧材料离群小写残词，同时兼容 OCR 撇号标签；双栏恢复器在组选项时丢弃页码、答案页引用和离群单字母噪声，避免页脚残留污染有效选项格。

| 原因 | v40 基线 | v42 当前 |
|---|---:|---:|
| `ocr_options_incomplete` | 63 | 59 |
| `ocr_two_column_recovered` | 46 | 50 |
| `ocr_shared_option_bank_recovered` | 28 | 28 |
| `ocr_shared_matching_bank_recovered` | 35 | 35 |
| `ocr_option_matrix_recovered` | 16 | 16 |
| `ocr_anchor_recovered` | 96 | 95 |
| `ocr_key_crosscheck_missing` | 37 | 37 |
| `ocr_stem_suspect` | 6 | 7 |
| 开放复核合计 | 327 | 327 |

v42 全新隔离目录 `.tmp/cambridge/run_ketpet8_v42/` 为 28 papers、120 parts、448 条客观题候选行、40 条主观任务、200 条音频关联、200 条音频链接和 60 条来源文件；未上传 OSS、未更新线上索引。剩余 59 条选项缺失中，48 条为听力 Part1 图片三选一；其余 11 条集中在 Reading Part1 通知页与少量听力四选一，仍需对照原页裁图或疑难页二次 OCR。

当前完整工作区 `tools.question_bank` 测试为 **144/144 通过**。

## 未完成边界

- 剩余 59 条选项缺失集中在图片/图形选项、少量通知页复杂版面，以及部分 OCR 严重丢字页；需要按题型增加坐标/图像裁剪策略或疑难页二次 OCR。
- 37 条答案页证据缺失、95 条锚点恢复和 7 条题干可疑项未闭环前，不应将该候选库作为“已逐题验收”的正式发布库。
- 本机无 OSS 凭据；本阶段未执行 OSS 上传、公网索引更新或 App 线上发布。

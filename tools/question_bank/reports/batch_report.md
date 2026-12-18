# 剑桥题库批量入库、扫描卷 OCR 分支与 OSS 回读报告（脱敏）
生成时间：2026-12-18 17:45 (UTC+8)
## 结论
- 真实标准样本验收 **47/47 通过**（KET 14、PET 16、FCE 17），批量入口门槛放行；结构与单元测试单列。
- 全库 16 套全部完成真实入库：**58 papers、248 parts、1000 道客观题、84 个主观任务、420 条音频题关联（420 audio_links）**，事务内逐字段回读成功。
- 扫描卷分支已接入 `batch_processor.py`：先校验原 PDF 哈希与 OCR 缓存来源，再保留原 PDF 页码/显示坐标抽取；KET3–6、PET3–6 共 8 套已入库。
- OCR 不确定项（选项占位、题号恢复、题干可疑、答案页证据缺失）全部进入 `review_queue`，未静默标为通过；OSS KET/PET/FCE 公网回读验证通过。
## 1. 验收门槛与测试
| 项目 | 结果 | 证据/命令 |
|---|---|---|
| 真实样本验收 | 47/47 通过，0 失败，0 阻塞 | `reports/specimens_report.{json,md}` |
| 结构与单元测试 | 114/114 通过（7.690s） | `python -X utf8 -m unittest discover -s tools/question_bank -p "test_*.py"` |
## 2. 全库真实入库统计
| 指标 | 数量 |
|---|---:|
| papers | 58 |
| parts | 248 |
| 客观题 | 1000 |
| 主观任务（含要求/字数限制） | 84 |
| 含音频题 | 420 |
| 音频关联 audio_links | 420 |
| 源文件登记（去重 SHA） | 128 |
| 待复核 review_open | 326 |

- 分级：KET 6 sets / 18 papers / 84 parts / 330 客观题 / 24 主观任务；PET 6 sets / 24 papers / 96 parts / 342 客观题 / 36 主观任务；FCE 4 sets / 16 papers / 68 parts / 328 客观题 / 24 主观任务。
- 16 套均为 `complete`；KET3–6、PET3–6 为扫描 OCR 分支入库。28 条旧 `scanned_no_text_layer` 阻塞复核已标记 `resolved`。
- 待复核原因分布：`ocr_options_incomplete` 155、`ocr_anchor_recovered` 123、`ocr_key_crosscheck_missing` 37、`ocr_stem_suspect` 11（共 326 条 open）；表明 OCR 疑点未被当作已通过结论。
- 断点与去重：同名不同路径缓存隔离，内容 SHA-256 去重；同一 work-dir 二次执行跳过 16 个 complete 套卷，DB 不重复增长。
## 3. 扫描卷逐套证据
| 套卷 | papers/parts | 客观题/主观 | 音频题 | 答案页证据（匹配/总数/缺失） | OCR flags | 复核 open | keys SHA16 | 状态 |
|---|---:|---:|---:|---:|---:|---:|---|---|
| ket3 | 3/14 | 55/4 | 25 | 50/55/5（R:[1] L:[4]） | 33 | 38 | 7b3386602da028f1 | 已入库，OCR 疑点入复核 |
| ket4 | 3/14 | 55/4 | 25 | 45/55/10（R:[2] L:[5]） | 36 | 46 | 5f421af3e0065737 | 已入库，OCR 疑点入复核 |
| ket5 | 3/14 | 55/4 | 25 | 54/55/1（R:[1] L:[4]） | 43 | 44 | e1a5481099ab67fd | 已入库，OCR 疑点入复核 |
| ket6 | 3/14 | 55/4 | 25 | 50/55/5（R:[1] L:[4]） | 40 | 45 | 42911d1006b07eb6 | 已入库，OCR 疑点入复核 |
| pet3 | 4/16 | 57/6 | 25 | 53/57/4（R:[1] L:[8]） | 35 | 39 | 1f2a0e8c9355afe9 | 已入库，OCR 疑点入复核 |
| pet4 | 4/16 | 57/6 | 25 | 52/57/5（R:[1] L:[8]） | 35 | 40 | 3d5ad726ff349a07 | 已入库，OCR 疑点入复核 |
| pet5 | 4/16 | 57/6 | 25 | 52/57/5（R:[1] L:[8]） | 35 | 40 | fb5da73a613df34e | 已入库，OCR 疑点入复核 |
| pet6 | 4/16 | 57/6 | 25 | 55/57/2（R:[1] L:[8]） | 32 | 34 | 517ad6eb50409f7d | 已入库，OCR 疑点入复核 |

- 答案页 OCR 交叉核对合计：411/448 匹配，缺失 37 项均已单独送复核；入库答案值来自 `tools.cambridge.papers.definition` 独立预期值。
- KET4 听力答案页按 keys PDF 第 5 页、transcript 从第 5 页起；其他 KET 听力答案页第 4 页；PET 合卷按 reading 1–10、writing 11–12、listening 13–18、speaking 19–20 切片，答案页第 1/8 页；KET5 reading 跳过物理第 1 页。
- PET 奇数页 180° 旋转的 OCR 坐标已转换到显示坐标；原 PDF 页码与 bbox 保留。
## 4. OSS 发布、逐对象回读与公网验证
| 级别 | 套卷 | 资产总数 | 新上传 | 已有校验 | 回读成功 | 索引状态 | 公网验证 |
|---|---:|---:|---:|---:|---:|---|---|
| KET | 6 | 162 | 38 | 124 | 162 | written + readback_ok | 6 sets, 330 objective items |
| PET | 6 | 176 | 119 | 57 | 176 | written + readback_ok | 6 sets, 342 objective items |
| FCE（既有） | 4 | — | 0 | — | — | 保留未覆盖 | 4 sets, 328 objective items |

- 索引路径：`exam/cambridge/papers/v1/{ket,pet,fce}.json`；KET/PET 索引逐对象回读通过，FCE 既有索引保留。
- 本次 ECS 侧复跑 `verify_papers.py --levels ket pet fce --all-sets`：`ket 6 sets, 330 objective items`、`pet 6 sets, 342 objective items`、`fce 4 sets, 328 objective items`。
## 4.1 增量试点：PET 校园版1 Test 1（pet7）本地结果
- 单套本地入库：4 papers、16 parts、57 道客观题、6 个主观任务、25 条音频题关联；复核 open 36（选项不全 16、题号锚点恢复 17、答案页证据缺失 3、题干可疑 0）。
- 并入后全量本地批次：17 套、62 papers、264 parts、1057 客观题、90 主观任务、445 音频关联，复核 open 362；无 `validation_failure / ingest_failure / missing_source` 阻断。
- 离线 published 校验通过：KET 6 套/330/14 parts/162 资产；PET 7 套/399/16 parts/203 资产；FCE 4 套/328/17 parts/105 资产。单测 114/114，真实样本 47/47。
- 已闭环：口语 4 条 requirement 改用定义独立摘要；选项 bank 去重，消除整段文本重复（基线与 pet7 同受益）。
- 剩余受现有词级 OCR 质量限制：22 道题干图片引用、17 条锚点插值、3 条答案证据、部分图片/匹配选项标签漏识别；抽取层无法可靠闭环，需 VL 二次识别（本机 CPU 单页约 227s，仅适合疑难页慢速跑）或后续 GPU/ECS。
- OSS 公网发布**尚未在本机执行**：本机开发环境无 OSS 凭据；授权 ECS 已配置 OSS 且可回读现有 `pet.json`。待编排代码与素材在 ECS 就位后，按 LEVEL_SETS 增量上传、逐对象回读、最后重写 `pet.json` 索引并做 App 可读验证。
- 遗留：22/57 题干为图片引用占位（锚点在位），16 条选项文本不全，17 条题号锚点插值恢复；口语 4 任务 requirement 为 OCR 整页混叠；PaddleOCR-VL 二次识别未覆盖全部疑点页。

## 5. 未验证与阻塞
- 扫描卷 OCR 疑点（326 条 open）已进入复核队列；本次未对全部疑点运行 PaddleOCR-VL 二次识别，需后续逐项按原页/二次 OCR 复核。
- Flutter/Dart analyze/test 未执行（Windows 工作机无 Flutter SDK）；真机 App 页面联调未验证，当前以公网索引/媒体回读作为 App 可读证据。
- 本次未提交任何原卷、音频、OCR 缓存、数据库或凭据；仅提交任务相关代码和脱敏报告。

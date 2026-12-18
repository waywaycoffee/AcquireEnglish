# 剑桥题库批量入库与 OSS 发布报告（脱敏）

生成时间：2026-12-18 17:26 (UTC+8)

## 结论

- 真实标准样本验收 **47/47 通过**（KET 14、PET 16、FCE 17），批量入口门槛放行。
- 8 套电子试卷完成真实入库：**30 papers、128 parts、552 道客观题、44 个主观任务、220 条音频关联**，每条均在事务内回读校验成功。
- OSS **KET/PET 索引与媒体发布完成并逐对象回读**；原有 FCE 索引保留未改，公网验证可读。
- 8 套扫描集（KET3–6、PET3–6）暂无文本层，当前批次全部送复核；扫描卷专用 OCR 分支作为下一阶段接入。

## 1. 验收门槛与测试

| 项目 | 结果 | 证据/命令 |
|---|---|---|
| 真实样本验收 | 47/47 通过，0 失败，0 阻塞 | `reports/specimens_report.{json,md}`；`python -X utf8 -m tools.question_bank.specimens` |
| 结构与单元测试 | 106/106 通过（6.117s） | `python -X utf8 -m unittest discover -s tools/question_bank -p "test_*.py"` |

结构与单元测试单列，不计入 47 项真实样本通过数。

## 2. 真实批量入库

- 目标 16 套：8 套电子卷完成，8 套扫描卷进入复核（`scanned_no_text_layer`）。
- SQLite 入库统计（`batch_v2/bank.sqlite`）：

| 指标 | 数量 |
|---|---:|
| papers | 30 |
| parts | 128 |
| 客观题 | 552 |
| 主观任务（含要求/字数限制） | 44 |
| 含音频题 | 220 |
| 音频关联 audio_links | 220 |
| 待复核 review_open | 28 |
| 源文件登记（PDF / 音频） | 63 / 57 |
| 重复内容文件 | 0 |

- 分级统计：KET 6 papers / 28 parts / 110 客观题 / 8 主观任务；PET 8 papers / 32 parts / 114 客观题 / 12 主观任务；FCE 16 papers / 68 parts / 328 客观题 / 24 主观任务。
- 已完成电子套卷：`ket, ket2, pet, pet2, fce, fce2, fce3, fce4`。
- 复核阻塞套卷：`ket3, ket4, ket5, ket6, pet3, pet4, pet5, pet6`（28 条 review，均为扫描 PDF 无文本层）。
- 去重与断点：同名不同路径缓存隔离，内容按 SHA-256 去重；同一工作目录二次执行跳过 8 个已完成套卷，数据库行数未重复增长。
- 入库校验：`bank_store.ingest_paper` 单事务写入并逐字段回读（题干/选项/答案/变体/页码/bbox/共用材料/音频引用/content_sha256），回读失败 ROLLBACK；只有校验并回读成功才计入计数。

## 3. OSS 发布与公网验证

在项目 ECS 运行环境中复用 `tools/cambridge/papers.py` 构建，按内容哈希增量上传、逐对象 `get_bytes` 回读，最后写索引并回读校验。

| 级别 | 套卷 | 资产总数 | 新上传 | 已存在校验 | 回读成功 | 索引状态 | 公网验证 |
|---|---|---:|---:|---:|---:|---|---|
| KET | 6 | 162 | 38 | 124 | 162 | written + readback_ok | 6 sets, 330 objective items |
| PET | 6 | 176 | 119 | 57 | 176 | written + readback_ok | 6 sets, 342 objective items |
| FCE（既有） | 4 | — | 0 | — | — | 保留未覆盖 | 4 sets, 328 objective items |

索引路径：`exam/cambridge/papers/v1/{ket,pet,fce}.json`。未输出、导出或提交任何凭据/签名链接。

## 4. 未验证与阻塞

- KET3–6、PET3–6 扫描卷尚未入库：16 份无文本层 PDF，等待 OCR 专用分支（哈希校验、页码划分、逐项原页核对后入库）。
- Flutter/Dart analyze/test 未执行（Windows 工作机无 Flutter SDK）；真机 App 页面联调未验证，当前以公网索引/媒体回读作为 App 可读证据。
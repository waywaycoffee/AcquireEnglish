# 剑桥题库工具（独立验收）

KET / PET / FCE 题库的样本结构、结构校验与逐项校对台账。与 `tools/cambridge/papers.py` 解耦：这里的期望值来自 `spec.py`（手工转写自 `cambridge_catalog.dart`），解析结果只作为被检查的候选，不能充当预期值。

## 为什么单独一套

`papers.py` 的 `definition()` 同时承担"生成"和"答案来源"两个角色。若用它自己的输出核对它自己，错误会自洽。本目录改成：

- `spec.py`：47 个 Part 的题型顺序、题量、选项宽度（KET 14 / PET 16 / FCE 17）。
- `catalog_audit.py`：回读 Dart 目录，逐字段比对 `spec.py`，防止转写漂移。
- `validate.py`：检查索引结构、套数、模式、答案字母范围、媒体命名、重名与重复题页。
- `items.py`：每个 Part 的校对记录（来源摘要、页码、区域、共用材料、题干选项、接受的答案变体、音轨区间、主观题要求、校对结论）。
- `audit.py`：汇总两个门槛并输出报告。

## 两个门槛

| 门槛 | 含义 | 当前 |
| --- | --- | --- |
| 结构 | 16 套、58 份分卷、47 个 Part 与目录一致，答案与模式自洽 | 47/47 |
| 校对 | 每个套卷的每个 Part 都有 `passed` 记录，逐项对照原卷 | 0/248 |

结构通过只说明数据成形，不说明答案对。发布与批量导入必须等校对门槛满。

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

# 5. 单测
python -X utf8 -B -m unittest tools.question_bank.test_spec tools.question_bank.test_validate tools.question_bank.test_items

# 6. 只核对目录转写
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

## 边界

- 只读 `spec.py` 与记录文件，不改 `papers.py`、移动端代码或线上索引。
- 不下载整本 PDF；样本按需取单页，扫描件走 OCR 后仍要人工比对。
- 音视频不入 APK，媒体只按哈希引用。

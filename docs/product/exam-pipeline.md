# 试卷分析与题库生成流水线（落地版）

> 来源：2026-12-03 早间主对话。承接 `docs/product/question-bank-prd.md`，这里只写「一张卷怎么变成可抽的题」。

## 1. 总体链路

```
PDF/图片
→ OCR（MinerU 优先，PaddleOCR 兜底）
→ 版面还原（分栏、表格、选项框）
→ 文本清洗
→ 拆卷（LLM + 结构化输出）
→ 答案匹配校验
→ 改写降重
→ 打标
→ 双模型交叉复核
→ 入库 pending → 人工抽检 → published
```

每一步都允许人工介入，任何一步失败都停在 `pending`，不自动进池。

## 2. OCR 选型

| 方案 | 用途 | 备注 |
| --- | --- | --- |
| MinerU | 主方案，PDF 版面还原 | 双栏、表格、公式支持较好 |
| PaddleOCR | 兜底，纯文本保底 | 版面弱但稳定，成本低 |
| 端侧/截图 | 用户拍照单题问 | 走另一条链路，不进题库 |

双栏阅读题是主要错配来源：必须按栏序还原，先左栏到底再右栏，不能按横坐标直接排序。

## 3. 清洗规则

- 去页眉页脚、页码、水印、机构名。
- 合并被断行拆开的单词（`inter-` + `national` → `international`）。
- 统一引号、破折号、省略号。
- 选项统一成 `A.` / `B.` 前缀，题干与选项之间保留空行。
- 保留原卷题号，方便回查。

脚本：`tools/exam_bank/decompose_exam.py`（清洗 + 校验 + 调用拆卷）。

## 4. 拆卷输出契约

模型必须返回 JSON 数组，一项一道题：

```json
{
  "section_no": 2,
  "q_no": 21,
  "q_type": "reading",
  "stem_group": "passage-2",
  "passage": "……共享原文……",
  "stem": "What does the writer suggest in paragraph 2?",
  "options": [{"key": "A", "text": "..."}, {"key": "B", "text": "..."}],
  "answer": "B",
  "analysis": "定位到第二段……",
  "point_id": "reading.detail",
  "sub_point": "段落细节定位",
  "cefr_level": "B1",
  "difficulty": 2,
  "word_ids": []
}
```

硬性规则：

1. 同一篇阅读/完形，多小题共用同一个 `stem_group`，`passage` 只写一次（第一题带，其余留空也可，入库时按 `stem_group` 合并）。
2. 题号、选项、答案必须来自原卷，不允许模型自造。
3. 无法确定答案的题，`answer` 留空并标记 `needs_review=true`，不猜。
4. 解析只写判定依据，不写套话。

## 5. 答案校验

1. 原卷有答案 → 直接采用，抽检 10%。
2. 原卷无答案 → 两个模型独立作答，答案一致则入库，不一致进人工队列。
3. 客观题答案必须能在 `options` 里找到对应 `key`，否则判为解析失败。

## 6. 改写降重

只改表述，不动考点：

- 人名、地名、机构、年份、数字替换。
- 题干句式改写，保留提问对象与限定条件。
- 选项同义改写，干扰项逻辑不变。
- 改写后回跑一次考点判定，`point_id` 漂移则退回人工。

对外只发 `stem`，`original_stem` 仅内部复核。

## 7. 打标

- `point_id`：对齐 `ik_grammar_point` 字典，MVP 先手工 120 个高频点。
- `cefr_level`：按题干 + 选项 + 原文综合判，不按年级拍脑袋。
- `exam_tags`：按试卷类型 + 难度区间挂，一题可多标签。
- `difficulty`：1/2/3，按「干扰项相似度 + 推理步数」判，不看篇幅。
- `word_ids`：题干与原文里的目标词回挂 `ik_corpus_word`。

## 8. 双模型交叉复核

- 模型 A 拆卷，模型 B 只做校验：题号连续、选项数量、答案合法、考点是否与题干匹配。
- B 报错项直接进人工队列，A/B 都通过才 `pending`。
- 复核只看结构化字段，不让 B 重写题干，避免二次漂移。

## 9. DeepTutor 调用策略

- 只在**整套模考结束**调用一次。
- 输入：客观题本地判分后的错题 + 对应原文片段（不是全卷）。
- 输出：每题根因标签（词汇/句型/语法/审题）、写作多维评分、整卷学情、3~5 道同考点补练建议。
- 回写：`wrong_reason_tag`、FSRS、`ik_question` 草稿。
- 日常专项题不调 DeepTutor，用轻量模型解析。

## 10. 题库生成（补题）

见 `docs/prompts/exam_decompose_prompts.json` 的 `generate_similar`：

- 输入 `point_id` + `cefr_level` + `exam_tag`，一次最多 10 道。
- 输出结构同拆卷，`copyright_status` 强制 `rewritten`。
- 生成结果一律 `pending`，人工抽检后才 `published`。
- 同批同考点去重，避免换汤不换药。

## 11. 执行顺序（一人公司）

1. 先跑通「清洗 + 拆卷 + 入库」单套卷闭环，人工抽检 20 题。
2. 再接答案校验与改写降重。
3. 再接双模型复核。
4. 最后接 DeepTutor 整套诊断。
5. 题库生成放最后，先把已有卷拆干净。

## 12. 验收与埋点

- 单套卷端到端耗时 < 10 分钟（含人工抽检）。
- 题干选项错配率 < 2%，答案缺失率 < 5%。
- 抽检 20 题，`point_id` 正确率 ≥ 85%。
- 埋点：`paper_import_start/finish`、`decompose_fail`、`answer_conflict`、`rewrite_drift`、`review_pass/reject`。

## 13. 半自动入库（已实现）

网盘只支持**用户自己绑定的目录**（百度 / 夸克 / 阿里云盘 / 115，经 OpenList），不支持分享链接。

目录约定：

```
试卷/KET/2024/KET_2024_R1.pdf
试卷/KET/2024/KET_2024_R1_听力.mp3
试卷/中考/2025/中考_2025_模拟一.pdf
```

同一目录、卷名归一后相同的 PDF 与 MP3 自动配对；`听力 / 音频 / listening / audio / 答案 / 解析 / key` 等词会从卷名里剔除后再配对。一级目录可作 `exam_type`，路径里的 `20xx` 自动识别为 `year`。

接口（需登录，且已绑定网盘）：

- `POST /api/netdisk/exam/scan`：只列目录，返回配对结果、数量、是否带音频，不下载。
- `POST /api/netdisk/exam/import`：下载 PDF/MP3 → 提取文本 → 清洗 → 原件与音频传 OSS → 可选拆卷 → 写 JSONL。参数 `provider`、`folder_path`、`exam_type`、`year`、`decompose`、`limit`（≤20）、`offset`、`audio_format`。

单份处理结果三态：

| 状态 | 含义 | 后续 |
| --- | --- | --- |
| `ok` | 文本层可读，原件已上传 | 拆卷结果进 `pending` 抽检 |
| `needs_ocr` | 扫描件且 OCR 关闭/失败/未返回文本 | 配置 DASHSCOPE 或 `allow_ocr=true` 重跑 |
| `error` | 下载失败、文件超限、解析异常 | 看 `issues`，修目录或权限后重试 |

OSS 键：

```
exam/{exam_type}/{year}/{卷名}-{hash8}.pdf
exam/{exam_type}/{year}/audio/{hash8}-{文件名}.mp3
exam/{exam_type}/{year}/bank/{卷名}-{hash8}.jsonl
```

边界：单文件 ≤300MB；每批 ≤20 份；`folder_path` 禁止 `..`；OSS 未配置时仍下载并提取文本，只在 `issues` 里提示，不假装上传成功。

配套模块：`services/api/app/services/exam_ingest.py`、`app/routers/netdisk_exam.py`、`shared/exam_decompose.py`；OpenList 新增 `download_bytes`。

### 只处理 PDF 与音频

- 扫描只认 `.pdf` 和音频；**MP4、文档、压缩包、图片等一律不下载、不上传**，连预签名都不生成。
- 音频默认接受 `.mp3/.m4a/.wav/.aac`；传 `audio_format=mp3` 时只认 `.mp3`。
- 只处理 `folder_path` 之下的文件，不会把整个网盘同步到 OSS；目录递归有上限（800 条、`max_depth` 默认 4），建议把 `folder_path` 指到试卷目录本身，而不是网盘根目录。
- 上传只在 `import` 时发生，`scan` 只列元数据，零流量。

### 扫描件 OCR

- 先走 PDF 文字层；文字层为空或过短（阈值：总字符 < max(200, 页数×60)）才触发 OCR，文字版 PDF 不产生 OCR 费用。
- 实现：`pymupdf` 按页渲染 PNG（默认 150 DPI）→ DashScope 兼容接口逐页转写（并发 3）→ 按页序拼接。任一页失败整份停止，不拼接残缺文本。
- 模型：`EXAM_OCR_MODEL`，默认 `qwen-vl-ocr-latest`；若模型不可用自动回退 `qwen3-vl-plus`（也可用 `settings.scene_vl_model` 改）。
- 上限：`EXAM_OCR_MAX_PAGES` 默认 30 页、最大 60；`EXAM_OCR_DPI` 默认 150。超页会在 `issues` 报“OCR 页数达到上限”。
- 开关：`import` 参数 `allow_ocr`（默认 true）。OCR 失败或未配 `DASHSCOPE_API_KEY` 时状态保持 `needs_ocr`，并在 `issues` 写明原因。
- 结果字段：`ocr_used=true`、`ocr_pages`、`ocr_engine`；清洗与拆卷沿用同一套 `exam_text` / `exam_decompose`，OCR 文本不再二次改写。

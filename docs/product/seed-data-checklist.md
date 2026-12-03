# 种子数据清单（Seed Data Checklist）

> 目的：把「语料库 / 阅读 / 题型库」从建表推进到可用。每类数据都给出文件路径、MVP 量、V1 量、字段口径、验收与当前状态。
> 全部文件放 `shared/data/seeds/`，JSONL 一行一条，UTF-8，字段与 `docs/sql/*.sql` 对齐。

## 总览

| # | 数据类 | 文件 | MVP | V1 | 优先级 | 当前 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 单词事实源 | `corpus_words.seed.jsonl` | 1,500 | 5,000 | P0 | 骨架 |
| 2 | 句型语料 | `corpus_sentences.seed.jsonl` | 800 | 3,000 | P0 | 骨架 |
| 3 | 名词-动词映射 | `object_verb.seed.jsonl` | 200 物体 | 500 物体 | P0 | 骨架 |
| 4 | 胶水词 | `glue_words.seed.jsonl` | 60 | 120 | P0 | 骨架 |
| 5 | 胶水词模板 | `glue_templates.seed.jsonl` | 40 | 120 | P0 | 骨架 |
| 6 | 同义词分级 | `synonyms.seed.jsonl` | 200 对 | 800 对 | P1 | 骨架 |
| 7 | 句型升级模板 | `transforms.seed.jsonl` | 30 | 80 | P1 | 骨架 |
| 8 | 语法知识点字典 | `grammar_points.seed.jsonl` | 120 | 300 | P0 | 骨架 |
| 9 | 阅读文章 | `reading_articles.seed.jsonl` | 60 篇 | 300 篇 | P1 | 待做 |
| 10 | 阅读分块 | `reading_chunks.seed.jsonl` | 240 块 | 1,500 块 | P1 | 待做 |
| 11 | 读后讨论题 | `reading_discussions.seed.jsonl` | 180 题 | 900 题 | P1 | 待做 |
| 12 | 试卷 | `exam_papers.seed.jsonl` | 20 套 | 100 套 | P1 | 半自动入库已实现 |
| 13 | 题目 | `exam_questions.seed.jsonl` | 800 题 | 4,000 题 | P1 | 骨架 |
| 14 | 版权登记 | `text_sources.seed.jsonl` | 20 批 | 100 批 | P0 | 待做 |

## 1. 单词事实源（P0）

- 目标：覆盖 KET 1,000 词 + 中考高频 500 词；V1 扩 PET/高考/雅思学术词到 5,000。
- 字段：`word`、`pos`、`cefr`、`exams[]`、`scene_tags[]`、`is_glue`、`gloss`、`frequency`。
- 唯一约束：`word + pos` 唯一；同一词不同词性分行。
- 验收：抽 100 词，CEFR 与考试标签一致率 ≥ 90%；`gloss` 不超过 12 个汉字。
- 不做什么：不收生僻词、不收超托福的学术冷词；不写例句（例句在句型库）。

## 2. 句型语料（P0）

- 目标：200 个核心物体 × 名词句/动作句/丰富句 各 1~2 条 ≈ 800 条。
- 字段：`sentence_en`、`sentence_cn`、`pattern`、`scene_tags`、`cefr_level`、`exams[]`、`core_words[]`、`sentence_type`、`bind_object`、`source_id`。
- 硬规则：一句一个锚定名词；`core_words` 每项带 `word/pos/cefr/exams`；动词限 KET/PET 词表；幼儿句 ≤6 词。
- 验收：20 个物体逐一套 `bind_object` 能取到至少 1 名词句 + 1 动作句；超纲词 0。
- 来源：AI 生成初稿 + 人工抽检；纪录片只提炼句式，不抄原句。

## 3. 名词-动词映射（P0）

- 目标：200 物体，覆盖 kitchen / livingroom / supermarket / restaurant / park / classroom 六场景。
- 字段：`scene`、`object_noun`、`related_verbs[]`（2~3）、`cefr_level`、`status`。
- 验收：抽 30 条，动词与该物体在该场景的搭配合理率 ≥ 90%；`bake cup` 这类明显错配 0。

## 4. 胶水词（P0）

- 目标：60 个功能词：be/do/have/can/will/get/make/take/in/on/at/the/a/an/this/that/some/any…
- 字段：`word`、`category`（aux/power_verb/prep/conj/determiner）、`gloss_function`、`cefr`、`exams[]`、`frequency`。
- 验收：拍照一次至少能带出 1 个用户未掌握的胶水词；覆盖 KET 高频功能词 ≥ 70%。

## 5. 胶水词模板（P0）

- 目标：40 条，每条带 `{noun}`，可选 `{adj}`；先做 8 个万能模板 × 场景变体。
- 字段：`template_text`、`glue_words[]`、`scene_tag`、`cefr`、`exams[]`。
- 验收：同一名词至少能填进 3 个不同模板；填充后语法正确（人工 100% 过）。

## 6. 同义词分级（P1）

- 目标：200 对，写作高频优先：big/good/bad/like/help/show/buy/easy/hard/hot…
- 字段：`base_word`、`pos`、`base_cefr`、`advanced_word`、`target_cefr`、`exams[]`、`scene`。
- 验收：升级后不改变原意；抽 50 对，词性一致率 100%。

## 7. 句型升级模板（P2 前置，MVP 30 条）

- 目标：B1 20 条 + B2 10 条，覆盖状语从句、定语从句、宾语从句、非谓语四类。
- 字段：`base_pattern`、`advanced_pattern`、`target_cefr`、`exams[]`、`explain`。
- 验收：任一模板套入语料库句子，产出句语法正确率 ≥ 95%。

## 8. 语法知识点字典（P0）

- 目标：120 个高频点，十大类：时态 12、被动 3、从句 20、非谓语 12、介词 20、情态 10、比较 5、冠词 8、主谓一致 5、其他 25。
- 字段：`point_id`、`name`、`category`、`cefr`、`exams[]`、`parent_id`、`description`。
- 验收：题型库打标只能引用这 120 个 ID；新增点走审核。

## 9~11. 阅读文章 / 分块 / 讨论题（P1）

- 文章：60 篇，A1/A2/B1 各 20，每篇 150~300 词；字段对齐 `ik_reading_article`，含 `cefr_level`、`exams`、`audio_oss_url`、`sentence_anchor_json`、`source_type`、`review_status`。
- 分块：每篇 4~6 块（4~5 句一块），共约 240 块；字段含 `chunk_index`、`sentence_count`、`sentence_anchors`、`base_tags`。
- 讨论题：每篇 3 题（事实/观点/迁移），共 180 题；`question_no`、`level`、`question_en`、`hint_cn`、`sample_answer`。
- 专属要求：音频先上 OSS，再写回 URL；无音频的篇目 `pregen_status=pending`，不进推荐。
- 验收：任取一篇，块边界不切断句子；讨论题覆盖三层；音频与句级锚点误差 < 0.3 秒。

## 12~13. 试卷与题目（P1）

- 试卷：20 套（KET/PET/中考/高考各 5），字段 `paper_name`、`exam_type`、`cefr_level`、`year`、`copyright_status`、`oss_original_file_url`。
- 题目：每套约 40 题 → 800 题；字段对齐 `ik_question`；`stem` 一律改写版，`original_stem` 只内部留存。
- 覆盖率：每个 `point_id` 至少 5 题，否则该考点不能上线抽题。
- 验收：抽检 20 题，考点正确率 ≥ 85%；答案在选项内 100%；重复题 0。

## 14. 版权登记（P0）

- 每批语料/试卷一条，记录 `title`、`source_type`、`license_note`、`risk_level`。
- 红线：`source_type` 非 `authorized` 且 `copyright_status` 非 `rewritten` 的内容，不得进对外接口。

## 生成顺序（按依赖）

1. 单词事实源 → 2. 语法点字典 → 3. object_verb → 4. 句型语料 → 5. 胶水词与模板 → 6. 同义词与升级模板。
2. 阅读侧：文章 → 音频/锚点 → 分块 → 讨论题。
3. 题型侧：试卷 → 拆卷 → 改写 → 打标 → 抽检。

## 当前已落盘（骨架，可跑）

`shared/data/seeds/` 下已写入 8 个文件：物体-动词 12 条、句型 15 条、胶水词 10 条、模板 8 条、同义词 12 对、升级模板 6 条、语法点 12 个、题目 6 道。量级是「跑通链路」，不是「上线够用」；批量生产按上表目标补。

已配套的可运行能力：

- 校验：`python tools/corpus/validate_seeds.py`（行数、字段错误、题目考点缺口）。
- 服务层：`shared/corpus_seed.py`（物体归一化、句型/动词/模板查询）、`shared/exam_seed.py`（按考点抽题、难度配比、共享题干合并、覆盖统计）。
- 接口：`GET /api/learning/corpus/lesson`、`/sentences`、`/object-verbs`、`/glue-templates`、`/grammar-points`、`/stats`；`GET /api/exam/questions/pick`、`/coverage`。
- 测试：`shared/test_corpus_seed.py`、`shared/test_exam_seed.py`、`services/api/tests/test_corpus_api.py`。

尚未落盘：单词事实源（`corpus_words`）、阅读文章/分块/讨论题、试卷元数据、版权登记；这四类需要内容生产与授权登记，按上表优先级补。


## 半自动入库（试卷 + 配套 MP3）

已实现：绑定自己的网盘 → `POST /api/netdisk/exam/scan` 预览 → `POST /api/netdisk/exam/import` 下载 PDF/MP3、提取文本、清洗、传 OSS、可选拆卷。扫描件标 `needs_ocr`，不伪造文本。详见 `docs/product/exam-pipeline.md` 第 13 节。

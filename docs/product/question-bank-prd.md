# 题型库模块 PRD（落地版）

> 来源：2026-12-03 早间主对话的题型库、真题入库、题库生成设计结论。建表 SQL 见 `docs/sql/question_bank.sql`。

## 1. 定位

题型库是「知识点 → 题目 → 用户错题」的可抽取底座，服务于三条入口：阅读读后测、视频/听力后测、整套试卷模考。目标不是做成大题库，而是**每道题都带考点、难度、考试标签，能被按需抽出来**。

## 2. 版权策略（先定这个，再定技术）

- 公开真题、出版社教辅：**不直接商用题干**。
- 对外题目统一走 `copyright_status = rewritten`：保留考点与难度，题干、选项、人名地名全部改写。
- 原题只留作内部复核（`original_stem`、`oss_original_file_url`），不进对外接口。
- 授权素材才允许 `authorized`，需在 `source_info` 登记。
- 入库前逐题判定，不允许「整卷先入库再补版权」。

## 3. 入库流水线

```
原始 PDF/图片 → OCR（MinerU）→ 版面还原 → 清洗 → 拆卷（题干/选项/答案/解析/考点）
→ 共享题干聚组 → 答案匹配校验 → 改写降重 → 打标（考点/CEFR/考试/难度）
→ 双模型交叉复核 → 入库 pending → 人工抽检 → published
```

关键约束：

1. **先纯文本 OCR 保底，再上版面模型**。MinerU 优先，PaddleOCR 兜底；双栏阅读题必须做栏序还原，否则题干与选项错配。
2. 共享题干：一篇阅读/完形多个小题共用 `stem_group`，`passage` 只存一份，避免 5 份拷贝。
3. 答案匹配：优先用原卷答案；无答案时用双模型独立作答，答案一致才入库，不一致进人工队列。
4. 改写降重：数字、专有名词、场景替换，句型骨架可保留；改写后必须重新判考点是否漂移。
5. 打标：`point_id`（语法知识点）、`sub_point`、`cefr_level`、`exam_tags`、`difficulty`、关联 `word_ids`。
6. 质量控制：`quality_score` 由抽检人给；`review_status` 三态流转，`blocked` 直接不抽。

## 4. 题目 Schema

见 `docs/sql/question_bank.sql`：`ik_exam_paper` / `ik_question` / `ik_user_wrong_question` / `ik_question_pick_log`。

字段要点：

- `q_type`：`single` 单选、`cloze` 完形、`correction` 改错、`reading` 阅读理解、`fill` 填空、`writing` 写作。
- `options` 用 JSON：`[{"key":"A","text":"..."}]`，不固定 ABCD 四列，兼容三选项与七选五。
- `answer` 存字符串，多空题用 `"1:A|2:B"` 约定。
- `stem_group` + `passage` 支撑「一篇多题」抽题时整组带出。

## 5. 抽题规则

输入：`exam_tags`、`cefr_level`、`point_ids`、`count`、`exclude_q_ids`。

1. 先按考点命中数排序，命中多个考点的题优先。
2. 同难度分层：简单:中等:难 ≈ 3:4:3，避免一次全出难题。
3. 同批去重：`exclude_q_ids` + `ik_question_pick_log`，同一批不出重复题。
4. 「再多出几道」只换题不换考点，最多追加 5 道。
5. 抽不到足够题时返回缺口数，前端显示「本考点题目补充中」，**不用大模型现编题顶替**。

## 6. 错题与复现

- 答错写 `ik_user_wrong_question`，`wrong_reason_tag` 四类：词汇 / 语法 / 粗心 / 理解。
- 同类题间隔复现：答错后 1 天、3 天、7 天各推 1 道同考点题；连续答对 2 次标 `is_master=1`。
- 错题本按考点聚合展示，不按时间流水展示。
- 错题与阅读/听力素材打通：错题里的核心词进 FSRS，考点回写六维能力模型。

## 7. 题库生成（同考点补题）

用途：某考点题量不足时补题，**生成结果一律 `review_status=pending`**，人工过一遍才进池。

生成约束：

1. 只围绕给定 `point_id` 与 `cefr_level` 出题，不跨考点。
2. 选项必须同词性、同长度量级，干扰项要「像错但确定错」。
3. 答案唯一，解析必须给出判定依据。
4. 题干改写风格，不复刻任何已知真题原文。
5. 一次最多生成 10 道，同一批同考点去重。

## 8. 与 DeepTutor 的分工

- **DeepTutor 只做整套模考的深度诊断**：错题根因标签、写作多维度评分、整卷学情报告。
- 日常 3~5 道专项题、读后测：自有轻量模型解析即可，不调 DeepTutor。
- 成本策略：客观题本地判分，只把「错题 + 相关原文」送 DeepTutor，不全卷灌入。
- 输出回写：根因标签 → `wrong_reason_tag`；薄弱词/句型 → FSRS；补练题 → `ik_question` 草稿。

## 9. 后台 MVP

只做四件事：拆卷结果审核、题目抽检打分、考点字典维护、版权状态流转。不做复杂题库运营后台。

## 10. 验收

- 抽 10 套卷，OCR + 拆卷后题干与选项错配率 < 2%。
- 一篇阅读 5 小题，共享题干只存 1 份 `passage`。
- 任意考点抽 5 道题，不重复、难度分布符合 3:4:3。
- 对外接口返回的题干 100% 为 `rewritten/authorized`。
- 错题 7 天复现链路可跑通，且能按考点聚合。

## 11. 待决策

1. 考点字典先用手工 120 个高频点，还是直接对齐课标？建议先手工 120 个，跑起来再对齐。
2. 改写降重是否引入独立改写模型？建议先 Prompt + 抽检。
3. 七选五、多空填空是否进 MVP？建议放 V2，先做单选/完形/阅读。

## 12. 已提供接口（种子数据版）

- `GET /api/exam/questions/pick?point_id=reading.detail&exam=KET&count=5&exclude=3,4`：按考点抽题，返回 `items` 与按共享题干合并的 `groups`。
- `GET /api/exam/questions/coverage?min_per_point=5`：考点题量覆盖与缺口。
- 数据源 `shared/data/seeds/exam_questions.seed.jsonl`；种子仅 6 题，接口契约已定，扩量只补数据。

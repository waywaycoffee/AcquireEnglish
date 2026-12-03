# 语料库模块 PRD（落地版）

> 来源：2026-12-03 早间主对话的语料库设计结论。原文 PRD 以附件交付，这里按已确认口径重建为可直接执行、可建表、可喂给 WorkBuddy 批量生产的版本。

## 1. 定位

爱快英语的底层语料不是「单词表」，而是 **CEFR 分级 + 场景分组 + 句型容器 + 词性标签 + 多考试标签** 的结构化库。产品里所有取句子、取词、判难度的地方都读这一套，不另建库。

三条不变量：

1. 一套主库，多考试只是过滤条件（`exams` 标签），不维护多套语料。
2. 检索入口永远靠 **场景 + 核心名词**，不靠孤立单词。
3. 句子是容器：名词、动词、形容词、副词在句内自然出现，词性只做标签，不是建库主线。

## 2. 难度与考试映射

底层用 CEFR 做唯一标尺，各考试按区间挂标签：

| 考试 | CEFR 区间 | 定位 |
| --- | --- | --- |
| 幼儿 kids | Pre-A1 / A1 | 听说优先，2~5 词短句，无语法术语 |
| KET | A2 | 基础简单句 |
| 中考 | A2~B1 | 基础复合句、课标词汇 |
| PET | B1 | 复合句起步 |
| 高考 | B1~B2 | 定从/状从，词汇扩大 |
| FCE | B2 | 长句、多样句式 |
| 雅思 | B2~C1 | 学术+生活句式 |
| 托福 | B2~C1 | 偏学术书面句式 |

`audience` 三档：`kids` / `school` / `advanced`。幼儿档只开「拍照识物 + 短句跟读 + 重复打卡」，关闭简单句升级、从句改写、写作批改、语法雷达。底层字段预留，素材分批补。

## 3. 词性与绑定规则

优先级：名词 > 动词 > 形容词 > 副词。

- 名词：拍照识图的锚点，场景载体，MVP 必须补齐。
- 动词：必须绑定「名词 + 场景」，不单独收动词。
- 形容词：跟着名词进句型，不单独建库。
- 副词：只保留高频（slowly、carefully），V2 再扩。

一条句子只允许 **1 个核心锚定名词**（`bind_object`），句内可含 1 动词 + 1 形容词 + 1 副词。`core_words` 每条都带 `word/pos/cefr/exams`，直接喂 FSRS 和六维统计。

一个名词产出梯度句型，学习时从简到繁：

1. `This is hot water.`（名词）
2. `You pour water.`（名词 + 动词）
3. `You pour hot water slowly.`（名词 + 动词 + 形容词 + 副词）

## 4. 名词 ↔ 场景 ↔ 动词

静态照片识别不出动作，靠表补，不靠每次现调大模型：

```
拍照 → 场景 + 名词列表
→ 查 object_verb_map 取预绑定动词
→ 未命中才走 LLM 兜底（限 3 个、限 KET/PET 词表）
→ 用户切换【学名词句型】 / 【学动作句型】
```

约束：一个物体最多绑 3 个动词；动词必须在词表内；`cup` 不允许出现 `bake` 这类搭配，入库前人工抽检。

## 5. 胶水词

胶水词（功能词）单独建 `ik_glue_word` + `ik_glue_template`，用来解决「孩子只会蹦单词」：

- 类别：`aux`（be/do/have）、`power_verb`（get/make/take）、`prep`、`conj`、`determiner`。
- 模板：`This is a {noun}.`、`I want to {verb} the {noun}.`、`Can I have a {noun}?`，`{noun}` 由拍照识别结果填充。
- 模板同样挂 CEFR 与考试标签，幼儿档优先 2~4 词模板。

## 6. 简单句升级（接语料库）

两条路径，先查表后兜底：

1. 词汇升级：`synonym_map`，如 `big(A2) → large(B1)`、`good → excellent`、`go → proceed`。
2. 结构升级：`sentence_transform_template`，如 `I [verb] [NP].` → `When I am in [scene], I [verb] [NP] [adv].`。

流程：分词词性标注 → 识别基础骨架 → 查两张表升级 → 校验升级后词是否在目标考试词表 → 输出原句、升级句、改动清单、语法说明 → 生词进 FSRS。模板匹配不到才调 LLM 兜底，并强制「不得超纲、不得编造生词」。

目标考试下拉：中考 / 高考 / PET / FCE / 雅思 / 托福。同一句 `I pour hot water.` 在中考档只升到状语从句，在托福档可升到非谓语 + 学术词。

## 7. 版权

`ik_corpus_text_source` 做登记：`ai_original` / `authorized` / `adapted` + 授权说明 + 风险等级。**未登记的句子不进推荐池**。纪录片字幕只提炼句式与拍摄思路，不直接商用原句原片；网红博主内容同理。

## 8. 表清单

建表 SQL：`docs/sql/corpus.sql`

| 表 | 作用 |
| --- | --- |
| `ik_corpus_word` | 单词唯一事实源（词性/CEFR/考试/场景/是否胶水词） |
| `ik_corpus_sentence` | 句型语料，含骨架、core_words、bind_object、sentence_type |
| `ik_corpus_text_source` | 版权登记 |
| `object_verb_map` | 名词-场景-动词映射 |
| `ik_glue_word` / `ik_glue_template` | 胶水词与模板 |
| `synonym_map` / `sentence_transform_template` | 简单句升级 |

## 9. 生产流程（WorkBuddy 批量 + 人工抽检）

1. 定物体清单：与识图 API 输出实体词严格对齐，先做 200 个高频实物。
2. 批量生成 `object_verb_map`，Prompt 限定场景 + 2~3 个 KET/PET 动词，跑完抽检。
3. 批量生成名词句 / 动作句 / 丰富句三级梯度，写 `core_words` 词性。
4. 入库前跑校验：超纲词过滤、一句一锚点、动词数量 ≤3、句型骨架统一。
5. 上线后按用户实际拍照词回补缺口，缺口清单进 `missing` 日志。

## 10. 验收

- 任取 20 个识图实体词，`bind_object` 命中率 ≥ 80%，每词至少 1 条名词句 + 1 条动作句。
- 同一考试标签过滤后，不出现超该档 CEFR 的句子。
- 抽查 10 条 `core_words`，词性标注正确率 ≥ 90%。
- 幼儿档过滤后，句子词数 ≤ 6 且无从句。

## 11. 已提供接口（种子数据版）

- `GET /api/learning/corpus/lesson?object=cup&scene=kitchen&exam=KET`：物体 + 动词 + 名词句 + 动作句 + 胶水模板。
- `GET /api/learning/corpus/sentences`、`/object-verbs`、`/glue-templates`、`/grammar-points`、`/stats`。
- 数据源为 `shared/data/seeds/*.jsonl`，字段与建表 SQL 对齐；切 MySQL 不改接口。
- 校验：`python tools/corpus/validate_seeds.py`。

## 11. 待决策

1. 识图实体归一化（`mug` vs `cup`）先用最小同义词表，还是直接上轻量模型？建议先表、后模型。
2. 六维雷达是否拆「名词/动词/形容词/副词」四个分项？建议拆，作为家长端卖点。
3. 幼儿档 FSRS 是否彻底改为打卡制？建议是。

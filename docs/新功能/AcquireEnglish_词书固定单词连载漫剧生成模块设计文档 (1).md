# 爱快英语 AcquireEnglish｜词书固定单词 · 连载漫剧小说生成模块设计文档

> 版本：V1.0
> 模块定位：基于固定词书（课标 / 教材 / 考试大纲词表）分配每日新词，AI 只负责把固定词汇编织进连贯连载小说；不允许模型自行选词。
> 关联模块：FSRS 单词卡、时文阅读、TTS 朗读、数字人短剧渲染
> 生成原则：词表来自词书，剧情来自 AI；新词数量固定、超纲词后置拦截、连载状态可续写。

---

## 一、核心结论

1. **单词由词书决定，不由模型决定**：每日新词从已入库的固定词表（课标词汇、教材词汇、KET/PET/雅思/托福大纲词汇）按学段与进度调度，AI Prompt 只接收词表结果，不能新增、替换或挑选单词。
2. **故事连载、词汇固定**：一个故事分多章推进，每章只埋入当天分配的固定新词 3–8 个；除这些新词外，正文其他英文只允许复用用户已掌握的旧词。
3. **生成后强制校验**：每章输出需回查「目标词是否全部出现」「是否混入未授权超纲词」，校验不通过则重新生成或人工审校。
4. **文本为 AI 原创生成**：不搬运任何现有小说、剧本或影视台词，无既有作品版权依赖。

---

## 二、词书来源与分级

### 2.1 词书层级（建议入库顺序）

| 层级 | 来源 | 说明 |
| --- | --- | --- |
| 小学段 | 《义务教育英语课程标准（2022 版）》二级词汇表（约 505 词）+ 人教版 PEP 教材词汇 | 基础生活词汇，A1–A2 |
| 初中段 | 课标三级词汇表（约 1600 词）+ 中考考纲词汇 | 对应 A2–B1 |
| KET/PET | Cambridge A2 Key / B1 Preliminary 官方词表 | 考试向分级 |
| 高中段 | 高考考纲词汇 | B1–B2 |
| 雅思/托福 | 官方大纲词汇表 | B2–C1 |

### 2.2 词书表结构（MySQL 建议）

```sql
-- 词书主表
CREATE TABLE `ik_wordbook` (
  `id`            BIGINT PRIMARY KEY AUTO_INCREMENT,
  `word`          VARCHAR(64)  NOT NULL COMMENT '英文单词或语块',
  `phonetic`      VARCHAR(64)  NULL     COMMENT '音标',
  `meaning_cn`     VARCHAR(255) NOT NULL COMMENT '中文释义',
  `level_key`     VARCHAR(32)  NOT NULL COMMENT '学段: k12_primary/zhongkao/gaokao/ket/pet/ielts/toefl',
  `cefr`           VARCHAR(8)   NULL     COMMENT 'A1/A2/B1/B2/C1',
  `source`        VARCHAR(32)  NOT NULL COMMENT '来源: 课标/教材/KET/PET/高考/雅思/托福',
  `lesson_ref`     VARCHAR(64)  NULL     COMMENT '教材册次单元，可空',
  `is_active`      TINYINT      NOT NULL DEFAULT 1,
  UNIQUE KEY `uk_word_level` (`word`, `level_key`)
) COMMENT '固定词书主表';

-- 用户每日新词分配表
CREATE TABLE `ik_daily_word_assignment` (
  `id`          BIGINT PRIMARY KEY AUTO_INCREMENT,
  `user_id`     VARCHAR(64)  NOT NULL,
  `assign_date` DATE         NOT NULL,
  `word_id`     BIGINT       NOT NULL,
  `status`      VARCHAR(16)  NOT NULL DEFAULT 'new' COMMENT 'new/learned/review',
  UNIQUE KEY `uk_user_date_word` (`user_id`, `assign_date`, `word_id`)
) COMMENT '每日固定新词分配记录';
```

### 2.3 每日新词配额（结合 FSRS）

| 学段 | 每日新词 | 每日复习词（FSRS 回流） | 单章新词上限 |
| --- | --- | --- | --- |
| 小学 3–6 年级 | 3–5 | 10–15 | 5 |
| 初中 / 中考 | 5–8 | 15–20 | 8 |
| KET / PET | 6–8 | 20 以内 | 8 |
| 高中 / 四级 | 8–10 | 20–25 | 10 |
| 雅思 / 托福 | 8–10 | 20–25 | 10 |

> 配额是默认值，可按用户学习节奏调整；单章新词不超过上限，避免剧情被生词打断。

---

## 三、生成主链路

```
1. 词书调度服务
   按用户学段、已学进度、FSRS 状态，从 ik_wordbook 取出当日固定新词 N 个
   ↓
2. 连载快照读取
   读取该故事线的人物设定、上一章梗概、已用旧词表
   ↓
3. 组装生成入参
   固定词表 + 释义 + 学段 + 上一章快照 + 章节号
   ↓
4. LLM 生成章节
   模型只写故事，不选词；目标词在章内自然复现 2–3 次
   ↓
5. 后置校验（见第六章）
   ① 目标词是否全部出现 ② 是否混入未授权超纲词 ③ 篇幅与句式难度
   校验不通过：限次重生成；仍不通过转人工审校队列
   ↓
6. 入库与展示
   章节文本、英文剧本、字幕、词汇清单落库；用户进入阅读页
   ↓
7. 学习闭环
   阅读 → 点词查卡 → TTS 朗读 / 数字人短剧 → 章节小测 → 回流 FSRS
   ↓
8. 次日续写
   更新连载快照（人物、梗概、已用词），进入下一章循环
```

---

## 四、连载快照设计（保证剧情连贯）

每一条故事线保存一份快照，下一章生成时作为上下文传入，防止人物、主线、伏笔断裂。

```json
{
  "story_id": "ST001",
  "story_title": "校园活动室事件",
  "genre": "校园成长",
  "characters": [
    { "name": "许知遥", "role": "主角", "persona": "认真，喜欢参加社团活动" },
    { "name": "程野", "role": "同学", "persona": "话不多，常待在窗台边" }
  ],
  "main_plot": "两人围绕活动室申请被划掉一事展开调查",
  "last_chapter_synopsis": "许知遥发现申请表被黑线划掉，决定查明改动文件的人。",
  "used_vocab": ["notice", "application", "hiking", "relax"],
  "chapter_count": 2
}
```

- `used_vocab`：已出现过的旧词，后续章节可复用；新增英文表达只能从该清单取。
- `last_chapter_synopsis`：上一章梗概，必填，用于续写衔接。
- 快照在每章生成校验通过后才更新，避免半成品剧情污染后续章节。

---

## 五、生成 Prompt（固定词书版）

> 输入词表由调度服务注入，模型不得自行添加生词。

```
# 角色
你是 K12 英语连载漫剧小说编剧，为「爱快英语」生成章节故事。

# 输入参数
- level：{{level}}（k12_primary / zhongkao / gaokao / ket / pet / ielts / toefl）
- chapter_num：第 {{chapter_num}} 章
- story_id：{{story_id}}
- characters：{{characters}}
- last_synopsis：{{last_chapter_synopsis}}
- used_vocab：{{used_vocab}}（已学旧词，可复用）
- target_words：{{target_words}}（本章固定新词；含 word / meaning / core_senses，core_senses 为 1–3 个最高频核心释义）

# 硬性约束
1. 本章只能使用 target_words 中的英文生词；除此之外出现的英文单词，必须来自 used_vocab 或对应学段的已学基础词，禁止引入其他未授权生词。
2. target_words 每个词在本章自然出现 2–3 次，释义只在第一次出现时以「**word** (本句语境义)」形式标注，后续复现不再重复标注。
3. 剧情与上一章 last_synopsis 衔接，保持 characters 人设一致；本章完成一个独立小事件，同时推进 main_plot。
4. 题材：K12 学段以校园、友情、成长、日常探索为主，不写过度恋爱情节；高中及以上可使用青春校园题材。
5. 正文为中文叙事主线，英文生词嵌入句中；句式难度匹配 level，不使用超纲长难句。
6. 单章篇幅控制在 3–5 分钟阅读量；对话口语化，便于后续 TTS 朗读与数字人配音。
7. 你不得替换、删减 target_words 中的任何单词，也不得自行补充生词。
8. 【多义词释义约束规则】每个目标词只使用词库绑定的 1–3 个最高频核心释义；优先匹配剧情上下文，无法区分时固定用 freq_rank=1；正文只标本句语境义；可跨章自然轮换核心义，但不强行切换；禁止优先选用顺位靠后的释义（如 air 无神态剧情时不得直接选「态度」）。

# 输出格式（JSON，不要多余闲聊）
{
  "chapter_title": "本章标题",
  "story_synopsis": "本章梗概，供下一章续写",
  "content": "带高亮单词的中文连载正文，生词格式：**word** (本句语境义)",
  "en_script": "对应英文剧本，用于数字人短剧配音",
  "srt_subtitle": "按句切分的字幕文本，含起止时间占位",
  "vocab_list": [
    { "word": "word", "meaning": "本句语境义（必须∈core_senses）", "sense_freq_rank": 1 }
  ]
}
```

### 5.0 多义消歧与校对 / FSRS 配套

- **消歧**：服务端 `vocab_sense_policy.disambiguate_word` 仅在 `is_core` 义项中选；相似度不足时回退 `freq_rank=1`（当前为词面重叠近似，后续可换 embedding）。
- **校对覆盖**：`PUT /api/learning/serial-chapters/gloss-override` 可按 `book_id + chapter_num + lemma (+ sentence_id)` 强制指定释义；读章时自动覆盖正文与 `vocab_list`。
- **FSRS**：记忆优先级 `freq_rank1 > 2 > 3`；新词先考 rank1；剧情出现第 2/3 义时追加同 lemma 的义项复习键 `entry:{lemma}:s{n}:{mode}`，不新建独立单词。

### 5.1 输出 Schema 字段说明

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| chapter_title | string | 章节标题 |
| story_synopsis | string | 本章梗概，写入连载快照供下一章使用 |
| content | string | 中文正文，目标词加粗并附释义 |
| en_script | string | 英文剧本，供 TTS / 数字人使用 |
| srt_subtitle | array | 分句字幕：text_en / text_cn / srt_start / srt_end |
| vocab_list | array | 本章固定新词清单，与 target_words 一一对应 |

---

## 六、后置校验规则（生成后必须执行）

| 校验项 | 规则 | 不通过处理 |
| --- | --- | --- |
| 目标词覆盖 | target_words 中每个词在 content 至少出现 1 次 | 触发重生成（限 2 次） |
| 超纲词拦截 | 正文英文词不在 target_words 且不在 used_vocab / 已学词表，标记为超纲 | 重生成；仍出现则转人工审校 |
| 数量一致 | vocab_list 数量与 target_words 一致，无多词、缺词 | 重生成 |
| 难度匹配 | 句子长度、词汇难度对照学段阈值（可复用 reading_generator/validator.py 的级别规则） | 标注难度偏差，必要时重生成 |
| 剧情衔接 | content 与 last_synopsis 有人物 / 情节衔接 | 低风险项，记录后人工抽检 |

### 6.1 校验脚本思路（Python 伪代码）

```python
import re

class StoryValidator:
    def __init__(self, target_words, allowed_vocab, level):
        self.target_words = target_words          # 本章固定新词集合
        self.allowed_vocab = allowed_vocab      # 已学旧词集合
        self.level = level

    def check_target_coverage(self, content: str) -> list:
        """返回未在正文中出现的目标词"""
        missing = []
        for w in self.target_words:
            if w.lower() not in content.lower():
                missing.append(w)
        return missing

    def find_out_of_vocab(self, content: str) -> list:
        """找出不在词表内的英文词（超纲嫌疑）"""
        words = set(re.findall(r"[A-Za-z']+", content.lower()))
        suspect = []
        for w in words:
            if w not in self.target_words and w not in self.allowed_vocab:
                suspect.append(w)
        return suspect

    def validate(self, content: str) -> dict:
        return {
            "missing_target": self.check_target_coverage(content),
            "out_of_vocab": self.find_out_of_vocab(content),
            "passed": not self.check_target_coverage(content)
                      and not self.find_out_of_vocab(content)
        }
```

---

## 七、前端阅读页交互（对标漫剧背单词形态）

1. **正文区**：中文叙事，目标英文词高亮加粗，后接括号释义；点击单词弹出单词卡（发音、释义、例句）。
2. **章节控制**：顶部显示第 X 章与故事名；底部提供「中英对照 / 隐藏释义 / 回想英文」三种切换。
3. **朗读**：TTS 逐句朗读正文；en_script 可送入数字人模块生成本章短剧视频。
4. **章节小测**：读完后配 2–3 道题（词义匹配 / 选词填空），题目只使用本章固定新词与旧词。
5. **回流 FSRS**：学习行为（阅读、点词、小测结果）写入对应单词卡，更新 FSRS 间隔。

---

## 八、运行模式与成本控制

| 模式 | 说明 | 适用 |
| --- | --- | --- |
| 实时生成 | 用户进入章节时调用 LLM 生成 | 个性化连载、练习词与当日 FSRS 进度绑定 |
| 预生成 | 后台按词书批量生成章节，预渲染后入库 | 高频核心词、上线初期内容填充 |
| 重生成限制 | 单章重生成不超过 2 次；每日生成次数设上限 | 控制 token 与算力开销 |

- 实时模式下，连载快照与词表结果先落库，再调 LLM，避免生成中断丢失上下文。
- 预生成模式可复用 reading_generator 流水线的重试、限速、校验与入库脚本。

---

## 九、版权与合规说明

1. 章节文本、剧本、字幕均为 AI 基于固定词书原创生成，不复制现有小说、剧本、影视剧台词。
2. 词表本身（课标、考纲、Cambridge 官方词汇表）用于教学参照；入库时记录来源字段，不照搬他人出版物的文本编排。
3. 故事中不出现真实可识别的人物、品牌、学校名称；人物为虚构。
4. 上线前建议留存生成记录与校验报告，便于内容审核追溯。

---

## 十、迭代优先级

| 优先级 | 内容 |
| --- | --- |
| MVP | 词书表、每日分配、连载快照、固定词 Prompt、覆盖 / 超纲校验、阅读页基础交互 |
| V1.1 | TTS 逐句朗读、章节小测、FSRS 回流打通 |
| V1.2 | en_script 接入数字人短剧渲染 |
| V1.3 | 多题材故事线（校园 / 旅行 / 科普）、难度自适应配额 |
| V1.4 | 批量预生成与审校队列、生成质量数据复盘 |

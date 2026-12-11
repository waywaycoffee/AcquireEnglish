# 统一伴读 × 语料检索 · 合同（v0.1）

> 状态：**已定调可开工**（2026-12-06）  
> 参考实现：**见物能聊**（识物 → `corpus/lesson` → GuidedLesson → 追问）  
> 开源验收：`docs/product/opensource_reuse_corpus_cards_pets.md` §7  
> 本文件只定合同与边界；大 UI 重做、宠物第二宇宙、闪卡十连仍缓。

---

## 1. 一句话

五大模块（单词 / 阅读 / 绘本 / 视频 / 考试）共用 **一个 CompanionShell**；讲解优先 **语料库检索 + 预置包**，只有用户点「我不懂」才展开高级讲解（收费）；见物能聊是标准节奏，其它模块只换 Focus 适配器。

---

## 2. 与开源验收对齐的硬结论

| 项 | 结论 |
|---|---|
| 语料检索 | **现阶段**继续 `object+scene` SQL/JSONL（`/api/learning/corpus/*`）。全量模糊搜再上 **ECS Meilisearch**；端上 mimir 作可选离线子集，不阻塞 MVP |
| 拆卡/溯源 | AI 出草稿 → **AI 自动审核**（不通过则丢弃）→ `quality_status=ai_reviewed` 后可进推荐；不再等人工待审 |
| 卡片动效 | 保留现有开包；卡册箔光优先评估 **holo_card**（MIT，pub 0.1.0）；截图确认后再合入 |
| 宠物 | **只扩展 word_guard**；Capygotchi 的 hunger/happy **本期不做**家园层 |
| 公开句库 | Tatoeba / CEFR-SP 仅作补源与分级校准，须过 `ik_corpus_text_source` |

---

## 3. FocusContext（唯一输入合同）

各模块打开伴读前必须填齐（App → ECS 可序列化）：

```json
{
  "material_type": "photo|episode|reading|tapbook|vocab|exam",
  "material_id": "string",
  "excerpt": "当前英文锚点",
  "chinese": "",
  "passage": "可选邻近上下文",
  "time_seconds": null,
  "page_index": null,
  "bind_object": null,
  "scene": null,
  "atoms": [],
  "source_ref": {
    "kind": "photo|video|reading|tapbook|exam|vocab",
    "pointer": "可回跳的 id/t=/page="
  }
}
```

| material_type | 谁填 Focus | 锚点怎么来 |
|---|---|---|
| `photo` | 见物能聊 | VL 标签 → `bind_object` + `scene`（参考实现） |
| `episode` | 视频播放器 | 当前字幕句；有 KP 侧车则带 `atoms[]` |
| `reading` | 阅读器 | 选中句/段 + 页 |
| `tapbook` | 绘本 | 当前页句 |
| `vocab` | 词书/词卡 | lemma + 例句 |
| `exam` | 试卷 | 题干/选项句 + `exams` 标签 |

`tutor_persona` 的 `episode|reading|tapbook` 保留；`photo` / `vocab` / `exam` 作为扩展 material_type 进入同一 Shell（别再开平行会话产品）。

---

## 4. CompanionShell 行为

### 4.1 两种话轮（不要混）

| 话轮 | 触发 | 是否计费 | 行为 |
|---|---|---|---|
| **随时问** | 点球 / 菜单 | 可免费短答（或日限额，产品另定） | `ask_anytime`；短答；**不**自动长讲解 |
| **我不懂 → 精讲包** | 显式按钮 | **高级功能，走 premium_gate** | 先检索预置课/KP；可选题包；无预置才 LLM 兜底 |

伴学「停住就自动讲」**废除**（与收费讲解冲突）。精讲模式仍可静默攒队列，批量讲也须用户确认或会员门。

### 4.2 标准节奏（见物能聊升格）

```
1. 锚定 Focus
2. GET 语料课（或 KP 侧车）—— 0 次讲解向 LLM
3. 呈现语料卡：梯度句 / 胶水模板 / 跟读目标（免费可见摘要）
4. 用户点「我不懂」→ 权益检查 → 展开精讲包（释义·为什么·替换·可选微题）
5. 可选「练一练」→ 预置 quiz_seed 或 DeepTutor 题包（可再计次）
6. 沉淀：lemma → 词袋；事件 → word_guard 糖果/碎片
```

### 4.3 UI 壳（复用，不五套）

- 半屏 / 嵌入：`AiTutorSessionScreen(embedded: true)` + 数字人舞台  
- 结构化三拍：优先 `GuidedLessonLayer`（识物已通）  
- 播放器/阅读器只负责：暂停媒体、提供 Focus、注册 `CompanionMediaHostRegistry`

---

## 5. 语料检索合同

### 5.1 顺序（省 token）

```
Focus.bind_object / lemma / grammar_id
  → corpus lesson | sentences（object+scene+cefr+exam）
  → 同 lemma 跨场景降级
  → 预置 KP JSON（video/reading 侧车）
  → LLM 兜底（限词表、限长、记日志）
```

### 5.2 呈现，不是塞整份原料

伴读气泡里只出：

1. **锚点卡**（当前句/物）  
2. **语料卡**（1～3 条梯度句）  
3. **来源芯片**（SourceRef：回视频 `t=` / 阅读页 / 识物会话）

视频整段、PDF 整页、原图 **不**嵌进聊天；媒体仍走 OSS / 模块播放器。

统一检索包附加两层视频旁挂（来自拍照/视频专用种子，不进出题/判题）：

- `video_examples`：锚点词在原剧里的例句，字段 `source / item_tag / en / zh / ask / topic / media / start / tags / level`；`start` 为回跳原片秒点。
- `video_related`：按 `topic/tags` 画像带出的同场景相邻词词条，结构同上，不含锚点词及其别名。

两层均只作讲解卡片旁挂；伴读气泡不把整条例句清单当话术念出。

统一检索包另挂两层语言知识旁挂（同样不进出题 / 判题 prompt）：

- `phrases`：锚点词的固定搭配 / 语块，字段 `base_word / phrase / cn / pos / cefr / scene_tags / example`；遇词联想词组与释义，按场景软排序。
- `grammar_points`：按命中句 `pattern` 关联出的语法点子集，字段 `point_id / name / category / cefr / exams / description / note`；只挂当前句型涉及的点，不回传全量语法表。

### 5.3 入库（喂语料时）

| 原料 | Atom | SourceRef |
|---|---|---|
| 视频 softsub | 句 + bind_object + t0/t1 | `episode` + clip/media id |
| PDF/书 | 句/段 + page | `reading` |
| 识物图 | 物体句 + scene | `photo` |
| 考试 | 考点句 + exams | `exam` |

未登记 `ik_corpus_text_source` → `quality_status` 不得进推荐。  
模型句必须先过 AI 审核；`ai_reviewed` 才能进推荐池。审核不通过的句子不返回、不入库。

### 5.4 索引演进

| 阶段 | 方案 |
|---|---|
| 现在～1 万 Atom | 现有 JSONL/SQL + `/learning/corpus/*` |
| 全文/纠错/规模上来 | ECS Meilisearch，App 只打 AE API |
| 离线子集 | 可选 mimir（需 Rust 工具链，单独立项） |

---

## 6. 预置 KP 与收费

侧车示例（视频）：`course/{slug}/hl/{clip_id}/kp.json` 或 media 同级 `kp/{media_id}.json`。

```json
{
  "atoms": [
    {
      "id": "kp_…",
      "start_ms": 0,
      "end_ms": 0,
      "lemma": "polish",
      "chunk": "quietly polishing the routine",
      "gloss": "…",
      "why": "…",
      "example": "…",
      "cefr": "B1",
      "quiz_seed_ids": ["q1"],
      "card_lemma": "polish"
    }
  ]
}
```

- 字幕旁 **有 KP 角标** = 免费  
- 点「我不懂」读预置包 = 会员/模块权益  
- `quiz_seed` 预生成；现场 `tutor/quiz/generate` 仅兜底并计次  

---

## 7. 双收集出口（不新建系统）

| 出口 | 系统 | 事件示例 |
|---|---|---|
| 知识卡片 | 闪卡词袋 | 精讲完成 / 收藏 lemma → `flashcard pool` |
| 宠物 | word_guard | 精讲完成、复习、通关 → 糖果/碎片（沿用现规则，可加伴读事件） |

箔光动效、开包加强：开源短名单验收通过并出图确认后再合。

---

## 8. 模块接入顺序（工程切片）

| 序 | 切片 | 验收 |
|---|---|---|
| A | Shell 合同 + 关掉自动长讲解；「我不懂」+ premium_gate | 见物/视频点球不再白嫖长文 |
| B | 见物能聊标为参考：文档化 Focus 填充 | 其它模块对照清单 |
| C | 视频 Adapter：字幕 Focus + 可选 KP 侧车 DH-01 | 有角标、点我不懂出预置 |
| D | 阅读 / 绘本 Adapter 迁入同一 Shell | 无第二套会话页 |
| E | 单词 / 考试 Adapter | 词袋与考试标签贯通 |
| F | ECS Meilisearch（可选） | 仅当检索不足时 |

---

## 9. 非目标

- 五大模块各做各的伴读产品名与状态机  
- 点球自动 DeepSeek 长讲解  
- 第二套宠物 / 宝可梦 IP  
- 把整 PDF/整季视频塞进伴读气泡  
- 未审 LLM 句进语料推荐池  
- 闪卡十连保底（仍 defer）

---

## 10. 切片进度

| 序 | 状态 | 落点 |
|---|---|---|
| A | **已合入 App** | `showImmersiveTutorSheet` 默认不 `autoExplain`；伴学暂停不再自动开讲；会话「我不懂」→ `digital_human` 权益 → 精讲；深链 `askRouteQuery` 去掉 `auto=explain` |
| B | 待做 | 见物 Focus 文档化 |
| C | **已合入 App（DH-01 本地侧车）** | `VideoKpSidecar` + `assets/data/kp/dh-s01e01-pilot-intro.json`；字幕 KP 角标；`material_id` 去 `dh-hl-`；「我不懂」优先预置包再 LLM；OSS `kp.json` 仍待审 |
| D–F | 待做 | 见 §8 |
| DH-01 `kp.json` | **样例已写** | `tools/video/out/mocks/…` 与 App 内同内容（`quality_status: draft`） |

未说「可以做」更大切片前，以本文件为唯一合同；与 `corpus-prd`、闪卡 PRD、`word_guard` TD 冲突时，**伴读触发与收费以本文件为准**。

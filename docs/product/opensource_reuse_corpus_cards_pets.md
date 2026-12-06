# 开源复用调研 · 语料库 / 动效 / 卡片 / 宠物

> 状态：**调研先行**（2026-12-06）· 未定稿产品、未接代码  
> 目的：统一伴读、语料串联、卡片收集、守卫森林宠物在往下设计前，先钉「借什么 / 不借什么」。  
> 仓库已有锚点：`docs/product/corpus-prd.md`、闪卡 PRD、`word_guard`、`docs/WORD_FLASHCARD_SKILL.md`。

---

## 0. 总原则

1. **先复用本仓库，再借开源。** 宠物主线已在单词守卫森林；闪卡开包已有；语料 `/api/learning/corpus/*` 与 `fsrs` 包已在。
2. **借交互与引擎，不借 IP / 整 App 换皮。** 尤其禁止宝可梦官方素材与「塔塔」未清关命名上线。
3. **许可先过门。** 无 LICENSE、AGPL、教材原句未授权 → 只可对照思路，不拷代码进主产品。
4. **设计顺序**：开源短名单验收（clone 跑通）→ 出 AE 映射表 → 再画视觉 / 写 PRD 细稿。

---

## 1. 学习语料库（检索 · 分级 · 建库）

### 本仓库已有

| 能力 | 落点 |
|---|---|
| 场景 + 名词检索 | `GET /api/learning/corpus/sentences|lesson|object-verbs|glue-templates` |
| 种子数据 | `shared/` + `docs/sql/corpus.sql`、`docs/product/corpus-prd.md` |
| 书 → 语料候选 | `book-to-skill` / `book_to_skill_to_seeds.py --mode corpus` |
| 识物课拼装 | 见物能聊 → `corpus/lesson` |

缺口主要是：**端上/服务端全文检索、视频字幕与 PDF 批量建索引、跨模块 Focus→Atom 关联**，不是再造一套词表。

### 开源候选

| 项目 | 许可 | 用途 | 贴 AE？ |
|---|---|---|---|
| [Tatoeba](https://tatoeba.org) + [datahive-tatoeba API](https://github.com/Badestrand/datahive-tatoeba) | 句库 CC BY 2.0；API 自托管 | 双语句补充池、联句灵感 | **可贴**：只作候选源，须过版权登记；不能当唯一主库 |
| [CEFR-SP](https://github.com/yukiar/CEFR-SP) / [UniversalCEFR](https://github.com/UniversalCEFR/universalcefr-data-directory) | 跟原数据集（常 CC / 学术） | CEFR 句级标注、校准自有分级模型 | **可贴**：校准 `cefr` 字段；注意各子集 license |
| [mimir](https://github.com/GregoryConrad/mimir)（嵌入 Meilisearch） | MIT | Flutter/Dart 端上全文检索 + 过滤 | **强推荐评估**：Focus 搜 Atom、错别字容忍；注意 Rust/体积 |
| [hengya](https://github.com/long2004at/hengya) | MIT | 本地语料建库 + FTS/向量 + AI 拆卡待审 + FSRS | **强推荐对照架构**：课件/教材拆卡流水线，**不拷其教材** |
| 服务端 [Meilisearch](https://github.com/meilisearch/meilisearch) | MIT | ECS 上语料索引，App 只调 AE API | 若 mimir 体积过大，索引放 ECS 更贴「密钥/重活在服务器」 |

### 建议复用方式

```
自有原料（视频 softsub / PDF / 识物句）
  → 抽 CorpusAtom + SourceRef（沿 corpus-prd）
  → 索引：优先 ECS Meilisearch；端上轻量可用 mimir 做离线子集
  → 伴读：Focus → 检索 → 预置课；LLM 仅未命中兜底
```

Tatoeba / CEFR-SP 只喂「公开可引用句」与分级校准，**不替代**自有授权片与书。

### 下一验收（设计前）

1. 读 hengya 的「建库 / 检索 / 待审」文档，画一张对照 AE `corpus` 表的映射（不写代码）。  
2. 在本机烟测 mimir 或 ECS Meilisearch：1000 条假 Atom，按 `object+scene` 过滤是否够快。  
3. 明确：主检索在 ECS 还是端上（推荐 ECS 主、端上可选缓存）。

---

## 2. 动效美化（开包 · 箔光 · 入袋）

### 本仓库已有

- 闪卡开包：`flashcard_open_pack_overlay.dart`  
- 翻卡：`book_page_flip.dart`  
- 视觉签核：`apps/mobile/design/exports/flashcard-draw/`  
- 玩法二期（券/保底）PRD 仍 **暂不开发**

### 开源候选

| 项目 | 许可 | 用途 | 贴 AE？ |
|---|---|---|---|
| [holo_card](https://pub.dev/packages/holo_card) / [HammasT1/holo_card](https://github.com/HammasT1/holo_card) | MIT | 陀螺仪倾斜 + 全息箔，包任意 Widget | **优先**：SSR/UR 卡面，暗色主题可调 |
| [foil_card](https://github.com/TIANLI0/foil_card) | MIT | 单 pass shader 箔光（偏整图） | 插画成品卡可贴 |
| [card_3d_carousel](https://github.com/mehmetcoban/card_3d_carousel) | MIT | 升起→翻转→落下选中 | 开包/选卡节拍可抄 |
| [Origogi/flutter-pokemon-3d-card](https://github.com/Origogi/flutter-pokemon-3d-card) | 查 LICENSE | 3D 倾斜示意 | **只借交互**；换自有图，勿留宝可梦 API 素材 |
| [GennosukeSatsuki/Gacha](https://github.com/GennosukeSatsuki/Gacha) | MIT | 翻开揭示、卡面编辑 | 开包 UX 参考 |
| [nemo-crypto/flutter-app](https://github.com/nemo-crypto/flutter-app) | 未标清 | 单抽/十连/图鉴 Tab | 信息架构参考；许可不清则不拷代码 |
| [rive-flutter](https://github.com/rive-app/rive-flutter) | MIT runtime | 设计师做入袋/进化 `.riv` | 宠物入场、碎片吸入可用；资源自产 |

Lottie 亦可，但箔光类 **shader 包更贴收藏卡**；复杂叙事动效用 Rive。

### 建议复用方式

- 开包时间线：保留现有 overlay，节拍对齐 `card_3d_carousel`。  
- 卡册详情：`HoloCard` 包闪卡正面（稀有度越高箔越强）。  
- 词袋「吸入碎片」：小 Rive 或现有 AnimationController，不新开游戏引擎。

### 下一验收

1. 单独 Flutter 样例页：一张假 SSR 卡套 `holo_card`，暗色底对比。  
2. 截图给产品确认后再写进闪卡视觉迭代（遵守出图确认规则）。

---

## 3. 卡片收集（词袋 · 抽卡 · 卡册 · 复习）

### 本仓库已有

- API：`/api/flashcards/*`、稀有度、出图、中译英判分  
- 内容协议调研：`docs/WORD_FLASHCARD_SKILL.md` → [chaogevision/words-flashcard](https://github.com/chaogevision/words-flashcard)（**无 LICENSE**，协议可借鉴、代码慎拷）  
- App 已依赖 **`fsrs: 2.0.1`**

### 开源候选

| 项目 | 许可 | 用途 | 贴 AE？ |
|---|---|---|---|
| [open-spaced-repetition/dart-fsrs](https://github.com/open-spaced-repetition/dart-fsrs) | MIT | 已在用的算法族 | **继续用**；对齐官方升级即可 |
| [fsrs_dart](https://pub.dev/packages/fsrs_dart) / fsrs-rs | 查包许可 | 官方 Rust 引擎 | 若要与 Anki 生态数值完全一致再评估 |
| [kemaltombul/flashcards](https://github.com/kemaltombul/flashcards) | MIT | 暗色词卡、集合、导入 | UI 参考 |
| words-flashcard（超哥） | **无 LICENSE** | 多词场景卡生产协议 | **已调研**：用 Schema/分层思路，不整仓并入 |
| hengya | MIT | AI 拆卡 + 人工待审 + 溯源 | 「预置 KP / 待审」流程对照 |

### 建议复用方式

- 收集玩法与稀有度：**不换**现有闪卡主数据模型。  
- 生产层：继续「插画无字 + Pillow/服务端排版」（words-flashcard 精神）。  
- 复习：卡片背面中译英 + FSRS；伴读「我不懂」产出的 lemma 进同一词袋。

### 下一验收

1. 列「模块 → 收进词袋」入口清单（视频/阅读/绘本/见物/考试），对照闪卡 PRD §2。  
2. 确认 gacha 二期仍 defer；本期只加强动效与跨模块收词。

---

## 4. 宠物（养成 · 图鉴 · 出战）

### 本仓库已有（主路径）

- **单词守卫森林** `apps/mobile/lib/features/word_guard/`  
- 宠物：守卫蛙 / 菌菌侦察 / 霜霜猫 / 焰焰虫 + 糖果/碎片/进化  
- 原型：`tools/opengame-proto/forest-vite`  
- TD：`docs/product/tata-word-guard-forest-td.md`（塔塔 IP 未清关不上原名）

**结论：不新开「宝可梦式」第二宠物系统。** 开源只用来加强养成手感与动效。

### 开源候选

| 项目 | 许可 | 用途 | 贴 AE？ |
|---|---|---|---|
| [Capygotchi](https://github.com/capygotchi/capygotchi) | MIT | 喂养/互动/心情/疏忽后果 | **对照**森林家园轻养成，不替换塔防 |
| [Mochi](https://github.com/ultraelectronica/mochi) | MIT | 端侧陪伴宠、心情、小游戏 | 可选「桌宠」灵感；重 LLM 本地与 AE 伴读分流 |
| [Turtogatchi](https://github.com/kohkakohla/Turtogatchi) | 自称 MIT | 皮肤 gacha、库存、喂养 | 配件/皮肤经济参考 |
| [petevolution](https://github.com/shatanikmahanty/petevolution) | MIT | 进化示意 | 弱参考 |
| [octo_pet](https://github.com/johnuberbacher/octo_pet) | **GPL-3.0** | 喂养成长 | **不进闭源主链**；只可看交互 |
| PokedexGacha / Suimon 等 | 各异 | 图鉴+抽宠 | **禁 IP**；仅学库存/稀有度结构 |

### 建议复用方式

```
各模块学习行为 → 已有糖果/碎片规则（可扩展伴读完成奖励）
  → word_guard 背包兑换/升级/出战
  → 动效用 Rive/自有 webp，不引入第二套 PetId
```

Capygotchi 的「定时照顾」若要做，做成森林家园可选层，且服从防沉迷与学习优先。

### 下一验收

1. 对照 Capygotchi 状态机（hunger/happy）与 `WordGuardPetStage`，决定是否加「家园心情」字段。  
2. 列伴读/复习 → 糖果事件表（仍写进 word_guard，不新建 pets 服务）。

---

## 5. 短名单（建议 clone 验收的 6 个）

| 优先级 | 项目 | 线 | 验收命令意图 |
|---|---|---|---|
| P0 | hengya（读文档 + 架构图） | 语料 | 映射 AE corpus 字段 |
| P0 | mimir 或 Meilisearch | 语料检索 | 假数据搜索延迟 |
| P0 | holo_card | 动效 | 暗色样例卡截图 |
| P1 | card_3d_carousel / Gacha | 开包 | 与现有 overlay 节拍对比 |
| P1 | Capygotchi | 宠物手感 | 对照 word_guard 是否加家园层 |
| P2 | Tatoeba 抽样 + CEFR-SP | 语料补源 | 版权与 CEFR 校准可行性 |

不做：整 App 换皮、GPL 宠物进主链、宝可梦/未授权塔塔素材。

---

## 6. 明确暂缓的设计

在以上验收完成前，**不写**下列细稿也不开大 PR：

- 统一伴读 Shell 的完整 UI 重做  
- 宠物第二宇宙 / 对战联网  
- 闪卡券与十连保底（仍见 gacha PRD defer）  
- 端上大模型宠物聊天与伴读抢同一入口  

验收通过后，再开：`统一伴读 + 语料检索合同` PRD（见物能聊为参考实现）。

---

## 7. 验收记录（2026-12-06）

| 项 | 结果 | 证据 / 决定 |
|---|---|---|
| hengya | **通过（架构对照）** | README：corpus.db 建库、FTS+向量、AI 拆卡→待审、FSRS、MIT。映射 AE：`ik_corpus_*` = 主库；待审 ≈ `quality_status`；不把未审 LLM 句进推荐池 |
| 检索规模 | **通过（现阶段不装 Meilisearch）** | 本机无 docker/meilisearch；1000 条假 Atom `object+scene` 过滤 &lt;0.1ms。**&lt;1 万 Atom 维持现 API**；全文/纠错规模化再上 ECS Meilisearch。mimir 作可选端上子集，需 Rust，单独立项 |
| holo_card | **有条件通过** | pub.dev `holo_card` 0.1.0（陀螺仪+箔光）。GitHub clone 本环境 SSL 失败，未出截图。**合入前须暗色样例截图确认** |
| 开包 | **维持现状** | 继续 `flashcard_open_pack_overlay`；`card_3d_carousel`/Gacha 仅作节拍参考，不换引擎 |
| Capygotchi | **通过（不加深）** | MIT；喂养/心情/疏忽。对照 `WordGuardPetStage`（幼年/进化/终极）已够战斗养成。**本期不加 hunger/happy 家园层**；宠物事件仍进 word_guard |
| Tatoeba / CEFR-SP | **有条件** | 可作补源与 CEFR 校准；必须写 `ik_corpus_text_source`；不可当唯一主库 |

**合同已开：** `docs/product/unified-companion-corpus-contract.md`。

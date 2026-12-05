# words-flashcard（超哥的视界）调研与接入评估

> 调研日期：2026-12-06。仓库：`github.com/chaogevision/words-flashcard`（作者 chaogevision = 超哥的视界）。
> 结论以仓库 v2.7.0 的实际文件内容为准，均已实测。

## 一、确认是哪个项目

| 项 | 值 |
| --- | --- |
| 仓库 | `chaogevision/words-flashcard`（注意是 **words**，不是 word） |
| 语言 | Python（仅工具层，主体是 Markdown 协议 + JSON Schema） |
| 版本 | Skill Protocol 2.7.0 / Agent Contract 1.2.0 / Visual Spec V2 |
| 体量 | 49 star、21 fork，2026-10-01 建库，2026-11-08 最后一次提交 |
| 许可 | **仓库没有 LICENSE 文件**（GitHub license 字段为空） |

**它不是「一个词一张卡」的工具，而是一套「多词场景卡」生产协议**：一张卡装 3–5 个语义相关的词，画成一幅连贯场景，再用确定性排版把词形 / IPA / 中文释义 / 连接线画上去。

核心分工写死在 `SKILL.md` 里：

- **生成层**：只画场景插图，禁止出现任何教学文字（任何语言，包括招牌、标签）。
- **确定性层**：单词、IPA、中文、标签、连接线、Card ID、清单，全部由 `tools/compose_cards.py`（Pillow）渲染。

这条原则正好治住「图片模型把单词拼错」的问题，也是它和「直接让 AI 画单词卡」最大的区别。

## 二、实测结果

```bash
git clone https://github.com/chaogevision/words-flashcard.git
python3 tools/validate_package.py . --strict
```

- 直接 clone 后校验 **FAIL**：报 30 多个 `.git/*` 未列入 manifest，且 `file_count 77 != 106`。
- 用 `git archive HEAD | tar -x` 导出干净目录再校验：**PASS**（必需文件 54/54，13 个 schema 全部可解析）。

→ 接入时不要对带 `.git` 的目录做校验，先把工作树导出。

补充：本机 `python3` 没有安装 Pillow，跑 `tools/compose_cards.py` 会直接 `ModuleNotFoundError: PIL`。

## 三、数据结构（接入的关键）

```
VocabularyMaster[]        # 词表：保留原始拼写、IPA、释义、单元、页码
      ↓ Stage 03 Group（语义共现分组，不是固定 5 词）
CardPlan[]                # card_id / unit / targets[] / card_type / template_id / status
      ↓ Stage 04–05
SceneBrief + LayoutSpec   # 每个词一个 mapping mode（Object/Action/Relation/…）+ 锚点
      ↓ Stage 06–07
BaseIllustration          # 1 张/卡，零文字，必须附带 primary_art.png 作为图像输入
      ↓ Stage 08
ComposedCard              # Pillow 叠标签 + 连接线（connector.v3.light）
      ↓ Stage 09–11
APPROVED PNG + manifest + QA report
```

几个硬约束会影响我们怎么接：

1. **Stage 07 必须真的附 `assets/grade_style_references/<band>_art.png` 作为图像输入**，只写文字描述会被判 `STYLE_REFERENCE_UNAVAILABLE`，卡不能 APPROVED。→ 选用的图模必须支持参考图入参。
2. 画布固定 **1536×2048**（3:4），标签字号 60–76 px，硬下限 54 px；豆包工作 Adapter 只允许收紧、不允许放松。
3. 单卡 3–5 词最优，1–6 可接受，7+ 必须拆。
4. 质量门是真门：Stage 09 硬失败即无法 APPROVED，Stage 10 只修最小的那一层。

## 四、和 AcquireEnglish 现有结构的关系

现有单词卡是**一词一卡**：`DailyReviewWord.imageUrl` + `rich_word_card_panel.dart` 已经在渲染单张配图。

这套 skill 是**一图多词**，两者语义不同，直接塞进 `imageUrl` 会出问题：

- 用户在卡上看到 `dog`，但图里同时有 dog / cat / bird / rabbit / fish，指向不唯一；
- 如果沿用整张成品卡（带标签文字），又和 App 自己的排版重复一遍。

**所以不建议把它硬接到现有单词卡的 `imageUrl` 上。** 合理落点是新增一个「场景闪卡」模块：

| 方案 | 说明 | 成本 | 判断 |
| --- | --- | --- | --- |
| A. 新增场景卡模块 | 一张卡 = 一组 3–5 词，卡片可听音、点击标签跳词详情；数据表 `word_scene_cards(card_id, unit, targets[], image_key, status, qa_report)` | 中 | 推荐 |
| B. 只取 art-only 插图喂 `imageUrl` | 现有 UI 零改动 | 低 | 不推荐，多主体图对单词指认有歧义，违背该 skill 的设计前提 |

## 五、生产流水线怎么跑（服务端离线批处理）

它本质是「Agent 跑 11 个 Stage 的生产协议」，不是运行时接口。所以只能做成离线批处理，产物落 OSS：

```
单元词表（pack / 词书）
  → Stage 01–02：结构化校验（脚本，确定性）
  → Stage 03–06：分组 / 场景简报 / 版式 / 提示词（LLM，可用现有 DeepSeek/Qwen）
  → Stage 07：出场景图（图模，必须带 primary_art.png 参考图）
  → Stage 08：tools/compose_cards.py 叠字（Pillow + 字体）
  → Stage 09：tools/qa_check.py + 人工抽检
  → 上传 OSS  media/wordscenes/{card_id}.png
  → 写清单，App 端 GET /api/word-scenes/{unit} 拉列表
```

与仓库既有约定的对齐：

- 图片不进 APK，落 OSS，复用 `config.py` 里已有的 `oss_*` 与 `content_media.public_url()`；
- 字体是硬依赖：目标词（粗体、深海军蓝）、IPA、中文三套字体都要覆盖字形，服务器上需随包带字体文件；
- 数量估算：135 个关卡词量级 → 约 30–45 张卡（按每卡 3–5 词）。

## 六、风险与待确认

1. **无 LICENSE**：默认保留所有权利。商用（App 内分发、教辅印刷）前需要作者书面授权，或只作内部生产工具使用、不与仓库代码一起分发。
2. **Stage 07 的图模**：必须支持「参考图 + 禁止文字」的出图能力，且能稳定保持同一批风格。国内可用 Seedream 系列或通义万相，需确认参考图接口。
3. **LLM 依赖**：Stage 03–06 的分组质量直接决定成卡质量，需要人工过一次 Review Gate（协议里本来就有 Stage 03 Review Gate）。
4. **QA 成本**：Stage 09 的几何/锚点检查是脚本，但「场景是否自然、标签是否指对」仍需人眼抽检，不能全自动放行。

## 七、建议的下一步

1. 先用现有词表跑一个单元（5–10 张卡），人工过 Stage 03 Review Gate；
2. 定稿风格与字体，验收 3 张真机效果；
3. 验收通过再写 `services/api` 的场景卡表 + 读接口 + App 新页面；
4. 批量跑剩余单元。

> 备注：2026-12-06 早前一份《单词闪卡对接方案》把 BulkImagen（bulkimagen.com）误当成这个 skill，**该结论作废**。BulkImagen 是付费的通用批量生图服务，与本仓库无关；云主机上装的 `bulkimagen` skill 也已无用。

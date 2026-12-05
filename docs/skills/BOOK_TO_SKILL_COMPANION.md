# book-to-skill × AI 伴读 × 语料库

把教材 / 绘本 / 小说（自有或公版）接到 AcquireEnglish 的两条内容管线：

1. **数字人 AI 伴读**（绘本 + 小说）— 共享层教案 / 讨论题 / 跟读句，可选生成 Agent skill。
2. **语料库** — reading 文稿种子、主库句子候选、word_clips（有字幕时）、photo_learning（识物句时）。

Skill 安装位置：`.agents/skills/book-to-skill/`（Cursor 项目技能；`skills-lock.json` 可复装）。  
项目挂钩说明：`.agents/skills/book-to-skill/ACQUIREENGLISH.md`。

---

## 怎么调用

```text
/book-to-skill <本地文件或目录> [skill-slug]
```

| 项 | 建议 |
|---|---|
| 格式 | EPUB / PDF / DOCX / MD / TXT（绘本、小说、讲义） |
| `BOOK_TYPE` | 叙事 / 绘本 / 讲义散文 → **text**；编程/公式教材 → technical |
| 输出范围 | `BOOK_TO_SKILL_SCOPE=project` → 写到 `.agents/skills/<slug>/` |
| 远程 search MCP | 默认不用；只用本地合法副本 |
| 媒体 | 文本可进 ECS/OSS `reading`；**音频/插图永不进 APK** |

抽取脚本自检：

```bash
python3 .agents/skills/book-to-skill/scripts/extract.py --check
```

---

## 管线总览

```text
合法 EPUB/PDF/MD
    │
    ▼
/book-to-skill  extract  →  full_text.txt + metadata.json
    │
    ├─► 生成 SKILL.md + chapters/     （教练 Agent / 精讲原则）
    │
    ├─► tools/reading/book_to_skill_to_seeds.py --mode companion
    │         → 伴读教案草稿（outline / chunks / discussion_questions）
    │
    ├─► --mode reading   → 阅读文章草稿 JSON（段落，无音频）
    ├─► --mode corpus    → corpus_sentences 候选 JSONL（待补 bind_object）
    └─► --mode word_clips --srt … → 转调 srt_to_seeds（有声书对齐后）
```

对齐文档：

- 伴读产品：`docs/product/reading-companion-prd.md`
- 语料主库：`docs/product/corpus-prd.md`
- word_clips：`docs/WORD_CLIP_MEDIA.md`
- 拍照识物提炼：`docs/prompts/PHOTO_LEARNING_CORPUS_DISTILL.md`
- 阅读上架 / TTS：`tools/reading/README.md`、`docs/MEDIA_ECS.md`

---

## A) 数字人 AI 伴读用法

### 原则（与 PRD 一致）

- 共享层：文章、讲解大纲、读后讨论题、推荐跟读句 — **全员复用**，离线预生成。
- 个性化层：只返回「句子 ID + 命中词 ID」，**不让大模型逐句现生成分析**。
- **读中不提问**；读完再出「事实 → 观点 → 迁移」三层讨论。
- 跟读推荐制：每块 1～2 句，不强制每句。
- 数字人复用全局 avatar；讲解 / 提问 / 等待切动作即可。

### 步骤

1. 抽取并（可选）生成伴读教练技能：

```text
/book-to-skill ~/Books/pd/wizard-of-oz.epub oz-companion-coach
BOOK_TYPE=text。目的：数字人伴读教案技能。
请先 extract + analyze；确认后生成到 .agents/skills/oz-companion-coach/。
重点保留：章节结构、可跟读短句模式、读后讨论框架；不要整章摘要灌进 SKILL.md。
```

2. 从抽取 workdir 出伴读教案草稿：

```bash
python tools/reading/book_to_skill_to_seeds.py \
  --workdir "$BOOK_SKILL_WORKDIR" \
  --mode companion \
  --title "The Wonderful Wizard of Oz" \
  --cefr A2 \
  --audience kids \
  -o /tmp/oz_companion_plan.json
```

3. 人工 / Agent 审校后写入共享层（`ik_reading_course.discussion_questions` 等）；TTS 走 5060 Ti / ECS 队列，媒体键落 `media/reading/…`。

4. 数字人侧引用生成技能（Cursor）：「用 `oz-companion-coach` 按伴读 PRD 出第 3 章读后三问」。

### 可粘贴提示词 — 伴读教案

```text
你在为 AcquireEnglish「数字人 AI 伴读」写共享层内容。
输入：book-to-skill 抽取的章节文本（或 .agents/skills/<slug>/chapters/）。
约束：
- 对齐 docs/product/reading-companion-prd.md
- 读中不提问；讨论题只在读完
- 每块 4～5 句；每块推荐 1～2 句跟读（含本篇新词优先）
- discussion_questions：恰好 3 题，分层 fact / opinion / transfer；英文问句 + 一行中文提示
- 不要编造原文没有的情节；不要输出音频文件或要求把媒体打进 APK
- 密钥/评测走 ECS；失败文案用「评测服务暂未开通 / 请先登录」

输出 JSON：
{
  "title": "...",
  "cefr": "A2",
  "read_mode_support": "both",
  "chunks": [{"index":0,"sentences":["..."],"follow_read":[0]}],
  "discussion_questions": [
    {"tier":"fact","en":"...","zh_hint":"..."},
    {"tier":"opinion","en":"...","zh_hint":"..."},
    {"tier":"transfer","en":"...","zh_hint":"..."}
  ],
  "teach_script_outline": ["开场一句回顾", "跟读示范点", "收尾鼓励开口"]
}
```

### 可粘贴提示词 — 绘本 vs 长小说

```text
/book-to-skill ~/Books/pd/picture-book.epub picture-book-coach
BOOK_TYPE=text。绘本伴读：短句、重复句式、Kids/A1。
每页对应 1 个 chunk；跟读句优先 This is / I see / Look 句式。
讨论题要孩子能用单词或短句答。生成技能到 .agents/skills/picture-book-coach/。
```

```text
/book-to-skill ~/Books/authorized/novel.epub novel-companion-coach
BOOK_TYPE=text。长篇小说伴读：按章生成；DEPTH=reference。
每章只抽：人物状态变更、3 句可跟读、读完三问。
版权副本仅个人书架（import_local_epubs）；不要当公网 catalog 种子。
```

---

## B) 语料库用法

### 1. Reading 命名空间文稿

```bash
python tools/reading/book_to_skill_to_seeds.py \
  --workdir "$BOOK_SKILL_WORKDIR" \
  --mode reading \
  --title "Aesop · The Fox and the Grapes" \
  --cefr A2 \
  -o /tmp/aesop_reading_draft.json
```

草稿是**纯文本结构**。配套朗读上传到 OSS `reading/` 后再挂 URL；EPUB 二进制勿进 git。个人版权书用 `tools/reading/import_local_epubs.py`。

### 2. 主库 `corpus_sentences` 候选

```bash
python tools/reading/book_to_skill_to_seeds.py \
  --text "$BOOK_SKILL_WORKDIR/full_text.txt" \
  --mode corpus \
  --cefr A2 \
  --scene general \
  -o /tmp/book_corpus_candidates.jsonl
```

输出行带 `sentence_en`，`bind_object` / `core_words` 为空占位。用 Agent 或 `docs/prompts/PHOTO_LEARNING_CORPUS_DISTILL.md` 同类规则补全后，再并入 `shared/data/seeds/` 并用 `python tools/corpus/validate_seeds.py` 校验。

### 可粘贴提示词 — 主库蒸馏

```text
把下列英文句子蒸馏成 AcquireEnglish corpus_sentences JSONL。
规则见 docs/product/corpus-prd.md：
- 一句一个 bind_object（具体名词）
- sentence_type: noun | action
- core_words 带 pos/cefr/exams
- 不超纲、不编造原文没有的词
- 幼儿档句子 2～9 词优先
每行一个 JSON，不要 markdown。
```

### 3. word_clips（有声书 / 影视例句）

有时间轴时：

```bash
# 已知文本 + 音频 → 对齐（5060 Ti）
python tools/word_clips/align_audiobook.py ...

python tools/reading/book_to_skill_to_seeds.py \
  --mode word_clips \
  --srt /path/book.en.srt \
  --video-id audiobook_aesop_01 \
  --video-title "Aesop · Public Domain" \
  --video-url misc/word_clips/samples/aesop_01.mp4 \
  --license-status cleared \
  -o media/word_clips/audiobook_seeds.jsonl
```

无字幕片源：`/video-transcribe` → `tools/word_clips/video_notes_transcript_to_seeds.py`（见 `docs/skills/agent-skills-usage.md` §7）。

### 4. photo_learning

书本叙述句多数**不适合**识物库。若章节本身是「可见实物」短句（启蒙绘本），可先 `--mode corpus` 筛名词句，再按 `PHOTO_LEARNING_CORPUS_DISTILL.md` 转 `item_tag`；有字幕则优先 `tools/photo_learning/srt_to_corpus.py`。

---

## 推荐组合

| 目标 | 顺序 |
|------|------|
| 公版小说伴读上架 | `/book-to-skill` → `--mode companion` + `--mode reading` → TTS/插图 OSS → 审校入库 |
| 教学法书 → 教练 Agent | `/book-to-skill` → `.agents/skills/<slug>/` → 口语/语法流程引用 |
| 有声书进 word_clips | 对齐出 `.srt` → `--mode word_clips` 或 `srt_to_seeds.py` |
| 方案未定先对齐 | `/grill-me` 问伴读范围 → 再跑 book-to-skill |
| 系列伴读课 | `book-to-skill` 出原则 → `/teach` 工作区做课时 |

---

## 安全与合规

- skills.sh 对上游标了较高风险分（含本地抽取脚本）：**先读再跑**，只用可信文件。
- 版权书：个人学习副本走 `import_local_epubs` / personal ECS 路径，勿当公网种子、勿 `license_status=cleared`。
- 公版 / 书面授权才可 `cleared`。
- 不要把 Secret / `.env` / 媒体二进制提交进 git。

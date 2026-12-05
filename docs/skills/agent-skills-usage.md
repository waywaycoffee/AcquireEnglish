# AcquireEnglish Agent Skills 用法（项目内）

已通过 `npx skills add … -a cursor --copy` 安装到本仓库：

| Skill | 路径 | 上游 |
|-------|------|------|
| grill-me | `.agents/skills/grill-me/` | [mattpocock/skills](https://github.com/mattpocock/skills) |
| grilling | `.agents/skills/grilling/` | 同上（`grill-me` 的实际审问逻辑） |
| teach | `.agents/skills/teach/` | 同上 |
| book-to-skill | `.agents/skills/book-to-skill/` | [virgiliojr94/book-to-skill](https://github.com/virgiliojr94/book-to-skill) |
| product-launch-video | `.agents/skills/product-launch-video/` | [memex-lab/product-launch-video-skill](https://github.com/memex-lab/product-launch-video-skill) |
| baoyu-comic | `.agents/skills/baoyu-comic/` | [JimLiu/baoyu-skills](https://github.com/JimLiu/baoyu-skills) |
| video-notes | `.agents/skills/video-notes/` | [Paldom/video-to-skill](https://github.com/Paldom/video-to-skill) |
| video-transcribe | `.agents/skills/video-transcribe/` | 同上（字幕阶梯；语料优先用它） |
| video-keyframes | `.agents/skills/video-keyframes/` | 同上（画面关键帧；选题可选） |

锁文件：`skills-lock.json`（可用 `npx skills install` 复装）。

## 在 Cursor 里怎么调用

1. **新开 Agent 对话**（装完后最好重开一次，让技能列表刷新）。
2. 用 **斜杠 / 技能名**，或在消息里写「用 `skill-name` skill」：
   - `/grill-me` 或 `/grilling`
   - `/teach`
   - `/book-to-skill`
   - `/product-launch-video`
   - `/baoyu-comic`
   - `/video-transcribe` 或 `/video-notes`
3. `grill-me` / `teach` 默认 `disable-model-invocation: true`，**不会自动跳出来**，必须显式点名。
4. 不要改 `.cursor/rules/` 与 `AGENTS.md` 里的硬约束：密钥只在 ECS、音视频走 OSS、暗色优先 UI。这些 skill 只做内容/策划/教学产出，**不要**让它们往 APK 塞媒体或要求用户在设置里填 DeepSeek/腾讯密钥。

---

## 1. grill-me（+ grilling）— 需求审问

**做什么**：把方案拆成决策树，一轮一轮追问，每题给推荐答案，直到双方理解对齐；能查代码/环境的事实不问用户。

**何时用**：大功能开干前、PRD/交互有歧义、要压力测试「口语评测 / 网盘导入 / 数字人」等方案边界时。

**AcquireEnglish 用例**

- 新功能（一起学、剧场 Hub、拍照伴学）上线前对齐范围与非目标。
- 评测链路选型：SOE 走 ECS 代理 vs 开发者 BYOK。
- UI 改版前确认暗色默认、Sheet token、是否需要设计图确认。

**示例提示词**

```text
/grill-me
我们要做「剧场 Hub 的跟读闯关」：用户看短剧一句、跟读、拿 SOE 分、错词进复习。
请按 grilling 流程审问；优先对齐：目标用户、MVP 范围、和现有 /api/pronunciation 的关系、失败态文案（禁止引导填密钥）。
```

```text
用 grilling 审问：把 reading 语料的配套音频从本地缓存迁到 OSS 的上线计划。约束：媒体永不进 APK，ECS 可留迁移期缓存。
```

---

## 2. teach — 多会话教案工作区

**做什么**：把当前目录变成学习工作区（`MISSION.md`、`RESOURCES.md`、`lessons/*.html`、`reference/`、`learning-records/`），用检索练习 / 间隔 / 交错做小课，跨会话续学。

**何时用**：要沉淀「可复用教案」或给内部/创作者做某一主题的系列课时，而不是一次性闲聊答疑。

**AcquireEnglish 用例**

- 口语闯关：一课一技能（连读、弱读、语调）。
- 语法闯关：时态 / 从句一课一点。
- 内部培训：Flutter 暗色 tokens、ECS 代理约定、媒体命名空间。

**注意**：会在「运行 `/teach` 时的当前目录」写文件。建议单独目录，例如 `docs/skills/workshops/oral-linking/`，避免污染 `apps/mobile`。

**示例提示词**

```text
/teach 英语跟读评测里的连读（linking）
工作区请建在 docs/skills/workshops/oral-linking/
学员画像：中学生、CEFR A2–B1。每课要能映射到 App 里一句跟读 + 错音反馈文案。
```

```text
继续 /teach：根据 learning-records 出下一课，主题「过去完成时在叙事短剧对白里的用法」，产出 HTML 小课并附一句可进剧场 Hub 的例句。
```

---

## 3. book-to-skill — 教材 / 绘本 / 小说 → 技能 + 伴读 / 语料

**做什么**：把 PDF/EPUB/DOCX/MD 等拆成 `SKILL.md` + `chapters/` + glossary/patterns/cheatsheet，按章按需打开，而不是整书塞进上下文。抽取产物 `full_text.txt` 可再喂进薄适配器，接到数字人伴读与语料库。

**何时用**：自有/公版教材、绘本、小说要变成 Agent 技能，或要出伴读教案 / reading·corpus 种子草稿时。

**AcquireEnglish 用例**

- 数字人 AI 伴读（绘本 + 小说）：章节 → companion 教案草稿（讨论题 / 跟读块）。
- 语料库：reading 文稿草稿、`corpus_sentences` 候选、有字幕时转 word_clips。
- 《雅思口语》/ 校内讲义 → 口语教练参考技能；语法闯关文稿 → 出题原则技能。
- `docs/MEDIA_ECS.md` → 运维 checklist 技能（仅自有文档）。

**安全提示**：skills.sh 对 `book-to-skill` 标了较高风险（含本地抽取脚本）。只用自有合法副本；先读脚本再跑；远程 `search` MCP 默认不用。

**完整 playbook**（可粘贴提示词）：`docs/skills/BOOK_TO_SKILL_COMPANION.md`  
**挂钩说明**：`.agents/skills/book-to-skill/ACQUIREENGLISH.md`

**示例提示词**

```text
/book-to-skill ./docs/MEDIA_ECS.md media-ecs-ops
只抽取可执行原则与 anti-patterns，生成技能到 .agents/skills/media-ecs-ops/
```

```text
/book-to-skill ~/Books/pd/wizard-of-oz.epub oz-companion-coach
BOOK_TYPE=text。数字人伴读教案技能；对齐 reading-companion-prd（读完再讨论）。
生成到 .agents/skills/oz-companion-coach/。
```

```text
/book-to-skill ~/Books/my-ielts-speaking.pdf ielts-speaking-coach
书是自有副本。输出面向「口语教练 Agent」：框架、评分维度、示范问法；章节按需加载。
```

抽取完成后：

```bash
python tools/reading/book_to_skill_to_seeds.py \
  --workdir "$BOOK_SKILL_WORKDIR" \
  --mode companion --title "Oz" --cefr A2 \
  -o /tmp/oz_companion_plan.json

python tools/reading/book_to_skill_to_seeds.py \
  --text "$BOOK_SKILL_WORKDIR/full_text.txt" \
  --mode corpus --cefr A2 \
  -o /tmp/book_corpus_candidates.jsonl
```

---

## 4. product-launch-video — 发布向 Remotion 视频

**做什么**：从产品 brief / 截图出发：审美方向 → `storyboard.json` → Remotion 实现 → 节奏与成片检查。适合宣传片，不只是 PPT 翻页。

**何时用**：应用商店预告、版本发布、投资人/渠道 demo。完整成片需要 Remotion、可选图生/TTS；没有素材时也可先只要分镜与脚本。

**AcquireEnglish 用例**

- 「跟读 + 剧场 + 复习」30–60s 发布片。
- 新功能（拍照伴学 / 一起学）功能预告。
- 落地页 / 小红书 / B 站封面向竖版或 16:9。

**约束**：成片与素材不要塞进 `apps/mobile/assets`；导出后上传 OSS 或放营销仓。UI 截图请用现有暗色界面。

**示例提示词**

```text
/product-launch-video
产品：AcquireEnglish。受众：中学生家长与自学青年。核心信息：用剧场跟读把「听懂」变成「说得出」。
时长 45s，16:9，中文旁白。资产：我会提供 3 张暗色 UI 截图。先出审美方向 + storyboard，确认后再写 Remotion。
```

```text
用 product-launch-video：先只要中文旁白脚本 + 分镜表（不要编码）。场景：口语评测从开口到出分再到错词复习。
```

---

## 5. baoyu-comic — 知识漫画

**做什么**：教育向分镜漫画（多种画风/语气），按页出图；Cursor 下可用内置 `GenerateImage`。适合讲解与社区图文，不是 App 内嵌资源流水线。

**何时用**：语法点漫画、功能导读、社区/小红书图文、Logicomix 风格人物小传。

**AcquireEnglish 用例**

- 「现在完成时 vs 一般过去」一页漫画。
- 「为什么跟读要听原句再开口」产品导读。
- 社区打卡激励故事（注意版权与原创，勿抄教材插图）。

**示例提示词**

```text
/baoyu-comic --lang zh --art manga --tone warm
用漫画讲：跟读时先听一遍再开口，以及 SOE 分数低时该看错词而不是重录十遍。受众：初中生。输出到 docs/skills/comics/shadowing-loop/
```

```text
/baoyu-comic --lang zh --style ohmsha
把「定语从句 that/which」讲成 4 页知识漫画，每页一个可跟读的例句，适合进语法闯关前导读。
```

---

## 7. video-notes / video-transcribe — 视频 → 语料

**做什么**：把 YouTube / 本地视频变成带时间戳的转写（`transcript.json`），可选再写成带截图的学习笔记（`note.md`）。字幕阶梯：创作者字幕 → 原语种自动字幕 → 本机 Whisper（不用机器翻译轨）。

**何时用**：单条片源要进 word_clips；需要质量门禁（`pass` / `warning` / `fail`）；或先写选题笔记再决定是否入库。

**AcquireEnglish 用例**

- 候选口语/影视例句片：先 `/video-transcribe`，再用适配器灌种子。
- Bob/Volka 等**已有可下载 EN CC** 的频道：继续 `ingest_youtube_en_srt.py`，不必走本 skill 整频道 ASR。
- 媒体仍上传 OSS；默认 `license_status=pending_rights`。

**示例提示词**

```text
/video-transcribe https://www.youtube.com/watch?v=…
只要英文字幕/转写，工作目录放 /tmp/ae-vt-demo；优先平台 EN 字幕，没有再 ASR；不要整频道下载。
```

```text
/video-notes https://www.youtube.com/watch?v=…
帮我做口语语料选题笔记：哪些句子适合跟读/单词卡；转写优先 EN 字幕。
```

转写完成后：

```bash
python tools/word_clips/video_notes_transcript_to_seeds.py \
  --workdir /tmp/ae-vt-demo \
  --video-url misc/word_clips/samples/demo/<id>.mp4 \
  --srt-out tools/word_clips/cache/samples/demo/<id>.en.srt \
  -o tools/word_clips/cache/video_notes_seeds.jsonl
```

详见 `.agents/skills/video-notes/ACQUIREENGLISH.md` 与 `docs/WORD_CLIP_MEDIA.md` §D。

---

## AI 伴学五面（伴读 / 识物 / 陪看 / 口语课 / 单词）

产品面 ↔ grill-me vs teach、粘贴提示词、首轮顺序：见 **[AI_COMPANION_GRILL_TEACH.md](./AI_COMPANION_GRILL_TEACH.md)**。  
Cursor 规则：`.cursor/rules/ai-companion-grill-teach.mdc`（用户点名这些功能时 agent 应跟该速查）。

## 推荐组合

| 目标 | 顺序 |
|------|------|
| 新功能从 0 到可开发 | `grill-me` → 实现 →（可选）`product-launch-video` |
| AI 伴学五面策划 | 见 `AI_COMPANION_GRILL_TEACH.md`：先 grill 一面 → 确认 → `/teach` 建 workshop |
| 教材进教练 Agent | `book-to-skill` → 在口语/语法流程里引用生成技能 |
| 绘本/小说伴读 | `book-to-skill` → `book_to_skill_to_seeds.py --mode companion|reading` → OSS TTS |
| 书本进主库/词卡 | `book-to-skill` extract → `--mode corpus` / 有字幕则 `--mode word_clips` |
| 系列课时 | `teach` 工作区；难点再用 `baoyu-comic` 做导读图 |
| 版本营销 | `grill-me` 对齐卖点 → `product-launch-video` / `baoyu-comic` |
| 视频进语料库 | `/video-transcribe` → `video_notes_transcript_to_seeds.py` → OSS 上传 / JSONL |

## 更新 / 复装

```bash
cd /path/to/acquireEnglish
npx skills update -p -y          # 按 skills-lock 更新项目技能
npx skills install               # 从 lock 复装
```

## 与现有项目技能的关系

- `docs/skills/photo-learning-coach/`：业务自定义 skill（拍照伴学），与本次 GitHub 技能并存。
- 本次技能装在 **项目** `.agents/skills/`，团队克隆后可用 `npx skills install` 对齐；未装到 `~/.cursor/skills/` 全局目录。

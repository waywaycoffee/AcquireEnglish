# AI 伴读老师 · 自动剪辑成片架构

> 状态：**研究定稿**（2026-12-06）· 未改业务代码  
> 对齐：`ai_teacher_auto_edit_research_brief.md`、`ai_teacher_content_ops_playbook.md` §2、`neonclipping_meiju_plan.md`（defer）  
> 约束：本机 5060 Ti 只跑 ASR/可选口型实验；DeepSeek / DashScope 密钥只在 ECS；成片与整季不进 APK、不进 git。

---

## 0. 结论（先看这段）

**从 L1 开工，第一周交付一条「卡片老师」mp4，不把 L2 数字人当主路径。**

| 级 | 含义 | 现在 |
|---|---|---|
| L0 | 讲解稿 + 时间轴，人在剪辑软件里剪 | **已有**。DH/Friends 各 5 份稿在 `pilot_teacher_scripts/`；窗在 `drama_highlights.json` |
| **L1** | 自动切引用、叠字幕、导出可复现时间线 | **开工级**。真相源是一份 shot JSON，不是某款剪辑软件的工程文件 |
| L1 成片 | 用同一份 JSON 合成 60–90s mp4（固定老师声线 + 板书卡 + 片尾） | **Week 1 演示**。画面是字卡，不是人脸 |
| L2 | 全自动：口型数字人 + 无审上传 | **不做**。口型最多以后在 5060 Ti 上做单段实验 |

观感目标是 playbook 里的「冷静家教」：每集 1 个语言点，引用是证据。字卡 + 固定声线能达到；LiveTalking 脸做不到更稳，还把 GPU 直播链路拖进发布。

两条片子不要混：

| 产物 | 给谁 | 时长 | 字幕 | 放哪 |
|---|---|---|---|---|
| 剧场高光（已有） | App 跟读 / 随时问 | 原料窗约 60–180s | OSS **softsub**，不烧进画面 | `course/{slug}/hl/{clip_id}/` |
| 站外成片（本架构） | B 站 | 60–90s，其中引用 ≤25s | 引用段 **烧录** EN，可叠 ZH | 运营本地盘 → 人审后上传。默认不进 OSS、不进 App 播放 |

App 继续播高光 + 外挂字幕。烧字成片进 App 会破坏跟读高亮（NeonClipping 调研已写过同一条）。

---

## 1. 成片自动到哪一步

### 1.1 流水线（人只站在三个闸门）

```
OpenList 整季（私有，不进 OSS）
        │
        ▼
[已有] 字幕就绪 → attach-subs / WhisperX→DeepSeek
        │
        ▼
[已有] 人工锁原料窗 → drama_highlights.json
        │         ingest_drama_highlight_clips.py（ffmpeg 切 hl）
        ▼
[已有] OSS hl.mp4 + en.srt + zh.srt
        │
        ▼
[新] 引用窗 quote_span（≤25s，话轮闭合）── 闸门 A：人确认这一刀
        │
        ▼
[已有稿] pilot_teacher_scripts/*.md ── 闸门 B：人改口播 1 遍
        │
        ▼
[新] shot JSON（A–E 时间线，可复现）
        │
        ├─ ffmpeg：从 hl 再切引用 + 烧字幕
        ├─ ECS CosyVoice：A/C/D/E 口播（声线锁定）
        └─ ffmpeg concat：字卡 + 引用 + 跟读静音 + CTA
        ▼
本地 mp4 + shot JSON
        │
        ▼
闸门 C：人过版权/质量清单 → 手动发 B 站 → 把 BV 记回 clip_id
```

自动的是「锁窗和改稿之后的合成」。不自动的是：选哪一集进 manifest、引用刀口、口播终稿、点发布。

### 1.2 为什么不是停在 L0，也不是直接 L2

L0 的缺口就是 playbook §11.5 blocker 4：讲解稿在，成片没有。再写一版稿不会变成可发的片。

L1 若只导出 Premiere / CapCut 工程，人仍是剪辑师，周产能锁在剪辑软件里。brief 要的是半自动到全自动，所以时间线必须能被脚本直接渲染。

L2 的「老师出镜口型」不进前 30 天：LiveTalking 在本仓库是口语课的**实时**形象（`tools/oral_coach`，默认 `100.115.252.55:8010`），不是批量成片器。5–8 秒钩子上的嘴型失败会比纯字卡更像搬运号。

### 1.3 Week 1 用哪一条窗

**`dh-s01e01-pilot-intro`（Mary Alice 开场旁白）。**

- `softsub_status: oss_ready`，EN/ZH 已在 OSS。
- 稿已按 A–E 写好：`tools/video/out/pilot_teacher_scripts/dh_01_polish_routine.md`。
- 语言点一句：*quietly polishing the routine of my life*。
- 原料窗 16180–136180 ms（约 120s）是 **App 高光**，不是 B 站引用。成片 B 段必须从这条高光的字幕里再切出含该句的完整 cue，≤25s。

Friends 五窗 `softsub_status: video_ready_needs_whisperx`，5060 Ti 的 SSH 还没开。没有对齐字幕就不要做第一支成片。

---

## 2. 技术选型

### 2.1 成片引擎

| 方案 | 优势 | 劣势 | 贴 AE 规则？ |
|---|---|---|---|
| **ffmpeg 拼时间线（推荐开工）** | ECS 切高光已经在用（`ingest_drama_highlight_clips.py` 的 `_ffmpeg_clip`：`-ss` + libx264 + AAC）。无新运行时。引用段能按毫秒切、能烧 ASS | 字卡/倒计时观感朴素；复杂动效要手写 ASS 或 PNG 序列 | **贴**。媒体留在运营盘；密钥不进剪辑器；不把成片打进 APK |
| **Remotion（推荐作为字卡第二阶段）** | 仓库已有 `product-launch-video` 技能。板书、倒计时、片尾二维码是它的强项。输入仍是 shot JSON | 要 Node + Chromium；版权引用段仍应交给 ffmpeg 预切，不要让 Remotion 去拉整季 | **可贴**，前提是只渲染 A/C/D/E 字卡，B 段用 ffmpeg 预切片。不要变成第二套选片器 |
| CapCut / 剪映草稿 | 人剪时手感好 | 无稳定公开草稿 API；格式随版本破；不能当 CI/ECS 真相源 | **不作为引擎**。人审时可以对照 shot JSON 在剪映里改一版，改完以重新导出的 mp4 为准，不回写封闭工程 |
| Premiere / DaVinci 工程 | 精修强 | 同左，且不能无人值守 | 只作人审可选工具 |
| NeonClipping | 本机竖屏高光 | 能量向、默认烧字 9:16、AGPL；与「一语言点 + 横屏教学」相反 | **明确 defer**。见 `neonclipping_meiju_plan.md` |

**合成分工（定稿）：**

1. **shot JSON** 是唯一时间线真相（建议以后落在 `tools/video/out/edits/{clip_id}.json`，本轮不写代码）。
2. **B 段**永远是 ffmpeg：输入 = 已上 OSS 的 hl mp4（或 ingest 时留下的本地 hl），不是 OpenList 整季。烧录只发生在这一段。
3. **A/C/D/E** Week 1 用 ffmpeg + ASS/PNG 字卡；观感不够再把这四段换成 Remotion，B 段拼接方式不变。
4. 成片分辨率跟高光走（源是横屏剧），不转 9:16。小红书竖版是以后的二次裁切，不是主时间线。

### 2.2 TTS 与老师声线

**用 ECS 上已有的 DashScope CosyVoice，声线锁 App 中教腔。**

| 项 | 定稿 |
|---|---|
| 供应商 | 阿里云 DashScope CosyVoice（与阅读朗读、导师回复同一家） |
| 声线 | `tutor_tts_voice_cn`，默认 **`longanfengyue`**（`services/api/app/config.py`；`tutor_persona.tts_voice_for_style`） |
| 风格标记 | `cn_teacher`：中文讲逻辑，关键词和目标句保持英文 |
| 密钥 | 只在 ECS `DASHSCOPE_API_KEY`。剪辑脚本调用 ECS 已有 TTS 能力，不在运营机、不在 APK、不在 shot JSON 里放 key |
| 不用 | Edge Neural（`oral_coach` 兜底，和 App 伴读不是同一张嘴）；本机克隆音（30 天不需要，且多一张「脸」要维护） |
| 外教腔 | `longxiaocheng_v3.1` 留给 App 里用户切换。站外成片默认中教，避免一条片一个声 |

口播文本走现成清洗规则：`text_for_tts()` 去掉 Markdown。A/C/E 是短句；D 的目标句单独一条，后面跟 **两遍跟读的静音**（不把静音生成进 TTS）。

失败时：成片可以先出「有字无声」的检查片，标 `tts_status: pending`。没有声线的片不能当发布片。

### 2.3 口型 / LiveTalking

**30 天不上。**

| 事实 | 含义 |
|---|---|
| `AVATAR_PROVIDER` 默认 `livetalking`，地址在 5060 Ti `:8010`，公网经 ECS 反代 | 这是口语课实时口型，会话级，不是离线渲染器 |
| GPU 规则要求口型实验在本机 5060 Ti 做 | 即便以后做，也是本机离线渲 5–8s 钩子，不把 `:8010` 直播灌进成片 |
| 人设是「靠谱家教」不是数字人主播 | 字卡 + 同一 CosyVoice 已经和 App 是同一个人；脸不一致反而穿帮 |

若 Week 4 之后仍要试：只渲 A 段，失败则回退字卡，且不阻塞发布。

---

## 3. 和 App「伴读」同人设

### 3.1 共用什么，不共用哪段 prompt

两边是**同一个老师、两种话轮**，不是同一条 system prompt。

| | 站外成片 | App「随时问伴读」 |
|---|---|---|
| 人设 | playbook §2.1：AE 伴读老师，冷静、具体、一集一点 | `tutor_persona.py` 的 `【爱快英语·伴学人格】`，默认中教腔 |
| 结构 | 锁死 A–E（钩子→引用→讲解→跟读→导流） | `ask_anytime`：直接答 → 一句英文 → 可选一句轻纠错，说完就停 |
| 生成 | 离线稿，人改一遍，再 TTS | 在线 `POST /api/learn-loop/tutor/ask`，`companion_mode=ask_anytime`，`material_type=episode` |
| 声 | 成片预合成 `longanfengyue` | 同一 `tts_voice_for_style(cn_teacher)` |

不要把 A–E 口播塞进随时问的 system prompt。随时问被要求「不要布置作业、不要强推跟读流程」；成片的 D 段正好是跟读。混用会让 App 里的老师变成另一套课。

要共用的是**事实层**，不是话术层：

- `clip_id`
- `teach_point`（manifest 已有字段）
- 目标句原文（与 D 段、跟读字幕同一句）
- 一个替换表达（稿里 C 段那一句）
- 声线 id：`longanfengyue`

以后写稿的提示词应是 `tutor_persona` 的**旁支**：继承人格标记和中教腔，另加 playbook 的时长和「只钉 1 点」。随时问侧只在上下文里带上 `teach_point` + 目标句，让用户问「这句什么意思」时和成片不打架。本轮不改 `tutor_persona.py`。

素材精讲 `daily_lesson` 更接近成片节奏，但它是多轮对话状态机。成片仍用静态 A–E，不走课堂 FSM。

### 3.2 深链：BV 怎么绑 clip_id

**`clip_id` 是主键。BV 是发布记录，不能反过来当内容 id。**

今天 App 没有 `?clip=` 参数。路由 `/drama` 只重定向到 `/library?tab=drama`。高光课 id 约定已经存在：

- 课程：`drama-hl-{seriesSlug}`（例 `drama-hl-desperate-housewives`）
- 单集：`dh-hl-{clipId}`（`DramaHighlightClipDto.episodeId`）
- 播放列表来自 `GET /api/drama/highlights`，`watch_url` 指向 OSS 高光，不是 B 站

站外文案（人能跟着点的，现在就能写进片尾）：

> App → 剧场 → 绝望主妇 → Mary Alice 开场旁白

机器绑定（以后做，本轮不改路由）：

```text
/library?tab=drama&series=desperate-housewives&clip=dh-s01e01-pilot-intro
```

打开剧场并滚动/进入该窗。未登录或参数缺失时，停在剧场列表，不要落到空下载页。

建议以后在 `drama_highlights.json` 的 clip 上追加只写字段（实现时再加，现在没有）：

```json
{
  "quote_span": { "start_ms": 0, "end_ms": 0, "note": "相对本条 hl，≤25000，话轮闭合" },
  "publish": {
    "bvid": "",
    "title": "",
    "published_at": ""
  }
}
```

`quote_span` 相对 **hl 成片** 的 0 点，不相对整集。这样运营机只需要 OSS 上的短片，不必再打开整季 mkv。B 站简介同时写人话路径和 `clip_id`，便于对账。

App 冒烟仍走 playbook：剧场 → 海报 → 精选片段 → 跟读或浮球「随时问伴读」。成片上线的前提是这条高光在 App 里能播、EN softsub 在。DH-01 满足；Friends 不满足。

---

## 4. 版权与平台

这是运营清单，不是法律意见。任一条不满足就不发（与 playbook §6 一致）。

### 4.1 引用怎么用

- 站外画面里的剧集只出现在 B 段，**≤25s**，且短于讲解体感（A+C+D+E 加起来应明显长于引用）。
- 刀口对齐字幕 cue：话轮闭合，不从句中切开。DH-01 的目标句是旁白整句 *In truth, I spent the day… quietly polishing the routine… gleamed with perfection.* 周围多切几个字可以，切成 120s 高光不行。
- 不剧透该集后文；不说「全集 / 资源 / 网盘 / 提取码」。
- 简介固定句式：教学讲解，短引用，只学一个语言点。点名剧名、季集、语言点。
- 片尾 CTA 指向具名窗，不指向「免费看剧」。

### 4.2 什么可以上 OSS / git / APK

| 可以 | 不可以 |
|---|---|
| 已有策略：hl 短片 + softsub 在 `course/{slug}/hl/{clip_id}/` | 整季 mkv 上 OSS、进 git、进 APK |
| shot JSON、口播稿（短句，已在 `pilot_teacher_scripts/`） | 把烧录成片当成 App 的 `watch_url` |
| 本机运营盘上的成片母带，人审后上传 B 站 | 成片进 `apps/mobile/assets` |
| | 无审 API 自动投稿 |

成片母带默认留在运营盘。若以后要备份，用私有前缀且与 App 播放清单隔离；在那之前不增加 OSS 成片路径。

### 4.3 B 站发布 checklist（人点发布前）

1. 成片能从头播到尾：A 钩子、B 引用、C 释义+为什么+1 个替换、D 目标句+两遍静音、E 具名 CTA。
2. 引用 ≤25s；目标句与稿、与 App 高光字幕一致。
3. 烧录字幕不挡脸关键区，中英都可读；音画同步。
4. 声线是 `longanfengyue`（或当次明确记录的同一 id），没有第二个人声。
5. 标题像课，不像切片合集。例：`今天只学一句：quietly polishing the routine｜绝望主妇 S01E01`。
6. 简介含：教学讲解 / 短引用、语言点、`clip_id`、`App → 剧场 → 绝望主妇 → Mary Alice 开场旁白`。
7. 分区走知识/教育类；标签含剧名 + 英语学习，不含「全集」「资源」。
8. 封面是字卡或剧照+大字语言点，不做成纯爽点拼图。
9. App 内同一 `clip_id` 可播且 EN softsub 可用。否则不下片。
10. 发布后把 BV 记到该 `clip_id`（表格或以后的 `publish.bvid`）。BV 丢了还能用 clip_id 对回剧场。

小红书是辅渠道：同一母带另裁竖版，CTA 文案相同。不在 Week 1。

---

## 5. 30 天实施切片

人工闸门始终是三个：**锁引用刀（A）、改稿（B）、过审发布（C）**。原料窗 DH 已锁（`srt_locked`），不必重做。

### Week 1 — 一条能播的 DH-01（可演示）

只做 `dh-s01e01-pilot-intro`。不扩 Friends，不改 App 路由。

| 天 | 产出 | 谁 |
|---|---|---|
| 1 | 从 hl 的 `en.srt` 标出含 *quietly polishing* 的 cue，写成 `quote_span`（相对 hl，≤25s）。人看画面确认话轮 | AI 标 → **闸门 A** |
| 1 | 人把 `dh_01_polish_routine.md` 口播改到能直接念 | **闸门 B** |
| 2 | shot JSON：五段时长、口播文本、板书三词 `polish / routine / gleam with perfection`、CTA 文案、声线 id | AI |
| 3 | ECS 合成 A/C/D/E 的 mp3（`longanfengyue`）。D 段 mp3 只含目标句一遍，静音在时间线里留 | AI，密钥在 ECS |
| 4 | ffmpeg：hl 上切 B 段并烧 EN（+ZH）→ 字卡 → concat → 本地 60–90s mp4 | AI |
| 5 | 人看片，对 §4.3 的 1–4、9。不过就不发 | **闸门 C**（本周可以只内部看，不必上传） |

演示成功的定义：运营盘上有一条 mp4，顺序是 A–E，B 段能听清原句，C 段声线稳定，片尾念出剧场路径和窗标题。不要求 Remotion，不要求 BV。

### Week 2 — 观感与一条真发布

- 若 Week 1 字卡显廉价：只把 A/C/D/E 换成 Remotion，B 段仍是 Week 1 的 ffmpeg 切片。
- 固定封面和片尾版式（深色底，与 App 暗色一致；不在本文件里做视觉稿）。
- **闸门 C 通过后人工上传 1 条**，简介按 §4.3，记录 BV。
- 用同一 JSON 渲染 DH-02 检查片，验证模板不是 DH-01 硬编码。

### Week 3 — 产能，仍不过闸

- 周一：从已锁的 DH 五窗里出 5 份 shot JSON（稿已在）。
- 人每天 30–45 分钟：刀口、改稿、看片。目标 3 条内部成片，发布仍逐条人工。
- Friends 只有在 5060 Ti 上 WhisperX 出了 EN、ECS 译完 ZH、人把 provisional 毫秒收成话轮之后，才允许进这条流水线。

### Week 4 — 导流对账，不自动化投稿

- 每条已发片的简介都能走到「剧场 → 剧名 → 窗标题」。
- 抽查：站外片的目标句 = App 跟读句 = `teach_point`。
- 统计完播只用于决定下周语言点，不用于自动加更。
- 深链 `series` + `clip` 查询参数可以在这周单独立项；不在成片引擎里顺手改播放器。

---

## 6. 明确不做

| 不做 | 原因 |
|---|---|
| 无审自动发布（含 B 站投稿 API 全自动） | 版权和质量闸门必须人点 |
| 整季上 OSS / git / APK | 原料留 OpenList；OSS 只有 softsub + 短高光 |
| 烧录成片替换 App `watch_url` | App 要 softsub 跟读 |
| NeonClipping 当主剪辑器 | 竖屏能量向、烧字、AGPL；已 defer |
| LiveTalking / 口型数字人进 30 天主路径 | 实时形象 ≠ 成片；穿帮风险高于字卡 |
| 用 CapCut 草稿当时间线真相 | 无稳定 API |
| 成片声线改用 Edge / 每集换嘴 | 和 App 中教腔 `longanfengyue` 分家 |
| 把 A–E 口播写进随时问 system prompt | 两种话轮，见 §3.1 |
| Friends 在 softsub 对齐前成片 | 刀口会对不齐目标句 |
| 闪卡、兴趣片库审计、整季灌进兴趣 film | 别的线，不绑本架构 |
| 本轮改 `drama_highlights` 结构、路由、ingest | 用户要求先研究；上面的字段都是以后的合同 |

---

## 7. 实现时的最小合同（尚未编码）

shot JSON 草图，供 Week 1 开工时照抄，现在不落文件：

```json
{
  "clip_id": "dh-s01e01-pilot-intro",
  "series_slug": "desperate-housewives",
  "teach_point": "quietly polishing the routine of my life",
  "voice_style": "cn_teacher",
  "voice_id": "longanfengyue",
  "source_hl": "course/desperate-housewives/hl/dh-s01e01-pilot-intro/video.mp4",
  "quote_span": { "start_ms": 0, "end_ms": 0, "max_ms": 25000 },
  "segments": [
    { "id": "A", "kind": "card", "dur_ms": 8000, "vo": "今天只学这一句：quietly polishing the routine of my life。" },
    { "id": "B", "kind": "quote", "burn": ["en", "zh"] },
    { "id": "C", "kind": "card", "board": ["polish", "routine", "gleam with perfection"] },
    { "id": "D", "kind": "shadow", "line": "quietly polishing the routine of my life", "repeats": 2, "silence_ms": 4000 },
    { "id": "E", "kind": "cta", "vo": "完整跟读和纠音在 AcquireEnglish。剧场，绝望主妇，Mary Alice 开场旁白。" }
  ],
  "dest": "local-ops-disk-only"
}
```

验收命令（实现之后，不是现在）：

1. `quote_span` 时长 ≤ 25s，且落在某一条 EN cue 的起止之内或刚好盖住完整 cue。
2. concat 后总长 60–90s，五段 id 顺序为 A-B-C-D-E。
3. 成片路径不在 `apps/mobile/`，不在 git。
4. 片内听不到第二个说话人；TTS 请求发往 ECS，日志里不出现 API key。

人说「可以做」之后，第一刀只实现：读 DH-01 稿 + OSS 高光字幕 → 写出 shot JSON → ffmpeg 出一条本地 mp4。路由、manifest 新字段、Remotion、投稿，都排在这条片能看之后。

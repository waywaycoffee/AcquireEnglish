# AI 伴读老师 · 站外内容运营 Playbook

> 状态：**策略已定调**（2026-12-06） · **Pilot: DH + Friends 已开跑**（见 §11）  
> 相关计划：`tools/video/out/openlist_meiju_learning_plan.md`（网盘原料 / App 剧场）  
> 相关：全自动操作手册 `docs/ops/cursor_full_auto_playbook.md`（零基础下指令 / 审计 / 多 AI）  
> 本文只做**可执行运营手册**；整季不进 git/APK；NeonClipping / flashcards 仍为 non-goals。

---

## 1. North star（一句话）

**站外持续产出「靠谱 AI 伴读老师」短内容（教学讲解 + 短引用），导流进 App；网盘整季只作原料，精华短片上 B 站（主）/ 小红书（辅），App 内播片必有伴学。**

---

## 2. Teacher persona + 单集固定模板

### 2.1 Persona（固定人设，勿周周换脸）

| 维度 | 定稿 |
|---|---|
| 称呼 | 「AE 伴读老师」（口播可简称「老师」） |
| 气质 | 冷静、具体、可跟读；像靠谱家教，不像网红剪辑号 |
| 立场 | 先教一句能用的，再秀剧情；引用是证据，不是卖点 |
| 难度默认 | B1 对话窗；每集只钉 **1 个语言点**（词组 / 句型 / 语用） |
| 禁忌 | 剧透整集、堆词表、尬梗、无字幕硬剪、「全集免费看」话术 |

### 2.2 单集结构（60–90s，结构锁死）

| 段 | 时长 | 画面 / 内容 | 口播要点 |
|---|---|---|---|
| A. 钩子 | 0–8s | 老师出镜或字幕大字 | 「今天只学这一句：…」点出场景（开会/道歉/拒绝…） |
| B. 短引用 | 8–35s | 剧集原片窗 15–25s + 硬烧/软烧 EN（可叠 ZH） | 静默或极轻旁白；**必须完整对话回合**，不从句中腰斩 |
| C. 讲解 | 35–65s | 老师 / 板书 / 关键词高亮 | 释义 → 为什么这样说 → **1 个替换表达** |
| D. 跟读 CTA | 65–85s | 目标句大字 + 倒计时/波形占位 | 「跟我读两遍」；给静默空隙 |
| E. 导流 | 末 5–10s | App 二维码 / 口令 / 深链文案 | 「完整跟读+纠音在 AcquireEnglish」；**点名对应课名/窗 ID** |

**成片验收**：A–E 齐全；引用 ≤25s；教学点 = 1；片尾能落到 App 某一具体伴学入口。

---

## 3. Pipeline（网盘 → 发布 → App）

每条短片按序过闸；任一步红灯则停，不跳步发布。

| # | 步骤 | 做什么 | 产出 | 谁 |
|---|---|---|---|---|
| 0 | 原料锁定 | 选定 1 部剧、OpenList 绝对路径；确认侧车/内嵌 EN 字幕有无 | 盘点行（剧/季/集/路径/字幕） | Human |
| 1 | 字幕就绪 | 拉 EN；缺 ZH → ECS DeepSeek 译；双侧缺 → 本机 WhisperX→EN→译 ZH | `en.srt` + `zh.srt` | AI 脚本 + Human 抽检 |
| 2 | Softsub 上云 | `attach-subs --push-oss`（或 backfill）；**整季视频不进 OSS** | OSS softsub 侧车 | AI/脚本 |
| 3 | AI 选窗 | 按对话密度/场景标签出候选窗（60–180s 原料窗）；人工锁 5 条 pilot | `start_ms`/`end_ms` + 一句教学目标 | AI 候选 → Human 拍板 |
| 4 | 写进 highlights | 写入 `drama_highlights.json`（或新 `series_slug`）；跑 highlight ingest | hl 短 clip + 切片字幕（可上 OSS `course/{slug}/hl/`） | 脚本 |
| 5 | 讲解稿 | 按 §2.2 出旁白稿 + 板书关键词 + CTA 文案 | `clip_id.md` 讲解稿 | AI 起草 → Human 改 1 遍 |
| 6 | 成片 | 引用窗 + 讲解轨合成；统一封面/片尾 | mp4（运营本地/素材盘，**非 APK**） | Human（剪辑）或半自动 |
| 7 | 站外发布 | B 站主发；小红书 truncated/竖版辅发；统一标签与课名 | BV / 笔记链接 | Human |
| 8 | App 深链 / 对应课 | 剧场高光课可播；挂「随时问伴读」/ shadowing；简介贴深链或课名口令 | Drama hub 条目 + 简介文案 | Human + 已有 App 面 |

### 3.1 命令锚点（已有工具，勿另起炉灶）

```bash
# 登记网盘源（非整季镜像）
python3 tools/video/ingest_video.py add --source openlist ...

# Softsub → OSS
python3 tools/video/ingest_video.py attach-subs --id … --en en.srt --zh zh.srt --push-oss

# 缺 ZH 时 ECS 译制（密钥只在 ECS）
# backfill-subs / ecs_deepseek_translate_srt.py

# 高光窗
# 编辑 services/api/data/drama_highlights.json
python3 scripts/ingest_drama_highlight_clips.py --skip-existing   # 扩剧前先参数化 openlist-base

# 有 EN softsub 后技能/难度
python3 tools/video/ingest_video.py skill-analyze ...
```

### 3.2 App 落点（必有伴学）

- **剧场高光**：`DramaHubScreen` ← `/api/drama/highlights` ← `drama_highlights`  
- **跟读**：播放器 `StudyModeTab.shadowing`（依赖 EN softsub + 可选 ECS SOE）  
- **伴读侧路**：播放器 / reader「随时问伴读」；绘本式三拍可对齐 `GuidedLesson` 思路，视频陪看用「一句对白微课」  
- **深链习惯**：App 内 `/drama`、library `tab=drama`；站外简介写清「App → 剧场 → {剧名} → {窗标题}」

---

## 4. 复用现有能力（不要新造轮子）

| 能力 | 仓库落点 | 本 playbook 用法 |
|---|---|---|
| OpenList 流式播 | `services/api/.../openlist_client.py`；`GET /api/netdisk/play` | 整季原料只在网盘；App/剪辑侧按需取流，不灌 OSS 整季 |
| Softsub OSS | `softsub_resolver.dart`；`attach-subs` / `auto-pipeline` / `backfill-subs` | 学习与发布共用 EN+ZH；密钥 DeepSeek 仅 ECS |
| DeepSeek 译制 | ECS `DEEPSEEK_API_KEY`；译 SRT / 讲解稿草稿 | 字幕互译 + 旁白初稿；正式用户勿引导填密钥 |
| 高光切窗 | `scripts/ingest_drama_highlight_clips.py`；`drama_highlights.json`；`drama_highlights_provider` | **站内外共用同一窗 ID**；B 站引用 ⊆ 该窗 |
| 散片登记 | `tools/video/ingest_video.py` | 仅短窗/loose；`series_id` 整季 **不进**兴趣 film |
| 技能分析 | `skill-analyze` / `run_skill_ingest.py` | 有 EN 后打 `shadowing` / `oral_scene` 等标签 |
| 伴读 / 陪看 | reader「随时问伴读」、`GuidedLessonLayer`、`study_oral_coach_tab`、视频陪看锚点 | App 内播必挂伴学；站外 CTA 指向具体课，不是空壳下载页 |
| NeonClipping | `tools/video/out/neonclipping_meiju_plan.md` | **Defer**；可选日后只喂候选窗，须映射进 `drama_highlights` |

---

## 5. 30 天运营节奏（人 / AI）

假设：1 个内容负责人（Human）+ Agent/脚本（AI）。目标：**每周 3–5 条可发布短片**，先质量后数量。

| 周 | 主题 | Human | AI / 脚本 |
|---|---|---|---|
| W1 | Pilot 建链路 | 定 1 剧；锁 5 窗；改 5 份讲解稿；发 B 站 2 条试水 | 字幕补齐、highlight ingest、旁白草稿、封面文案 |
| W2 | 定模板 | 固定片头/片尾/字幕样式；建 B 站合集；小红书发 2 条竖版 | 批量候选窗；CTA/深链文案；CEFR/技能标签只读辅助 |
| W3 | 稳态产能 | 每周剪 3–5；每周五复盘完播与私信 | 周一出下周候选 10→人筛 5；自动检查 softsub 齐全 |
| W4 | 导流闭环 | 每条简介必含 App 路径；抽 5 人真机走「站外→剧场→跟读」 | 统计哪类语言点 CTR 高；淘汰低完成窗 |

**每日微节奏（稳态）**

1. **AI**：昨夜候选窗 / 草稿进队列  
2. **Human（30–45min）**：锁窗 + 改稿 + 成片验收  
3. **发布**：B 站当日；小红书可 T+1  
4. **App**：确认对应 hl 课可播且伴学入口可见（否则不下片）

---

## 6. Copyright & quality gates

### 6.1 版权门（任一不满足 → 不发）

- [ ] 引用时长短、教学转化明确（讲解 ≥ 引用体感；非纯搬运合集）  
- [ ] 站外简介标注「教学讲解 / 短引用」，不承诺「全集资源」  
- [ ] OSS **不**存整季成片；仅 softsub + 可选 hl 短窗（`course/{slug}/hl/`）  
- [ ] 网盘源默认私有导入；`published_netdisk_series` 全员可见须运营审批  
- [ ] 不把版权片原文/整集路径 commit 进 git  

### 6.2 质量门（任一不满足 → 不发）

- [ ] 对话完整（话轮闭合）；无从句中切开  
- [ ] EN softsub 可读；跟读句与口播目标句一致  
- [ ] 单集只 1 个语言点；有 1 个替换表达  
- [ ] App 内同窗可播 + **伴学可用**（shadowing 或「随时问伴读」至少其一）  
- [ ] 片尾 CTA 指向**具名课/窗**，不是泛下载  
- [ ] 音画同步；敏感/过度剧透已剪  

---

## 7. First pilot checklist（1 show × 5 clips）

**推荐 pilot**：优先扩现有 `desperate-housewives` 链路，或改 Friends 等已有三窗经验剧——路径与 ingest 已通者优先。

| # | 项 | 完成标准 |
|---|---|---|
| 1 | 选定 1 部剧 + OpenList 基路径 | 盘点表一行写清；Human 确认 |
| 2 | S01（或指定季）EN(+ZH) softsub | App / 本机可解析双语 |
| 3 | 人工锁 5 个对话窗 | 写入 `drama_highlights.json`；每窗 60–180s 原料，站外引用截 15–25s |
| 4 | 跑 highlight ingest | 5 条 hl 在 Drama hub 可见可播 |
| 5 | 5 份讲解稿（§2.2） | 人改过；语言点不重复 |
| 6 | 成片 5 条 | 过 §6 双门 |
| 7 | B 站发 ≥3（pilot 可先 3，补齐 5） | 合集名与剧名/课名一致 |
| 8 | 小红书 ≥1 条辅发 | 竖版 + 同 CTA |
| 9 | App 伴学冒烟 | 真机：剧场点进窗 → 跟读或问伴读成功 |
| 10 | 复盘半页 | 哪条完播最高；下周日更计划 |

**明确不做（本 pilot）**：NeonClipping 主剪、整季上 OSS、兴趣矩阵灌整季、单词闪卡流水线。

---

## 8. Explicit non-goals

| 非目标 | 原因 |
|---|---|
| **NeonClipping 作主剪辑** | 已 defer；主路径是人工锁窗 + `drama_highlights` |
| **整季成片上 OSS** | 原料留网盘 / OpenList；OSS 仅 softsub + 短 hl |
| **Flashcards / 词卡作本线主产物** | 本线是「讲解+短引用→跟读/伴读」；词卡属单词陪学另一面，不绑本节奏 |
| 站外发无伴学的空壳片 | 违反 north star「App 内播片必有伴学」 |
| 要求用户在设置里填 DeepSeek/腾讯密钥 | 密钥只在 ECS |
| 把 mp3/mp4 打进 APK | 媒体规范禁止 |
| 用兴趣 film 矩阵吞网盘整季 | PRD：`series_id` 系列不进兴趣 top-up |

---

## 9. 角色一览（速查）

| 角色 | 负责 |
|---|---|
| Human 主理 | 选剧、锁窗、改稿、成片验收、发布、真机冒烟 |
| AI / 脚本 | 字幕、译制、候选窗、旁白草稿、ingest、标签 |
| App / ECS（已有） | OpenList 播、softsub、highlights API、伴读/SOE 代理 |

---

## 10. 立刻可做的下一动作

见 §11 命令；先跑完 DH 两窗 ingest + Friends 切窗/ softsub，再谈自动化选窗与产能扩张。

---

## 11. Pilot: DH + Friends（2026-12-06）

**决策**：双剧并行试点（绝望主妇 + Friends），复用已有 OpenList → highlights → 剧场链路。

### 11.1 资产盘点

| 项 | 绝望主妇 (`desperate-housewives`) | Friends (`friends`) |
|---|---|---|
| `kDramaCatalog` 海报/别名 | ✅ | ✅ |
| OpenList 基路径 | `/ae-u44-baidu/历史电视剧/7.绝望的主妇1-8/…/S01` | `/ae-u44-baidu/历史电视剧/L-老友记/【中英字幕版】/SE01` |
| 侧车 EN/ZH softsub | ✅ `.eng.srt` + `.srt` | ❌ mkv 无 softsub 轨（硬字幕观感）；需 WhisperX→DeepSeek |
| `drama_highlights.json` | **5 窗**（全部 OSS ✅） | **5 窗**（video OSS ✅；softsub pending） |
| OSS hl 短片+双语 | **5/5** video+EN+ZH | **5/5** video；**0/5** softsub |
| ingest 脚本 | ✅ 默认 layout | ✅ `--series friends --allow-missing-subs` |
| 讲解稿 | `tools/video/out/pilot_teacher_scripts/dh_*.md` | `…/friends_*.md` |
| 公开发布剧 | `published_netdisk_series` 已有（user 44） | 未发全员；先靠 hl 短课 |
| 兴趣 film 引流 | — | B 站影子跟读等 loose 片已有（非整季） |

### 11.2 已锁学习窗

**DH（SRT 锁毫秒）** — ingest 完成 2026-12-06（ECS `ok:2 skip:3`）

| clip_id | 标题 | 窗 | 语言点 | softsub |
|---|---|---|---|---|
| `dh-s01e01-pilot-intro` | Mary Alice 开场旁白 | 16–136s | *quietly polishing the routine* | OSS ✅ |
| `dh-s01e01-funeral` | 邻里送别 | 165–315s | *Why not quit your job?* | OSS ✅ |
| `dh-s01e03-dinner-party` | Algebra 与晚宴 | 435–585s | *hang out with my best gal* | OSS ✅ |
| `dh-s01e02-invite-edie` | 邀 Edie 吃饭 | 21:30–23:30 | *The more the merrier* | OSS ✅ |
| `dh-s01e04-huber-pie` | Huber 送派 | 12:27–14:21 | *Do I need a motive…?* | OSS ✅ |

**Friends（ms provisional，WhisperX 后微调）** — video ingest 完成 2026-12-06（ECS `ok:5`）

| clip_id | 标题 | 约窗 | 语言点 | softsub |
|---|---|---|---|---|
| `friends-s01e01-central-perk` | Central Perk 开场 | 55–175s | *There's nothing to tell!* | video OSS ✅；softsub blocked |
| `friends-s01e01-rachel-arrives` | 婚纱闯店 | 200–320s | *Can I get a…?* | video OSS ✅；softsub blocked |
| `friends-s01e01-real-world` | real world | 340–460s | *Welcome to the real world…* | video OSS ✅；softsub blocked |
| `friends-s01e01-cut-for-me` | 合租提议 | 520–640s | *Why don't you stay…?* | video OSS ✅；softsub blocked |
| `friends-s01e01-be-married` | Ross 愿望 | 700–820s | *I just want to be married again* | video OSS ✅；softsub blocked |

### 11.3 Ingest 状态（2026-12-06）

**已完成**

```bash
# ECS：manifest+脚本本已同步（md5 一致）
cd /opt/acquireenglish/services/api
PYTHONPATH=. .venv/bin/python scripts/ingest_drama_highlight_clips.py \
  --series desperate-housewives --skip-existing
# → done {'ok': 2, 'skip': 3, 'fail': 0}  # invite-edie + huber-pie 新上

PYTHONPATH=. .venv/bin/python scripts/ingest_drama_highlight_clips.py \
  --series friends --skip-existing --allow-missing-subs
# → done {'ok': 5, 'skip': 0, 'fail': 0}  # 仅 video.mp4
```

**API 冒烟**：`GET /api/drama/highlights?series=` → DH=5 / Friends=5；`watch_url` 走 `/api/content/media/oss-redirect`（需允许 `course/*/hl/`）。DH 五窗 Range GET → 206 mp4 + EN/ZH SRT。Friends 视频可 302→OSS；`en.srt`/`zh.srt` 仍 404。

**Friends softsub blocker（精确）**

- Tailscale 节点 `5060ti` (`100.115.252.55`) **在线可 ping**。
- **SSH:22 / 2222 / RDP:3389 / WinRM:5985 全部 closed** → 本机无法远程起 WhisperX。
- 解法：在 5060 Ti 开 OpenSSH（或 `tailscale ssh`），再对本机拉下的 hl mp4 跑 WhisperX → ECS DeepSeek 译 ZH → `oss put` 到 `course/friends/hl/{clip_id}/en.srt|zh.srt`。

```bash
# 下一跳（GPU SSH 恢复后）
# 1) 本机 WhisperX → en.srt（5 条 hl mp4）
# 2) ECS DeepSeek 译 ZH（密钥仅 ECS）
# 3) put 到 course/friends/hl/{clip_id}/
# 勿把整季灌 OSS
```

### 11.4 App 深链 / 伴学冒烟

1. 打开 `/drama`（或 Library → `tab=drama`）  
2. 点海报「绝望主妇」或「老友记」→「播放精选片段」  
3. 进 hl 课 → 播放器 **跟读**（需 EN softsub；Friends 暂只能看片）或浮球 **随时问伴读**  
4. 站外简介写清：**App → 剧场 → {剧名} → {窗标题}**

### 11.5 B 站发片 blockers

| # | Blocker | 解法 |
|---|---|---|
| 1 | ~~DH / Friends 尚未 ingest~~ | ✅ 2026-12-06 已上 OSS（Friends 仅 video） |
| 2 | Friends 无 softsub → 跟读与口播对齐难 | 开 5060 Ti SSH → WhisperX→DeepSeek；再微调 ms |
| 3 | 讲解稿需 Human 改 1 遍 | `pilot_teacher_scripts/` |
| 4 | 成片（引用+讲解+片尾 CTA）未剪 | 本地剪辑盘，不进 APK |
| 5 | Friends 窗 ms 为 provisional | softsub 后目视锁话轮 |
| 6 | ~~oss-redirect 仅放行 DH hl~~ | ✅ 已改为允许 `course/{slug}/hl/` |
| 7 | 版权门：简介须标「教学讲解/短引用」，勿承诺全集 | §6.1 |

**明确不做**：NeonClipping 主剪、整季上 OSS/git/APK、flashcards 主线。

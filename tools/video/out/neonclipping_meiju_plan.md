# NeonClipping × 美剧学习（film）适配计划

> 日期：2026-12-06  
> 状态：**调研 + 方案**（未安装、未跑整季下载）  
> 约束：GPU 先本机 5060 Ti；密钥只在 ECS；OSS 只存 softsub（+封面），整片 mp4 不进 APK；不覆盖并行 CEFR audit

## 1. NeonClipping 是什么

| 项 | 事实 |
|---|---|
| 项目 | [iamajmeena/neonclipping](https://github.com/iamajmeena/neonclipping) · 站点 [iamajmeena.github.io/neonclipping](https://iamajmeena.github.io/neonclipping/) |
| 定位 | **本地**「长视频 → 竖屏 9:16 Shorts」自动剪辑；面向游戏 / 直播 / YouTube 高光，不是影院调色 |
| License | **AGPL-3.0**（2026-11-24 起）；更早 tag 仍 MIT。网络服务化改版需开源；商用闭源需联系作者商业许可 |
| 输入 | YouTube / Twitch / Kick URL，或本地 MP4；可选浏览器 cookies（YouTube bot check） |
| 输出 | 1080×1920（可选 4K）**烧录字幕** MP4 + title/hook；可导出 **SRT/WebVTT**；本地库在 `data/` |
| 运行面 | Python 3.10–3.13 + FFmpeg；`./run.sh` / `./run.ps1` → 本机 FastAPI **`127.0.0.1:8770`** |
| API / 自动化 | `POST /make`（例：`url,count,min_len,max_len,layout,mode`）+ poll `GET /make/`；另有 `neon_mcp.py`（create_clips / list_clips / export…）；**无**独立「学习向」CLI |
| GPU | 可选：NVENC 导出、NVDEC 解码、faster-whisper（无平台字幕时）；Ollama 本地 LLM 打分/标题；`NEONCLIPPING_CPU=1` 可强制 CPU |
| 字幕/对话 | YouTube 优先官方 word-timed captions；其它源 fallback **local Whisper**；可 import SRT；LLM **只看文本** |
| 场景检测 | Deep mode：OpenCV Farneback 光流 + cut density；Fast mode：**音频优先**（loudness jump / 2–4 kHz 喊叫）几乎不读整片画面 |
| 选片哲学 | 默认 = **highlight / 情绪能量**；`Moment mix: Dialogue` 才偏 story / humour / insights（仍非 CEFR / 可跟读） |

### Fast vs Deep（与学习剪辑的关系）

1. **Fast（>10 min 默认）**：只下音频 → 平台字幕或 Whisper → 音频能量打分 → Ollama 读字幕写 title/hook → **只下选中片段** → 竖屏烧字。  
2. **Deep**：整片下载 + 光流/切镜，候选更多；长片又慢又占盘。  
3. **Dialogue mix**：改 curation 规则与 prompt，偏好 Gemma 4 本地 judge；**不改变**「竖屏 Shorts + 病毒 hook」产品目标。

**诚实上限（上游 README）**：启发式找「吵、嗨、可引用」瞬间，不保证学习价值；LLM 看不见画面。

---

## 2. 仓库内已有相关链路（勿重复造轮）

| 路径 | 角色 |
|---|---|
| `docs/product/skill-driven-video-oss-ingest-prd.md` | 视频入库主 PRD：精选 → softsub → OSS 字幕 → 源站播；**禁止 VEA 美学选片** |
| `tools/video/README_INGEST.md` + `ingest_video.py` / `auto_pipeline.py` / `run_skill_ingest.py` | 兴趣散片入口；`skill-analyze` → 确认清单 → softsub / ECS DeepSeek 译制 → reanalyze |
| `docs/skills/WORD_CLIP_CURATION_PIPELINE.md` + `tools/word_clips/*` | Bob/Volka 等：grill/teach → curate → 字幕 → `book-to-skill --mode word_clips` / `srt_to_seeds` |
| `docs/WORD_CLIP_MEDIA.md` | WhisperX（5060 Ti）对齐、授权 `cleared`、公网 copyright gate |
| `docs/product/wordcard-film-clip-prd.md` | 词卡「影视语境」：字幕检索 5–10 s 窗，不存整片 |
| `services/api/data/drama_highlights.json` + `scripts/ingest_drama_highlight_clips.py` | **已授权 OpenList 剧集**（绝望主妇）人工高光窗 → 短 clip + EN/ZH softsub 上 OSS `course/…/hl/` |
| `apps/mobile/lib/features/drama/**` | 剧场 / highlights 播放壳 |
| `apps/mobile/lib/features/player/data/softsub_resolver.dart` | softsub 解析 |
| `tools/video/out/final_playable_list.md` | 现网可播兴趣片；`film` 含 Friends 学英语条目 |
| `tools/video/.work/ingest/ecs_audit_replace_cfg.json` | film 检索词已含「Friends英语听力 / 美剧英语跟读」 |

### 现成 Friends / film 试点候选（已在 catalog，**不要**再下整季）

| id / BVID | 备注 |
|---|---|
| `loose-bilibili-film-BV1f8411Z7TK` | 「Friends 老友记 学英语 073」· keep · EN+ZH softsub |
| `loose-bili-film-BV1phynYEEBx` | 「老友记影子跟读」合集向 · A1 · both softsub |
| `loose-bilibili-film-BV1Yx1rziEAn` | 「全10季236集…」**合辑/anthology** — 审计里属 franchise/超长风险，**不宜**作 NeonClipping 源 |
| `drama_highlights` · desperate-housewives | **已授权**短窗范例；美剧学习剪辑应优先对齐这条「manifest 窗 → OSS 短 clip + softsub」模式 |

并行中的 `tools/video/out/learning_value_cefr_audit.*`：**只读引用，本计划不改写。**

---

## 3. Fit 结论

###  verdict：**defer 作为主链路；optional 作「候选时间窗提议器」**

| 用法 | 建议 |
|---|---|
| 直接当「美剧自动剪辑 → 竖屏烧字 Shorts → 上架 App」 | **Defer / 不做** |
| 本机实验：Dialogue mix 对已授权/已 catalog 短源出 `start/end + SRT` | **可做小烟测** |
| 生产剪辑真相源 | 继续：`drama_highlights` 窗定义 / B 站已切学英语短片 / WhisperX + skill-classify + `ingest_video` |

### 为何不合主路径

1. **目标函数错位**：NeonClipping 优化「嗨点/可传播」；AcquireEnglish 要 shadowing / 对话完整 / CEFR / EN+ZH softsub。  
2. **形态错位**：默认 9:16 + **烧录字幕**；App 播放要横屏/源站播 + **外挂 softsub**（OSS），烧字反而伤跟读高亮。  
3. **版权**：Friends 等版权方内容不能「全自动下整季再切片上架」；现网合辑 BV 已标 franchise/anthology 风险。  
4. **AGPL**：若改造成 ECS 多用户剪辑服务或深度嵌进闭源产品，触发 AGPL 网络条款；旁路本机工具风险较低但仍需法务确认。  
5. **仓库已有更贴学习的切窗**：`ingest_drama_highlight_clips.py`（字幕 cue 对齐窗）+ skill ingest，比再引入一套 Shorts 引擎 ROI 更高。

### NeonClipping 相对现有栈的位置

```
长源（仅 cleared / 白名单短源）
        │
        ├─[可选] NeonClipping Dialogue  → 候选 (t0,t1) + 粗字幕
        │              ↓ 人工/规则过滤（可跟读、句完整、时长 30–90s）
        ├─ 本机 WhisperX（5060 Ti）→ 精 EN softsub
        ├─ ECS DeepSeek 译制 ZH（密钥不出 ECS）
        ├─ daily_video_ingest.classify / skill-analyze → CEFR + skill_tag=shadowing|oral_scene
        └─ ingest_video add / attach-subs --push-oss
           或 drama_highlights.json 窗 + ingest_drama_highlight_clips.py
```

**不做**：把 NeonClipping 的 Action/光流美学分接到选片主路径（与 skill-driven PRD「禁止 VEA 美学选片」同精神）。

---

## 4. 建议流水线（若试点）

### 阶段 0 — 安装与烟测（本机，无版权片）

1. 在 **5060 Ti 本机**（非 ECS）clone；`./run.sh` 或 Windows `./run.ps1`。  
2. 可选：`ollama pull llama3.2:3b`；CUDA 时装 `nvidia-cublas-cu12` + cudnn 加速 Whisper。  
3. 上游文档烟测 URL（短预告，非美剧整季）：  
   `POST http://127.0.0.1:8770/make`  
   `{"url":"https://www.youtube.com/watch?v=QdBZY2fkU-0","count":1,"min_len":12,"max_len":20,"layout":"blur","mode":"fast"}`  
4. 验收：job done；能从结果拿到 **时间窗 + SRT**（可接受竖屏 MP4 仅作人工预览，**不上 OSS 当播放主文件**）。  
5. 记录：Dialogue vs Action 对「对话完整度」差异（定性即可）。

### 阶段 1 — 学习向适配（仍本机）

| 项 | 做法 |
|---|---|
| Moment mix | **Dialogue**（禁用 Action 作默认） |
| 导出 | 优先 SRT + `(start,end)`；关闭烧字/竖屏作为交付物 |
| 片长 | 跟读向 20–60 s；词卡语境另走 5–10 s（wordcard-film-clip） |
| ASR | 缺字幕时用本机 WhisperX（与 `docs/WORD_CLIP_MEDIA.md` 对齐），勿把云厂商 key 写进 NeonClipping `data/llm.json` 当生产路径 |
| 分类 | 接现有 `skill-analyze` / CEFR；NeonClipping title/hook **不进**事实层难度字段 |

### 阶段 2 — 美剧试点源（禁止整季下载）

**优先顺序：**

1. **已授权**：`desperate-housewives` OpenList S01 已有 highlight 窗 — 用 NeonClipping 仅对比「它提议的窗」vs 现有 manifest 窗（同一本地/已缓存短段），不新下全季。  
2. **Catalog 短学英语片**：`BV1f8411Z7TK` — 已是跟读向短内容；可验证「再切是否过度切碎」；播放仍走 B 站 + OSS softsub。  
3. **明确跳过**：`BV1Yx1rziEAn` 类全季合辑、未授权 Friends 原盘整集。

### 阶段 3 — 入库（对齐现网）

```bash
# 仅在人工确认 keep 之后
python3 tools/video/ingest_video.py add \
  --source bilibili --id <BV> \
  --topic film --level <CEFR> \
  --title '…'

python3 tools/video/ingest_video.py attach-subs \
  --id loose-bilibili-film-<BV> \
  --en en.srt --zh zh.srt --push-oss

python3 tools/video/ingest_video.py sync-ecs
```

或扩展 `drama_highlights.json` 窗 → `ingest_drama_highlight_clips.py --skip-existing`（短 clip 可上 OSS `course/…/hl/`，**不是**整季）。

`unique_media`：同一 BV / `video_rel` 全清单只出现一次；系列占用媒体不进兴趣（见 `README_INGEST.md`）。Friends 多条跟读片要控 franchise surplus（审计已在打分）。

---

## 5. 风险清单

| 风险 | 影响 | 缓解 |
|---|---|---|
| 版权（Friends 等） | 法律/上架 | 只用 `cleared` / 书面授权；公网 word_clips 已有 `COPYRIGHT_BLOCKED`；不下载整季 |
| Anthology / 超长合辑 | 学习体验差、franchise_surplus | 审计门禁；片长上限；偏好单集短跟读 BV |
| `unique_media` 重复 | catalog 膨胀 | ingest 去重；同源只一条事实层 |
| AGPL | 产品分发 | 旁路工具、不嵌闭源服务；或商业许可；或只借鉴算法自研切窗 |
| 烧字竖屏进 OSS | 破坏 softsub/跟读 | 交付物限定 softsub + 源站/横屏短窗 |
| 云 LLM key 进 NeonClipping | 违背「密钥只在 ECS」 | 生产评分/译制走 ECS DeepSeek；本机只用 Ollama |
| 与 CEFR audit 并行冲突 | 清单被改乱 | 本计划只写 `out/neonclipping_meiju_plan.md`，不改 audit 产物 |

---

## 6. 决策与下一步（给产品）

1. **主路径继续**：B 站学英语短片 softsub 入库 + 授权剧 `drama_highlights` 人工/字幕窗。  
2. **NeonClipping**：本机可选 R&D；烟测用上游短预告 URL；**不**排期「全自动剪美剧上架」。  
3. 若 Dialogue 烟测证明「候选窗召回」明显高于纯音频能量，再开最小适配：`tools/video` 读 NeonClipping export → 映射为 highlight manifest，仍走现有 classify/OSS softsub。  
4. 未完成前：**零整季下载、零 APK 媒体、零把 vendor key 写进 NeonClipping。**

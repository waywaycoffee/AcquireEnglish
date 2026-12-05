# 影视语料：先精选，再上传

**硬顺序：定目标 → 选片 → 字幕/笔记 → seeds → 才允许下载/OSS。**  
禁止无白名单乱下全频道。

## 流水线（推荐栏 50 + 语料 100）

| 步 | Skill / 工具 | 产出 | 门禁 |
|---|---|---|---|
| **1. 定目标** | `/grill-me` + `/teach` | `tools/word_clips/tmp/curation_goals.json`（场景覆盖、难度、片长、reco50/corpus100） | 无 goals 不进入选片 |
| **2. 主选片** | `curate_bob_volka_sets.py`（实用打分：场景/Topic/可跟读/时长；**非** VEA 镜头美学分） | `yt_en_srt_whitelist_reco50.json`、`…_corpus100.json` | 无白名单不下载 |
| **3. 字幕/笔记** | `video-notes` / `video-transcribe` → `video_notes_transcript_to_seeds.py`；缺 EN 时 `extract_en_srt_smart.py`（平台 → 内嵌 → WhisperX；VEA **仅字幕**） | `.en.srt`、笔记、句级草稿 | 入选片才处理 |
| **4. 结构 → seeds** | `book-to-skill` `--mode word_clips` 或 `srt_to_seeds.py` / `index_oss_samples.py` | JSONL，`bob`/`volka` → `cleared` | 有 srt 才建库 |
| **5. 下载/上传** | `ingest_youtube_en_srt.py` + `upload_samples_oss.py` | 本地 cache + OSS `misc/word_clips/samples/{bob\|volka}/` | **必须** `--whitelist` 指向步骤 2 的 JSON；推荐栏 catalog 只用 reco50 |

### VEA 边界

| 用途 | 是否用 |
|---|---|
| 增强字幕（B站 API / 内嵌 / OCR / FunASR→英则改 WhisperX） | ✅ 可选，步骤 3 |
| 场景/趣味/可跟读 **选片** | ✅ 用本仓库 `curate_*.py` 启发式（对齐 grill/teach 目标）；**不用** VEA `scene_scores` |
| 镜头美感 / best_shots / Gemini 视觉打分 | ❌ 永不接入 |

## 入选标准（实用）

- 时长：Bob **5–25min**、Volka **8–35min**；排除 sleep / 4h+ 合集 / Shorts / members-only  
- 优先：Topic/Lesson、日常场景（taxes/grocery/travel…）、可跟读  
- 字幕：可靠 EN CC（缺则步骤 3 ASR 兜底，不阻塞选片名单）  
- 推荐栏先 **50**（场景覆盖）；语料 **100**（reco ⊆ corpus）；本机已有片优先进种子池  

## 一键门禁脚本

```bash
# 只跑 1–2（写 goals + 生成白名单，不下片）
python tools/word_clips/run_curation_pipeline.py --stages goals,curate

# 对已有本地 srt 的入选片跑 3–4（笔记/seeds），仍不上传
python tools/word_clips/run_curation_pipeline.py --stages notes,seeds

# 明确允许后才下载/上传（仅 whitelist）
python tools/word_clips/run_curation_pipeline.py --stages download --allow-download
python tools/word_clips/run_curation_pipeline.py --stages upload --allow-upload
```

## grill-me / teach 提示词（步骤 1）

在 `docs/skills/workshops/video-watch/` 下工作，然后：

```text
/grill-me
主题：Bob/Volka 视频推荐栏 + 影视例句语料
约束：先精选再上传；reco=50 corpus=100；片长 Bob 5–25 Volka 8–35；
要拍板：场景覆盖清单、难度档、跟读优先 vs 话题优先、是否允许 ASR 补字幕。
```

```text
/teach Bob Volka 精选入库课纲
把已拍板的场景清单收成可执行选片规则，供 curate_bob_volka_sets.py 对照。
```

定稿后把结论写入 `tools/word_clips/tmp/curation_goals.json`（可用脚本默认模板，再人工改）。

## 与 App / ECS

- 推荐栏：`services/api/data/authorized_channel_videos.json` ← **仅 reco50**  
- 语料：`media/word_clips/*_seeds.jsonl`，`license_status=cleared`（Bob/Volka 已书面授权）  
- 媒体：OSS only；密钥只在 ECS  

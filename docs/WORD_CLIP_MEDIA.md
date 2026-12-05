# 单词卡影视语境片段 · 媒体上传

App **禁止**把教学短片打进 APK。片段二进制只放 OSS / ECS `media_cache`，检索接口返回可播放 `video_url`。

## 对象键约定

| 用途 | 相对路径（相对 `media_cache_dir`） | OSS key（默认前缀 `media`） |
|---|---|---|
| 教学短片（当前线上） | `misc/word_clips/{video_id}.mp4` | `media/misc/word_clips/{video_id}.mp4` |
| 历史 MVP 占位（可删） | `misc/word_clips/mvp_sample.mp4` | `media/misc/word_clips/mvp_sample.mp4` |

命名空间走 `misc`（已在 `content_media.ALLOWED_NAMESPACES`）。SQLite 索引 `media/word_clips/index.sqlite3` 只留 ECS，不上 OSS。

种子 `video_url` 存**相对路径**（或空）；`search_clip` 运行时经 `content_media.public_url` / OSS 签名拼绝对 URL。

## 当前素材状态（Step 1）

- **线上可用**：自研 `teaching_clip` 短片（约 12s 教学卡：标题 + 目标句烧录 + 静音 AAC），按 `video_id` 上传，例如 `teach_apple_01.mp4`。
- **版权**：`license_status=cleared` 的均为自研教学片，**不是**第三方影视原片。
- **仍缺**：真正取得书面授权的影视 / 动画片段（PRD 中的 `licensed_clip`）。第三方影视仅可内测，不进公网种子。

生成脚本（本机，不进 APK）：`tmp/gen_word_teach_clips.py` → `tmp/word_clips_gen/*.mp4`。

## 上传正式短片并改种子

1. 准备 5–30s H.264/AAC `.mp4`（勿放进 `apps/mobile/assets`）。
2. 上传到 OSS（在 API 机，已配置 `OSS_*`）：

```bash
cd /opt/acquireenglish/services/api
.venv/bin/python - <<'PY'
from pathlib import Path
from app.services import oss_storage, content_media

rel = "misc/word_clips/teach_apple_01.mp4"
local = Path("/tmp/teach_apple_01.mp4")
# 可选：保留 ECS 缓存供 /media/ 回退
cache = content_media.media_cache_root() / rel
cache.parent.mkdir(parents=True, exist_ok=True)
cache.write_bytes(local.read_bytes())
key = oss_storage.put_file(rel, local, content_type="video/mp4")
print("oss_key", key)
print("url", oss_storage.public_url_for_relative(rel))
PY
```

或走已有上传 API（登录后）：

```bash
curl -X POST "$API/api/content/media/upload" \
  -H "Authorization: Bearer $TOKEN" \
  -F namespace=misc \
  -F book_id=word_clips \
  -F key=teach_apple_01 \
  -F "file=@/path/to/teach_apple_01.mp4;type=video/mp4"
```

3. 改 `services/api/app/services/word_clip_store.py` 里对应种子的 `video_url` 为相对路径，例如：

```python
"video_url": "misc/word_clips/teach_apple_01.mp4",
"start_ts": 5.0,
"end_ts": 11.0,
```

`_upsert_seeds` 会在下次检索时刷新索引行（无需删库）。

4. 重启 API 并抽查：

```bash
systemctl restart acquireenglish-api
curl -sS 'http://127.0.0.1:5200/api/words/clips/search?word=apple' | jq '.clip.video_url'
```

期望：`video_url` 含 `teach_apple_01`（或可 Range 的绝对 URL）；客户端空 URL 时走静态字幕降级（不转圈卡死、不计入 FSRS）。

## 空 URL 降级

种子或检索结果 `video_url` 为空时，Flutter 直接展示静态语境面板（`videocam_off` + 说明文案），不创建 `media_kit` 播放器、无悬空 spinner。

## 原因码 UX

| reason_code | 客户端文案要点 |
|---|---|
| `NO_MATCH` | 字幕库暂无该词 |
| `LEVEL_MISMATCH` | 有词但不匹配学段 |
| `COPYRIGHT_BLOCKED` | 唯一命中未过版权审查 |
| 连续两次未命中 | 隐藏「看影视例句」角标 |

## 观看回流

`POST /api/words/clips/view` 在首次 `is_first_fsrs` 时写入 `learn_events`（`event_type=video_context_study`，`module=words`），并返回 `learn_event`；FSRS 本体仍由客户端策略 A 写 word 卡。

## 扩建例句库（有声书对齐 + OSS 样片）

App **只**调 `GET /api/words/clips/search`。扩库 = 往 ECS 索引灌更多 `cleared` 行；二进制仍在 OSS，索引 JSONL / SQLite 留 ECS。

### A. 有声读物（文稿强制对齐 → SRT，不必逐条 ASR）

有「音频 + 对应文稿」时，用强制对齐生成 `.srt`，再转种子：

```bash
# 1) 本机 GPU（5060 Ti）对齐 → SRT（优先 WhisperX；也可用 --engine aeneas-cmd 打印 aeneas 命令）
python tools/word_clips/align_audiobook.py \
  --audio /path/book.mp3 \
  --text /path/book_sentences.txt \
  --out /path/book.srt

# 2) SRT → JSONL（上传 mp3/mp4 到 OSS 后填 video-url）
python tools/word_clips/srt_to_seeds.py \
  --srt /path/book.srt \
  --video-id audiobook_aesop_01 \
  --video-title "Aesop (PD)" \
  --video-url misc/word_clips/samples/aesop_01.mp4 \
  --source-type audiobook_clip \
  -o /opt/acquireenglish/services/api/media/word_clips/audiobook_seeds.jsonl
```

文稿切章 / 切句可参考开源 audiogrep 思路：`csplit` + [Pragmatic Segmenter](https://github.com/diasks2/pragmatic_segmenter) + [aeneas](https://github.com/readbeyond/aeneas)。本仓库默认对齐走 WhisperX（GPU），aeneas 作可选 CLI。

### B. OSS 已有样例影片（字幕侧车 → 索引）

把**已授权 / 公有领域 / 自研**样片与同名字幕放到本地镜像目录（或 ECS `media_cache`）：

```text
media/word_clips/samples/
  foo.mp4
  foo.srt
  bob/{youtubeId}.mp4
  bob/{youtubeId}.en.srt
  volka/{youtubeId}.mp4
  volka/{youtubeId}.en.srt
```

Bob / Volka：**先精选再上传**（`docs/skills/WORD_CLIP_CURATION_PIPELINE.md`）。顺序：`grill-me`/`teach` 定目标 → `curate_bob_volka_sets.py` 出 reco50/corpus100 → 字幕/笔记 → seeds → 才对白名单 `ingest_youtube_en_srt.py` + `upload_samples_oss.py`。门禁脚本：`run_curation_pipeline.py`（download/upload 需 `--allow-*`）。**已取得书面授权**的 Bob / Volka 语料标 `license_status=cleared`；其它未授权第三方样片仍标 `pending_rights`（或 `review`）。公网 `/api/words/clips/search` 只返回 `cleared`，未授权命中会走 `COPYRIGHT_BLOCKED`。

### B2. 覆盖率回退：没有英文字幕时用本机 GPU ASR

**问题**：不少片子（尤其 B 站）只有 `ai-zh` 或无外挂轨，以前卡在「必须有 EN `.srt`」门禁，整片进不了 `word_clip_store`。  
**做法**：音频本身是英语时，在 **本机 5060 Ti** 上跑 ASR 生成 `{id}.en.srt`，再走种子索引。这是离线扩覆盖，**不是** App 内实时字幕。

```text
┌─────────────┐   有 EN/en-US    ┌──────────────┐
│ yt-dlp 平台字幕 ├───────────────►│ {id}.en.srt  │
└──────┬──────┘                  └──────▲───────┘
       │ 无 EN                          │
       ▼                                │
┌─────────────┐   有内嵌 EN             │
│ ffmpeg 内嵌轨 ├───────────────────────┘
└──────┬──────┘
       │ 仍无
       ▼
┌─────────────────────────────────┐
│ ffmpeg 抽音频 → WhisperX /      │  ← 仅 GPU 开发机（5060 Ti）
│ faster-whisper（--asr-fallback）├──► {id}.en.srt
└─────────────────────────────────┘
       │
       ▼
  srt_to_seeds / index_oss_samples → word_clip_store（OSS 媒体 + ECS 索引）
```

```bash
# Mac（无 NVIDIA）：只验证分支逻辑
python tools/word_clips/extract_en_srt_smart.py \
  --input tools/word_clips/cache/samples/bob/E9BjdlSaU10.mp4 \
  --dry-run --engine auto --asr-fallback

# 平台字幕 only
python tools/word_clips/extract_en_srt_smart.py \
  --url 'https://www.youtube.com/watch?v=xxxx' \
  --workdir tools/word_clips/cache/samples/misc --engine ytdlp

# VEA 字幕路径 only（不做镜头评分；需可选 clone）
python tools/word_clips/extract_en_srt_smart.py \
  --input /path/to/clip.mp4 --engine vea --via-vea \
  --url 'https://www.bilibili.com/video/BVxxx'

# Windows/Linux + RTX 5060 Ti：增强英语字幕（WhisperX）
python tools/word_clips/extract_en_srt_smart.py \
  --input /path/to/clip.mp4 \
  --engine whisperx --asr-fallback --model small.en --device cuda

# 或 URL（先拉平台 EN；没有再下音频 ASR）
python tools/word_clips/extract_en_srt_smart.py \
  --url 'https://www.bilibili.com/video/BVxxx' \
  --workdir tools/word_clips/cache/samples/misc \
  --engine auto --asr-fallback --device cuda
```

约束：ASR **不在 ECS 上跑日常推理**（ECS 可编排，GPU 在开发机 / Tailscale）；App **不**打包 Whisper 大模型；密钥仍只放 ECS。**只用增强字幕提取，不做镜头评分**（不跑 VEA `pipeline_enhanced` / `ai_analyzer` / `scene_scores`）。VEA / FunASR 仅作可选中文轨字幕辅助；英语路径以 WhisperX / faster-whisper 为准。详见 `.agents/skills/video-expert-analyzer/ACQUIREENGLISH.md`。

```bash
# Mixed tree: bob/volka → cleared; everything else → pending_rights
python tools/word_clips/index_oss_samples.py \
  --dir media/word_clips/samples \
  --url-prefix misc/word_clips/samples \
  --source-type sample_film \
  --cleared-channels bob,volka \
  --license-status pending_rights \
  -o media/word_clips/oss_sample_seeds.jsonl

# Patch an existing JSONL after authorization (ECS or local cache):
python tools/word_clips/clear_authorized_channel_licenses.py \
  --input media/word_clips/oss_sample_seeds.jsonl \
  --channels bob,volka \
  --in-place
```

API 启动 / 检索时会自动 upsert：

- `{media_cache_dir}/word_clips/extra_seeds.jsonl`
- `{media_cache_dir}/word_clips/audiobook_seeds.jsonl`
- `{media_cache_dir}/word_clips/oss_sample_seeds.jsonl`
- 以及环境变量 `WORD_CLIP_EXTRA_SEEDS`（逗号分隔的额外 JSONL 路径）

ECS 上线授权语料（Bob/Volka 已书面授权）：把更新后的 `oss_sample_seeds.jsonl` 放到
`/opt/acquireenglish/services/api/media/word_clips/`（或在该目录对现有 JSONL 跑
`clear_authorized_channel_licenses.py --in-place`），然后重启 API 或打一次
`/api/words/clips/search` 触发 upsert。种子文件通常在 ECS 本地 media 目录，**不**靠 OSS
下发 JSONL。SSH 不通时不要声称已上传；本机 `tools/word_clips/cache/` 为 gitignored 工作副本。

### C. 可选：本机对接 [say-the-line](https://github.com/alex-colleran/say-the-line)

say-the-line 适合在**有片的机器**上浏览 / 精剪（常挂 Jellyfin）。推荐用法：

1. 把同一批 OSS 样片 + 字幕同步到本机目录（与 B 相同）。
2. 用 Jellyfin（或它支持的片库）扫该目录，跑 say-the-line 做探索与裁剪。
3. 裁好的短片上传回 OSS `misc/word_clips/`，再用 `srt_to_seeds.py` / `index_oss_samples.py` 写入 JSONL。

**不要**让手机 App 直连 say-the-line；线上检索契约仍是 `/api/words/clips/*`。未授权商业影视不得进公网 `cleared` 种子。

### D. 可选：video-notes / video-transcribe → 种子

项目技能 [Paldom/video-to-skill](https://github.com/Paldom/video-to-skill) 装在 `.agents/skills/video-notes`（编排）与 `.agents/skills/video-transcribe`（字幕阶梯）。适合**单条** YouTube / 本地片需要「平台字幕 → 原语种自动字幕 → 本机 ASR」质量门禁时；**不要**用它整频道拉片。Bob/Volka 有可下载 EN CC 时仍走 `ingest_youtube_en_srt.py`。

```bash
# Cursor: /video-transcribe <url>  → 得到 workdir/transcript.json
# 或 CLI：
python3 .agents/skills/video-transcribe/scripts/fetch_transcript.py \
  "https://www.youtube.com/watch?v=…" --out /tmp/ae-vt-demo --lang en --no-asr

python tools/word_clips/video_notes_transcript_to_seeds.py \
  --workdir /tmp/ae-vt-demo \
  --video-url misc/word_clips/samples/demo/<id>.mp4 \
  --srt-out tools/word_clips/cache/samples/demo/<id>.en.srt \
  -o tools/word_clips/cache/video_notes_seeds.jsonl
```

默认 `license_status=pending_rights`。媒体上传仍用 `upload_samples_oss.py`；JSONL 放到 ECS `media/word_clips/`。详见 `docs/skills/agent-skills-usage.md` 与各 skill 下 `ACQUIREENGLISH.md`。

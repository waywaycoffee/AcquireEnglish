# Word-clip corpus tools

Build searchable 影视例句 rows for `services/api` `word_clip_store` **without** shipping media in the APK.

## 先精选，再上传（硬顺序）

详见 [`docs/skills/WORD_CLIP_CURATION_PIPELINE.md`](../../docs/skills/WORD_CLIP_CURATION_PIPELINE.md)。

```text
1. grill-me / teach → curation_goals.json
2. curate_bob_volka_sets.py → reco50 + corpus100 白名单
3. video-notes / video-transcribe / extract_en_srt_smart → 字幕与笔记
4. book-to-skill --mode word_clips / srt_to_seeds → JSONL
5. 仅对白名单：ingest + upload_samples_oss
```

```bash
# 只定目标 + 选片（不下片、不上传）
python tools/word_clips/run_curation_pipeline.py --stages goals,curate

# 选片通过后才允许下载/上传
python tools/word_clips/run_curation_pipeline.py --stages download --allow-download \
  --proxy http://127.0.0.1:7890
python tools/word_clips/run_curation_pipeline.py --stages upload --allow-upload
```

| Script | Role |
|---|---|
| `run_curation_pipeline.py` | 门禁流水线：goals→curate→notes→seeds→(gated) download/upload |
| `curate_bob_volka_sets.py` | 实用选片打分 → reco50 / corpus100（写入 `whitelists/` + tmp） |
| `build_authorized_catalog.py` | `whitelists/reco50.json` → `authorized_channel_videos.json`（推荐栏只挂 50） |
| `upload_whitelist_oss.py` | 仅上传白名单内 mp4/srt 到 OSS |
| `align_audiobook.py` | Known text + audio → `.srt` (WhisperX on 5060 Ti; or print aeneas CLI) |
| `srt_to_seeds.py` | `.srt` → JSONL seed rows |
| `index_oss_samples.py` | Folder of OSS-mirrored `video+srt` → JSONL (`--cleared-channels bob,volka`) |
| `clear_authorized_channel_licenses.py` | Patch JSONL: Bob/Volka (authorized) → `license_status=cleared` |
| `ingest_youtube_en_srt.py` | Bob/Volka YouTube → local `cache/samples/{bob\|volka}/` (video + EN `.srt`; optional `--asr-fallback` on GPU PC) |
| `extract_en_srt_smart.py` | **Coverage / 增强字幕**：`--engine auto\|ytdlp\|vea\|whisperx\|faster-whisper`（平台 → 内嵌 → 可选 VEA 字幕 → GPU ASR）→ `{id}.en.srt`。**只用字幕提取，不做镜头评分** |
| `extract_subs_vea_adapter.py` | [Video Expert Analyzer](https://github.com/ALBEDO-TABAI/video-expert-analyzer) **字幕-only** 适配器：默认内嵌轨；`--via-vea` 可走 B站 API / OCR / FunASR。**永不**调用 `pipeline_enhanced` / `ai_analyzer` / scene_scores |
| `video_notes_transcript_to_seeds.py` | [video-notes / video-transcribe](https://github.com/Paldom/video-to-skill) `transcript.json` → `.srt` + seed JSONL（字幕优先；默认 `pending_rights`） |
| `../reading/book_to_skill_to_seeds.py` | [book-to-skill](../../.agents/skills/book-to-skill/) 抽取 / `.srt` → companion·reading·corpus 草稿，或 `--mode word_clips` 转调 `srt_to_seeds`（见 `docs/skills/BOOK_TO_SKILL_COMPANION.md`） |
| `upload_samples_oss.py` | Upload local samples tree via `services/api` `oss_storage` (run where `OSS_*` is set) |

### Coverage: enhanced subtitle extraction (no shot scoring)

Many Bilibili (and some YouTube) videos have **no downloadable English track** (`ai-zh` only / none) while the **audio is English**. Raise coverage offline.

**Scope LOCK:** 只用增强字幕提取；**不做**镜头评分 / `scene_scores` / best_shots / VEA 视觉打分。

```text
URL / local media
  → yt-dlp EN/en-US .srt              (--engine ytdlp / auto)
  → ffmpeg embedded EN stream         (muxed)
  → optional VEA subtitle scripts     (--engine vea / --via-vea; NO scoring)
  → WhisperX / faster-whisper @ 5060 Ti  (--engine whisperx; EN ASR)
  → srt_to_seeds / index_oss_samples → word_clip_store
```

Not instant App UX — batch/ops on the GPU workstation. Models never ship in the APK; vendor keys stay on ECS. VEA checkout optional (`tools/vendor/video-expert-analyzer`); without it, WhisperX remains the enhanced EN extractor.

```bash
# Dry-run branch logic (safe on Mac without NVIDIA)
python tools/word_clips/extract_en_srt_smart.py \
  --input tools/word_clips/cache/samples/bob/E9BjdlSaU10.mp4 \
  --out /tmp/E9BjdlSaU10.en.srt --dry-run --engine auto --asr-fallback

# Platform captions only
python tools/word_clips/extract_en_srt_smart.py \
  --url 'https://www.youtube.com/watch?v=xxxx' \
  --workdir /tmp/wc --engine ytdlp

# VEA subtitle-only (no scoring; Bilibili/OCR need local VEA clone)
python tools/word_clips/extract_en_srt_smart.py \
  --input /path/clip.mp4 --engine vea --via-vea \
  --url 'https://www.bilibili.com/video/BVxxx'

# Real ASR on the 5060 Ti box (CUDA) — primary EN enhanced path
python tools/word_clips/extract_en_srt_smart.py \
  --input /path/clip.mp4 --engine whisperx --asr-fallback \
  --model small.en --device cuda

# Ingest whitelist rows; fill missing EN via ASR (GPU PC only)
tools/word_clips/.venv/bin/python tools/word_clips/ingest_youtube_en_srt.py \
  --whitelist tools/word_clips/tmp/yt_en_srt_whitelist.json \
  --channels bob,volka --per-channel 2 --asr-fallback
```

See also `.agents/skills/video-expert-analyzer/ACQUIREENGLISH.md`.

YouTube first batch (Bob/Volka have written authorization → `cleared`; other sample folders stay `pending_rights`):

```bash
# Needs YouTube egress (often --proxy http://127.0.0.1:7890 on CN Macs)
tools/word_clips/.venv/bin/python tools/word_clips/ingest_youtube_en_srt.py \
  --whitelist tools/word_clips/tmp/yt_en_srt_whitelist.json \
  --channels bob,volka --per-channel 12 --proxy http://127.0.0.1:7890

tools/word_clips/.venv/bin/python tools/word_clips/index_oss_samples.py \
  --dir tools/word_clips/cache/samples \
  --url-prefix misc/word_clips/samples \
  --cleared-channels bob,volka \
  --license-status pending_rights \
  --source-type sample_film \
  -o tools/word_clips/cache/oss_sample_seeds.jsonl

# Or patch an already-built JSONL after authorization lands:
# python tools/word_clips/clear_authorized_channel_licenses.py \
#   --input tools/word_clips/cache/oss_sample_seeds.jsonl --channels bob,volka --in-place

# On ECS (OSS_* configured):
# scp -r tools/word_clips/cache/samples root@ECS:/tmp/word_clips_samples
# python tools/word_clips/upload_samples_oss.py --local /tmp/word_clips_samples
# cp oss_sample_seeds.jsonl → /opt/acquireenglish/services/api/media/word_clips/
# (API search upserts JSONL into SQLite; restart or hit /api/words/clips/search once)
```

See `docs/WORD_CLIP_MEDIA.md` (sections A–C) for OSS paths, say-the-line optional explorer, and API auto-load of `media/word_clips/*_seeds.jsonl`.

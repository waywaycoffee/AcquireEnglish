# Word-clip corpus tools

Build searchable 影视例句 rows for `services/api` `word_clip_store` **without** shipping media in the APK.

| Script | Role |
|---|---|
| `align_audiobook.py` | Known text + audio → `.srt` (WhisperX on 5060 Ti; or print aeneas CLI) |
| `srt_to_seeds.py` | `.srt` → JSONL seed rows |
| `index_oss_samples.py` | Folder of OSS-mirrored `video+srt` → JSONL (`--cleared-channels bob,volka`) |
| `clear_authorized_channel_licenses.py` | Patch JSONL: Bob/Volka (authorized) → `license_status=cleared` |
| `ingest_youtube_en_srt.py` | Bob/Volka YouTube → local `cache/samples/{bob\|volka}/` (video + EN `.srt`; optional `--asr-fallback` on GPU PC) |
| `extract_en_srt_smart.py` | **Coverage fallback**: platform EN → embedded → local GPU ASR (WhisperX / faster-whisper on 5060 Ti) → `{id}.en.srt` |
| `extract_subs_vea_adapter.py` | Optional adapter for [Video Expert Analyzer](https://github.com/ALBEDO-TABAI/video-expert-analyzer) 智能字幕：默认只抽内嵌轨；B站 API / OCR / FunASR 需 `--via-vea`（后两者再加 `--allow-*`）。英语音频 ASR 仍用 WhisperX，不默认跑 FunASR |
| `video_notes_transcript_to_seeds.py` | [video-notes / video-transcribe](https://github.com/Paldom/video-to-skill) `transcript.json` → `.srt` + seed JSONL（字幕优先；默认 `pending_rights`） |
| `../reading/book_to_skill_to_seeds.py` | [book-to-skill](../../.agents/skills/book-to-skill/) 抽取 / `.srt` → companion·reading·corpus 草稿，或 `--mode word_clips` 转调 `srt_to_seeds`（见 `docs/skills/BOOK_TO_SKILL_COMPANION.md`） |
| `upload_samples_oss.py` | Upload local samples tree via `services/api` `oss_storage` (run where `OSS_*` is set) |

### Coverage: no EN captions → ASR on GPU PC

Many Bilibili (and some YouTube) videos have **no downloadable English track** (`ai-zh` only / none) while the **audio is English**. Those used to fail the EN-srt gate. Raise coverage offline:

```text
URL / local media
  → yt-dlp EN/en-US .srt          (seconds, preferred)
  → ffmpeg embedded EN stream     (if muxed)
  → ffmpeg audio → WhisperX / faster-whisper on RTX 5060 Ti  → {id}.en.srt
  → srt_to_seeds / index_oss_samples → word_clip_store
```

Not instant App UX — batch/ops on the GPU workstation. Models never ship in the APK; vendor keys stay on ECS.

```bash
# Dry-run branch logic (safe on Mac without NVIDIA)
python tools/word_clips/extract_en_srt_smart.py \
  --input tools/word_clips/cache/samples/bob/E9BjdlSaU10.mp4 \
  --out /tmp/E9BjdlSaU10.en.srt --dry-run --asr-fallback

# Real ASR on the 5060 Ti box (CUDA)
python tools/word_clips/extract_en_srt_smart.py \
  --input /path/clip.mp4 --asr-fallback --model small.en --device cuda

# Ingest whitelist rows; fill missing EN via ASR (GPU PC only)
tools/word_clips/.venv/bin/python tools/word_clips/ingest_youtube_en_srt.py \
  --whitelist tools/word_clips/tmp/yt_en_srt_whitelist.json \
  --channels bob,volka --per-channel 2 --asr-fallback
```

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

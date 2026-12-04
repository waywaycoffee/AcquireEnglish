# Word-clip corpus tools

Build searchable 影视例句 rows for `services/api` `word_clip_store` **without** shipping media in the APK.

| Script | Role |
|---|---|
| `align_audiobook.py` | Known text + audio → `.srt` (WhisperX on 5060 Ti; or print aeneas CLI) |
| `srt_to_seeds.py` | `.srt` → JSONL seed rows |
| `index_oss_samples.py` | Folder of OSS-mirrored `video+srt` → JSONL (`--cleared-channels bob,volka`) |
| `clear_authorized_channel_licenses.py` | Patch JSONL: Bob/Volka (authorized) → `license_status=cleared` |
| `ingest_youtube_en_srt.py` | Bob/Volka YouTube → local `cache/samples/{bob\|volka}/` (video + EN `.srt`, no ASR) |
| `upload_samples_oss.py` | Upload local samples tree via `services/api` `oss_storage` (run where `OSS_*` is set) |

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

# Word-clip corpus tools

Build searchable 影视例句 rows for `services/api` `word_clip_store` **without** shipping media in the APK.

| Script | Role |
|---|---|
| `align_audiobook.py` | Known text + audio → `.srt` (WhisperX on 5060 Ti; or print aeneas CLI) |
| `srt_to_seeds.py` | `.srt` → JSONL seed rows |
| `index_oss_samples.py` | Folder of OSS-mirrored `video+srt` → JSONL |

See `docs/WORD_CLIP_MEDIA.md` (sections A–C) for OSS paths, say-the-line optional explorer, and API auto-load of `media/word_clips/*_seeds.jsonl`.

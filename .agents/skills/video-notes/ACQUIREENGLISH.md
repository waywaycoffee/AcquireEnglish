# AcquireEnglish hook notes

Upstream: [Paldom/video-to-skill](https://github.com/Paldom/video-to-skill)
(`video-notes` + sibling `video-transcribe` / `video-keyframes`).

## What we use

| Skill output | Use in AcquireEnglish? |
|---|---|
| `video-transcribe` → `transcript.json` | **Yes** — timed EN segments → word_clips seeds via adapter |
| `video-transcribe` caption ladder (manual → auto-orig → ASR) | Yes — matches「平台字幕优先、ASR 兜底」 |
| `video-notes` → `note.md` study notes | Optional curation / 选题笔记，**不是**种子源 |
| `video-keyframes` screenshots | Optional for curation; do **not** ship into APK |
| Bulk channel download / full ASR | No — Bob/Volka stay on `ingest_youtube_en_srt.py` |

## Preferred corpus path

1. **Authorized YouTube with EN CC** (Bob/Volka): `tools/word_clips/ingest_youtube_en_srt.py` → OSS → `index_oss_samples.py`.
2. **One-off URL / local file** needing transcript + quality gate: `/video-transcribe` (or `/video-notes` which calls it).
3. Map workdir → seeds:

```bash
python tools/word_clips/video_notes_transcript_to_seeds.py \
  --workdir /path/to/vt-workdir \
  --video-url misc/word_clips/samples/<channel>/<id>.mp4 \
  --srt-out tools/word_clips/cache/samples/<channel>/<id>.en.srt \
  -o tools/word_clips/cache/video_notes_seeds.jsonl
```

Default adapter `license_status=pending_rights`. Only use `cleared` for authorized / PD / in-house.

## Invoke in Cursor

```text
/video-transcribe https://www.youtube.com/watch?v=…
只要英文字幕/转写，输出到 /tmp/ae-vt-demo；不要整频道下载。

# 或需要带时间戳的学习笔记时：
/video-notes https://www.youtube.com/watch?v=…
口语语料选题笔记；转写优先平台 EN 字幕，ASR 仅兜底。
```

Then run the adapter above. Upload media with `upload_samples_oss.py` when ready.

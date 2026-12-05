# AcquireEnglish hook notes

Upstream skill: [ALBEDO-TABAI/video-expert-analyzer](https://github.com/ALBEDO-TABAI/video-expert-analyzer).

## What we use

| VEA tier | Use in AcquireEnglish? |
|---|---|
| Bilibili API `.srt` | Optional for B站 import / shared-subtitle gaps via `tools/word_clips/extract_subs_vea_adapter.py --via-vea` |
| Embedded FFmpeg stream | Yes — adapter default (no VEA deps) |
| RapidOCR burned-in | Opt-in only (`--allow-ocr`); coarse timing |
| FunASR (Paraformer-zh) | Opt-in only; **not** for English Bob/Volka — use WhisperX on 5060 Ti |
| Scene scoring / Gemini vision | Out of scope for word_clips; keep keys off device (ECS / local env only) |

## Commands

```bash
# Safe: embedded EN-ish stream → .srt
python tools/word_clips/extract_subs_vea_adapter.py \
  --video path/to.mp4 --out path/to.en.srt

# Optional full cascade (clone upstream first)
git clone --depth 1 https://github.com/ALBEDO-TABAI/video-expert-analyzer.git \
  tools/vendor/video-expert-analyzer
python tools/word_clips/extract_subs_vea_adapter.py \
  --video path/to.mp4 --out path/to.srt \
  --url 'https://www.bilibili.com/video/BVxxx' \
  --via-vea --allow-ocr --allow-funasr
```

Bob/Volka corpus stays on `ingest_youtube_en_srt.py` (downloadable EN CC first).
Missing EN → `tools/word_clips/extract_en_srt_smart.py --asr-fallback` on the 5060 Ti
(WhisperX / faster-whisper), not FunASR.

# AcquireEnglish hook notes

Upstream skill: [ALBEDO-TABAI/video-expert-analyzer](https://github.com/ALBEDO-TABAI/video-expert-analyzer).

## 范围锁定（Scope LOCK）

**只用增强字幕提取；不做镜头评分。**

| 能力 | AcquireEnglish 是否接入 |
|---|---|
| 智能字幕（B站 API → 内嵌 → RapidOCR → FunASR） | ✅ 可选，经 `extract_subs_vea_adapter.py` / `extract_en_srt_smart.py --engine vea` |
| 平台 EN CC（yt-dlp） | ✅ `extract_en_srt_smart.py --engine ytdlp` |
| WhisperX / faster-whisper（英语增强 ASR） | ✅ `extract_en_srt_smart.py --engine whisperx`（5060 Ti） |
| `pipeline_enhanced.py` 场景切分 | ❌ 不接入 |
| `ai_analyzer.py` / `scene_scores.json` | ❌ 不做镜头评分 |
| 美感 / 冲击力 / best_shots / Gemini 视觉打分 | ❌ 明确排除 |
| 推荐栏/语料 **选片**（场景·趣味·可跟读） | ✅ 用 `curate_bob_volka_sets.py` + grill/teach 目标；**不是** VEA 镜头分 |

本仓库 **从不** 调用 VEA 的评分脚本；适配器只允许：

- `scripts/fetch_bilibili_subtitle.py`
- `scripts/extract_subtitle_funasr.py`

## What we use (subtitle tiers)

| VEA / local tier | Use in AcquireEnglish? |
|---|---|
| Bilibili API `.srt` | Optional via `--engine vea` / `--via-vea` |
| Embedded FFmpeg stream | Yes — adapter default (no VEA deps) |
| RapidOCR burned-in | Opt-in only (`--allow-ocr`); coarse timing |
| FunASR (Paraformer-zh) | Opt-in only; **not** for English Bob/Volka — use WhisperX |
| Scene scoring / Gemini vision | **Out of scope** — never wired |

VEA 上游脚本未 vendor 进 git（torch/FunASR 过重）。未 clone 时：`--engine vea` 仍可做内嵌轨；B站/OCR/FunASR 不可用则回落 WhisperX（`--engine auto --asr-fallback`）。

## Commands（字幕提取 only）

```bash
# 统一入口：auto = 平台 → 内嵌 →（可选 VEA 字幕）→ WhisperX
python tools/word_clips/extract_en_srt_smart.py \
  --input path/to.mp4 --out path/to.en.srt \
  --engine auto --asr-fallback --device cuda

# 只要平台字幕
python tools/word_clips/extract_en_srt_smart.py \
  --url 'https://www.youtube.com/watch?v=xxxx' \
  --workdir tools/word_clips/cache/samples/misc --engine ytdlp

# 只要 VEA 字幕路径（无评分）
python tools/word_clips/extract_en_srt_smart.py \
  --input path/to.mp4 --out path/to.srt --engine vea \
  --url 'https://www.bilibili.com/video/BVxxx'

# 直接 WhisperX（增强英语字幕；VEA 不可用时的主路径）
python tools/word_clips/extract_en_srt_smart.py \
  --input path/to.mp4 --engine whisperx --asr-fallback --device cuda

# 薄适配器：内嵌轨（无需 clone）
python tools/word_clips/extract_subs_vea_adapter.py \
  --video path/to.mp4 --out path/to.en.srt

# 可选完整 VEA 字幕级联（仍不含评分；需先 clone）
git clone --depth 1 https://github.com/ALBEDO-TABAI/video-expert-analyzer.git \
  tools/vendor/video-expert-analyzer
python tools/word_clips/extract_subs_vea_adapter.py \
  --video path/to.mp4 --out path/to.srt \
  --url 'https://www.bilibili.com/video/BVxxx' \
  --via-vea --allow-ocr --allow-funasr
```

Bob/Volka corpus stays on `ingest_youtube_en_srt.py` (downloadable EN CC first).
Missing EN → `extract_en_srt_smart.py --engine auto --asr-fallback` on the 5060 Ti
(WhisperX / faster-whisper), not FunASR, and **never** VEA shot scoring.

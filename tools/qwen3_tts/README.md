# Qwen3-TTS (local GPU, 5060 Ti)

Alibaba open-source **Qwen3-TTS** ([QwenLM/Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS), Apache-2.0). This folder runs **CustomVoice 0.6B** on the Windows GPU box — not on ECS, not in the APK.

**本机字幕 + TTS 选型**：TTS 用本目录 0.6B；字幕 EN→ZH 用 `qwen2.5:3b`，不要用 27B 聊天模型扛翻译。见 [`docs/LOCAL_SUBTITLE_TTS_MODELS.md`](../../docs/LOCAL_SUBTITLE_TTS_MODELS.md)。同一张卡上勿与 Whisper / 大 LLM 满载并行。

## One-time setup

```powershell
cd D:\AcquireEnglish\tools\qwen3_tts
powershell -ExecutionPolicy Bypass -File .\bootstrap.ps1
```

If the **~2.8 GB** `cu128` torch wheel times out, rerun only PyTorch (uses pip cache after partial download):

```powershell
$env:PIP_DEFAULT_TIMEOUT = "1800"
.\.venv\Scripts\python.exe -m pip install --retries 20 --default-timeout 1800 `
  torch==2.9.1+cu128 torchaudio==2.9.1+cu128 torchvision==0.24.1+cu128 `
  --index-url https://download.pytorch.org/whl/cu128
.\.venv\Scripts\python.exe -c "import torch; print(torch.__version__, torch.cuda.is_available())"
```

Validated on this box: `torch 2.9.1+cu128`, **RTX 5060 Ti**, `torch.cuda.is_available() == True` (same stack as `D:\cosyvoice`).

Downloads:

- Isolated `.venv/` with CUDA PyTorch (`cu128` wheel on RTX 50-series) + `qwen-tts` PyPI package
- Weights → `models/Qwen3-TTS-12Hz-0.6B-CustomVoice/` (gitignored)

Disk: ~6–8 GB (torch cu128 wheel + 0.6B model). VRAM: **~8 GB** loaded for 0.6B bf16 on this box (smoke test reported **8066 / 16311 MiB** after first synthesis). `flash-attn` is optional on Windows; default `sdpa`.

SoX (`sox` on PATH) is optional — librosa may warn if missing; synthesis still works.

## Smoke test

```powershell
.\.venv\Scripts\python.exe smoke_test.py
```

Writes `samples/en_ryan.wav` and `samples/zh_serena.wav` (also gitignored).

## Env vars

| Variable | Default | Meaning |
|----------|---------|---------|
| `QWEN3_TTS_MODEL_DIR` | `models/Qwen3-TTS-12Hz-0.6B-CustomVoice` | Local HF snapshot |
| `QWEN3_TTS_DEVICE` | `cuda:0` | Torch device |
| `QWEN3_TTS_ATTN` | `sdpa` | Attention backend (`sdpa` on Windows; `flash_attention_2` if installed) |
| `FFMPEG` | `ffmpeg` | Used when exporting MP3 for reading worker |

## Reading worker integration (production default)

`install_tts_worker.ps1` / `start_tts_worker_once.ps1` set `READING_TTS_PROVIDER=qwen3_local`
and run the worker with this folder's `.venv` (CUDA + `qwen-tts`).

```powershell
powershell -ExecutionPolicy Bypass -File D:\AcquireEnglish\tools\reading\install_tts_worker.ps1
```

Maps App reading voice ids (unchanged in the App) to Qwen3 speakers:

| Reading voice | Qwen3 speaker |
|---------------|---------------|
| `longanfengyue` | Serena (warm female) |
| `longze_v3.1` | Ryan (English male) |

**DashScope fallback:** `READING_TTS_PROVIDER=dashscope` + `DASHSCOPE_API_KEY` (see `tools/reading/README.md`).

## Python API (scripts)

```python
from pathlib import Path
import sys
sys.path.insert(0, r"D:\AcquireEnglish\tools\qwen3_tts")
from synthesize import synthesize_wav, synthesize_to_mp3

synthesize_wav("Hello world.", Path("out.wav"), voice="longze_v3.1", language="en")
```

## Larger models (optional)

For 1.7B CustomVoice / VoiceDesign / Base clone, download from [Hugging Face Qwen3-TTS collection](https://huggingface.co/collections/Qwen/qwen3-tts) into `models/` and set `QWEN3_TTS_MODEL_DIR`. Expect **~12+ GB VRAM** for 1.7B bf16.

## Upstream docs

- Install: `pip install qwen-tts` ([PyPI](https://pypi.org/project/qwen-tts/))
- Models: `Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice`, `Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice`, etc.

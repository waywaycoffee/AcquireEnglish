# 本机字幕 + TTS：大模型怎么选

本机（RTX 5060 Ti CUDA）做字幕相关流水线时，按任务选型。**不要**用「写小说 / 满载大 GGUF」扛字幕翻译。

## 结论（按项目现成栈）

| 环节 | 推荐 | 原因 |
|------|------|------|
| **TTS（主力）** | **Qwen3-TTS 0.6B CustomVoice** | [`tools/qwen3_tts`](../tools/qwen3_tts/README.md)，专吃 NVIDIA CUDA；不是聊天大模型 |
| **字幕 EN→ZH 翻译** | **`qwen2.5:3b`（Ollama）** | [`tools/subtitle/GPU_WORKER.md`](../tools/subtitle/GPU_WORKER.md) 默认 `SUBTITLE_LLM_MODEL=qwen2.5:3b`；轻、稳、够用 |
| **写讲解稿 / 长文案再送 TTS** | **`qwen3.5:27b-q4_K_M` 或已有的 Qwen3.6-27B（温和 offload）** | 要文笔时用 27B；**不要**为字幕翻译上 27B |
| **视频听写 ASR** | **faster-whisper `small.en`** | 同 GPU worker；不是 LLM |

```mermaid
flowchart LR
  audio[音视频] --> asr[faster-whisper]
  asr --> en[英文轨]
  en --> llm[qwen2.5:3b 翻译]
  llm --> srt[中英 SRT]
  text[文稿] --> tts[Qwen3-TTS 0.6B]
  tts --> wav[音频]
  wav --> align[对齐生成字幕]
```

## 为什么不要用「写小说那套」扛字幕

- 字幕翻译是短句、高吞吐；**3B 足够**，27B 浪费显存还和 TTS/Whisper 抢卡。
- 本机若仍走 **大 GGUF 满载 / 过高 `-ngl`**：容易 PHANTOM；字幕场景更应 **小模型 / 或 5060 Ti CUDA**。
- TTS 本身是 **Qwen3-TTS**，不要和聊天 LLM 混为一谈。

## 落地怎么跑

1. **视频公共字幕**：`tools/subtitle/.venv` + [`gpu_worker.py`](../tools/subtitle/gpu_worker.py)；翻译模型保持 `qwen2.5:3b`（见 [`GPU_WORKER.md`](../tools/subtitle/GPU_WORKER.md)）。
2. **阅读 TTS**：[`tools/qwen3_tts`](../tools/qwen3_tts/README.md) + `READING_TTS_PROVIDER=qwen3_local`；字幕若要从音频对齐，再用 WhisperX/aeneas（见 [`WORD_CLIP_MEDIA.md`](WORD_CLIP_MEDIA.md)），一般不需要大 LLM。
3. **显存共存**：同一张卡上同时跑 Whisper + TTS + 27B 容易炸；实务上 **TTS 或 Whisper 独占 GPU，翻译用小 Ollama 模型**。

## 环境变量（与代码默认一致）

| 变量 | 默认 | 用途 |
|------|------|------|
| `SUBTITLE_LLM_MODEL` | `qwen2.5:3b` | GPU 字幕 worker EN→ZH |
| `SUBTITLE_LLM_BASE` | `http://127.0.0.1:11434/v1` | 本机 Ollama / shim |
| `READING_TTS_PROVIDER` | `qwen3_local`（本机 worker 安装脚本） | 阅读 TTS |
| `QWEN3_TTS_MODEL_DIR` | `models/Qwen3-TTS-12Hz-0.6B-CustomVoice` | TTS 权重 |
| ASR CLI / worker `--model` | `small.en` | faster-whisper |

## 默认选型（未指定细分支时）

**TTS = Qwen3-TTS 0.6B；若还要 LLM 只做断句/润色/译中，用 `qwen2.5:3b`；只有写长讲解稿才动 27B。**

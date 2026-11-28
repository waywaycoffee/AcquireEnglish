"""Smoke test: English + Chinese samples + VRAM snapshot."""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from synthesize import synthesize_wav  # noqa: E402


def vram_mib() -> str:
    try:
        out = subprocess.check_output(
            [
                "nvidia-smi",
                "--query-gpu=memory.used,memory.total",
                "--format=csv,noheader,nounits",
            ],
            text=True,
            timeout=30,
        ).strip()
        used, total = [x.strip() for x in out.split(",")]
        return f"{used} / {total} MiB"
    except Exception as exc:  # noqa: BLE001
        return f"n/a ({exc})"


def main() -> None:
    samples = ROOT / "samples"
    samples.mkdir(parents=True, exist_ok=True)

    print("VRAM before:", vram_mib(), flush=True)

    synthesize_wav(
        "Hello from AcquireEnglish. This is a local Qwen3-TTS smoke test.",
        samples / "en_ryan.wav",
        voice="longze_v3.1",
        language="en",
    )
    print("wrote", samples / "en_ryan.wav", flush=True)

    synthesize_wav(
        "你好，这是阿里通义千问三代语音合成的本机测试。",
        samples / "zh_serena.wav",
        voice="longanfengyue",
        language="zh",
    )
    print("wrote", samples / "zh_serena.wav", flush=True)

    print("VRAM after:", vram_mib(), flush=True)
    print("smoke OK", flush=True)


if __name__ == "__main__":
    main()
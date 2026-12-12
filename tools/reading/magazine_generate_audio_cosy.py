#!/usr/bin/env python3
"""DISABLED: DashScope CosyVoice magazine audio is banned.

Use:
  - Edge TTS: tools/tapbook/scripts/generate_audio.py
  - RTX 5060 Ti Qwen3-TTS: tools/reading/tts_worker.py

See .cursor/rules/gpu-split-no-cosyvoice.mdc.
"""

from __future__ import annotations

import sys


def main() -> int:
    print(
        "cosyvoice_forbidden: magazine CosyVoice is disabled. "
        "Use Edge TTS (generate_audio.py) or 5060 Ti Qwen3-TTS.",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    raise SystemExit(main())

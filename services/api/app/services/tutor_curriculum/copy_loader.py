"""文案包加载：按 key 取前端文案，并支持 {var} 占位填充。"""

from __future__ import annotations

import json
import re
from pathlib import Path

_PLACEHOLDER = re.compile(r"\{(\w+)\}")
_PACKAGE_COPY = Path(__file__).resolve().parent / "copy.json"


class CopyPack:
    def __init__(self, path: str | Path | None = None):
        resolved = Path(path) if path else _PACKAGE_COPY
        with open(resolved, "r", encoding="utf-8") as f:
            self.data = json.load(f)

    def get(self, key: str, default: str = "", **kwargs) -> str:
        node = self.data
        for part in key.split("."):
            if not isinstance(node, dict) or part not in node:
                return default
            node = node[part]
        if not isinstance(node, str):
            return default
        return _PLACEHOLDER.sub(
            lambda m: str(kwargs.get(m.group(1), m.group(0))), node
        )

    def state_title(self, state: str) -> str:
        block = self.state_block(state)
        for key in ("ui_title", "ios_title", "header"):
            val = block.get(key)
            if isinstance(val, str) and val.strip():
                return val.strip()
        mapping = (self.data.get("ui_mapping") or {}).get(state) or {}
        header = mapping.get("header")
        if isinstance(header, str) and header.strip():
            return header.strip()
        return state

    def state_block(self, state: str) -> dict:
        block = self.data.get("states", {}).get(state, {})
        return block if isinstance(block, dict) else {}


copy = CopyPack()

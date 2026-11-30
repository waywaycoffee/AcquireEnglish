"""文案包加载：按 key 取前端文案，并支持 {var} 占位填充。"""
import json
import re

from config import COPY_PATH

_PLACEHOLDER = re.compile(r"\{(\w+)\}")


class CopyPack:
    def __init__(self, path: str = COPY_PATH):
        with open(path, "r", encoding="utf-8") as f:
            self.data = json.load(f)

    def get(self, key: str, default: str = "", **kwargs) -> str:
        """支持点号路径：copy.get('states.reading.enter', n=3)。"""
        node = self.data
        for part in key.split("."):
            if not isinstance(node, dict) or part not in node:
                return default
            node = node[part]
        if not isinstance(node, str):
            return default
        return _PLACEHOLDER.sub(lambda m: str(kwargs.get(m.group(1), m.group(0))), node)

    def state_block(self, state: str) -> dict:
        return self.data.get("states", {}).get(state, {})


copy = CopyPack()

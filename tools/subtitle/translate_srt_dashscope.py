"""Translate an existing media/*.en.srt into *.zh.srt via DashScope (qwen-plus).

Runs on ECS only (keeps the vendor key server-side, per project rules).

  python translate_srt_dashscope.py course/desperate-housewives/hl/dh-s01e01-funeral/video.mp4
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

MEDIA = Path("/opt/acquireenglish/services/api/media")
sys.path.insert(0, "/opt/acquireenglish/services/api")

from app.services import oss_storage  # noqa: E402

HAN = re.compile(r"[\u4e00-\u9fff]")
STAMP = re.compile(r"(\d{2}:\d{2}:\d{2},\d{3})\s*-->\s*(\d{2}:\d{2}:\d{2},\d{3})")

PROMPT = (
    "你是字幕翻译。把下面每条英文字幕翻译成简体中文，只做翻译，禁止创作、禁止描写画面、"
    "禁止加粗或加任何标记。输出条数与顺序必须与输入一致，每行格式为“序号. 译文”：\n"
)


def cues_from_srt(text: str) -> list[dict]:
    out = []
    for block in re.split(r"\n\s*\n", text.strip()):
        lines = [l for l in block.strip().splitlines() if l.strip()]
        if len(lines) < 3:
            continue
        m = STAMP.search(lines[1])
        if not m:
            continue
        out.append({"start": m.group(1), "end": m.group(2), "text": " ".join(lines[2:]).strip()})
    return out


def collapse_repeats(text: str, limit: int = 4) -> str:
    """Whisper loops on sung audio; cut runs of one token repeated >limit times."""
    tokens = text.split()
    out, run = [], 1
    for i, tok in enumerate(tokens):
        key = tok.strip(",.!?").lower()
        if out and key and key == out[-1][1]:
            run += 1
        else:
            run = 1
        if run <= limit or not key:
            out.append((tok, key))
        elif run == limit + 1:
            out.append(("…", ""))
    return " ".join(t for t, _ in out)


def ask(key: str, model: str, prompt: str) -> str:
    import urllib.request

    base = os.environ.get("DASHSCOPE_BASE") or "https://dashscope.aliyuncs.com/compatible-mode/v1"
    body = json.dumps(
        {"model": model, "messages": [{"role": "user", "content": prompt}], "temperature": 0}
    ).encode()
    req = urllib.request.Request(
        base.rstrip("/") + "/chat/completions",
        data=body,
        headers={"Content-Type": "application/json", "Authorization": "Bearer " + key},
    )
    with urllib.request.urlopen(req, timeout=180) as resp:
        data = json.loads(resp.read())
    return (data["choices"][0]["message"]["content"] or "").strip()


def translate(cues: list[dict], key: str, model: str, batch: int = 25) -> list[dict]:
    out = []
    for start in range(0, len(cues), batch):
        chunk = cues[start:start + batch]
        numbered = "\n".join(f"{i + 1}. {c['text']}" for i, c in enumerate(chunk))
        raw = ask(key, model, PROMPT + numbered)
        mapping = {}
        for line in raw.splitlines():
            m = re.match(r"^\s*(\d+)[.、)]\s*(.+)$", line.strip())
            if m:
                mapping[int(m.group(1))] = m.group(2).strip()
        for i, c in enumerate(chunk, 1):
            zh = mapping.get(i) or ""
            src = max(len(c["text"]), 1)
            if not zh or not HAN.search(zh) or "**" in zh or len(zh) > max(40, src * 4):
                zh = c["text"]
            out.append({"start": c["start"], "end": c["end"], "text": zh})
    return out


def write_srt(cues: list[dict]) -> str:
    return "\n\n".join(
        f"{i}\n{c['start']} --> {c['end']}\n{c['text']}" for i, c in enumerate(cues, 1)
    ) + "\n"


def main() -> int:
    rel = sys.argv[1]
    model = sys.argv[2] if len(sys.argv) > 2 else "qwen-plus"
    stem = rel[:-4] if rel.endswith(".mp4") else rel
    en_local = MEDIA / (stem + ".en.srt")
    zh_local = MEDIA / (stem + ".zh.srt")

    if not en_local.exists():
        print(f"缺少英文源字幕：{en_local}")
        return 1
    cues = cues_from_srt(en_local.read_text(encoding="utf-8", errors="replace"))
    if not cues:
        print("英文源字幕解析为空")
        return 1
    cleaned = sum(1 for c in cues if collapse_repeats(c["text"]) != c["text"])
    if cleaned:
        for c in cues:
            c["text"] = collapse_repeats(c["text"])
        en_local.write_text("\n\n".join(
            f"{i}\n{c['start']} --> {c['end']}\n{c['text']}" for i, c in enumerate(cues, 1)
        ) + "\n", encoding="utf-8")
        oss_storage.put_file(stem.replace(str(MEDIA) + "/", "") + ".en.srt", en_local)
        print(f"清理 {cleaned} 条循环重复的英文行并回写 OSS")
    zh = translate(cues, os.environ["DASHSCOPE_API_KEY"], model)
    zh_local.write_text(write_srt(zh), encoding="utf-8")
    fallback = sum(1 for c in zh if not HAN.search(c["text"]))
    rel_zh = stem.replace(str(MEDIA) + "/", "") + ".zh.srt"
    oss_storage.put_file(rel_zh, zh_local)
    print(
        f"{rel_zh}: {len(zh)} 条，未译 {fallback} 条，OSS size="
        f"{oss_storage.object_content_length(rel_zh)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

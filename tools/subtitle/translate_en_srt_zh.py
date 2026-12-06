#!/usr/bin/env python3
"""Translate existing *.en.srt under cache/missing_subs into *.zh.srt.

Default LLM: Tailscale GPU-box Ollama (qwen2.5:3b). Fallback: ECS DeepSeek
via ssh (keys stay on the API host).

  tools/subtitle/.venv312/bin/python tools/subtitle/translate_en_srt_zh.py \
    --glob 'oss-reading-see_talk-*-video.en.srt'
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

REPO = Path(__file__).resolve().parents[2]
CACHE = REPO / "tools" / "subtitle" / "cache" / "missing_subs"
_HAN = re.compile(r"[\u4e00-\u9fff]")


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def parse_srt(path: Path) -> list[dict]:
    text = path.read_text(encoding="utf-8")
    blocks = re.split(r"\n\s*\n", text.strip())
    cues: list[dict] = []
    for block in blocks:
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if len(lines) < 2:
            continue
        if "-->" not in lines[0] and len(lines) >= 3:
            lines = lines[1:]
        if "-->" not in lines[0]:
            continue
        left, right = [p.strip() for p in lines[0].split("-->")]
        body = " ".join(lines[1:]).strip()
        if body:
            cues.append({"start": left, "end": right, "text": body})
    return cues


def write_srt(path: Path, cues: list[dict]) -> None:
    lines: list[str] = []
    for idx, cue in enumerate(cues, 1):
        lines.append(str(idx))
        lines.append(f"{cue['start']} --> {cue['end']}")
        lines.append(cue["text"])
        lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8")


def translate_ollama(texts: list[str], *, base: str, model: str) -> list[str]:
    numbered = "\n".join(f"{i + 1}. {t}" for i, t in enumerate(texts))
    prompt = (
        "把下面的英文字幕逐条翻译成简体中文，保持条数和顺序，每行以“序号. ”开头，"
        "不要合并、不要解释、不要添加说明：\n" + numbered
    )
    payload = json.dumps(
        {
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "temperature": 0.2,
        },
        ensure_ascii=False,
    ).encode("utf-8")
    req = urllib.request.Request(
        base.rstrip("/") + "/chat/completions",
        data=payload,
        headers={
            "Content-Type": "application/json",
            "Authorization": "Bearer local",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        body = json.loads(resp.read().decode("utf-8"))
    raw = (
        ((body.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
    ).strip()
    mapping: dict[int, str] = {}
    for line in raw.splitlines():
        m = re.match(r"^\s*(\d+)[.、)]\s*(.+)$", line.strip())
        if m:
            mapping[int(m.group(1))] = m.group(2).strip()
    out = []
    for i, src in enumerate(texts, 1):
        zh = mapping.get(i) or ""
        out.append(zh if zh and _HAN.search(zh) else src)
    return out


def translate_ecs(texts: list[str], *, ssh_host: str, model: str) -> list[str]:
    """Run DeepSeek on ECS; API key never leaves the host."""
    payload_path = Path("/tmp/ae_tr_payload.json")
    payload_path.write_text(
        json.dumps({"model": model, "texts": texts}, ensure_ascii=False),
        encoding="utf-8",
    )
    scp = subprocess.run(
        [
            "scp",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=20",
            str(payload_path),
            f"{ssh_host}:/tmp/ae_tr_payload.json",
        ],
        capture_output=True,
        text=True,
        timeout=60,
    )
    if scp.returncode != 0:
        raise RuntimeError(scp.stderr.strip()[:300] or "scp payload failed")
    result = subprocess.run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=20",
            ssh_host,
            "python3 /tmp/ae_translate_batch.py /tmp/ae_tr_payload.json",
        ],
        capture_output=True,
        text=True,
        timeout=180,
    )
    if result.returncode != 0:
        raise RuntimeError((result.stderr or result.stdout or "ecs translate failed")[:400])
    content = json.loads(result.stdout.strip().splitlines()[-1])["content"]
    mapping: dict[int, str] = {}
    for line in content.splitlines():
        m = re.match(r"^\s*(\d+)[.、)]\s*(.+)$", line.strip())
        if m:
            mapping[int(m.group(1))] = m.group(2).strip()
    out = []
    for i, src in enumerate(texts, 1):
        zh = mapping.get(i) or ""
        out.append(zh if zh and _HAN.search(zh) else src)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", type=Path, default=CACHE)
    ap.add_argument("--glob", default="*.en.srt")
    ap.add_argument("--batch", type=int, default=8)
    ap.add_argument("--backend", choices=["ollama", "ecs"], default="ecs")
    ap.add_argument("--llm-base", default="http://100.115.252.55:11434/v1")
    ap.add_argument("--llm-model", default="qwen2.5:3b")
    ap.add_argument("--ecs-model", default="deepseek-chat")
    ap.add_argument("--ssh-host", default="acquireenglish")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument(
        "--push-oss",
        dest="push_oss",
        action="store_true",
        default=True,
        help="译完后经 ECS 自动上传 OSS（默认开启）",
    )
    ap.add_argument(
        "--no-push-oss",
        dest="push_oss",
        action="store_false",
        help="只写本地 zh.srt，不上传 OSS",
    )
    ap.add_argument(
        "--catalog",
        type=Path,
        default=REPO / "services" / "api" / "data" / "video_classified_catalog.json",
        help="用于把本地 id 映射成 video_rel / zh_rel",
    )
    args = ap.parse_args()

    files = sorted(args.cache.glob(args.glob))
    if args.limit:
        files = files[: args.limit]
    id_to_rel: dict[str, str] = {}
    if args.catalog.is_file():
        cat = json.loads(args.catalog.read_text(encoding="utf-8"))
        for row in cat.get("items") or []:
            if isinstance(row, dict) and row.get("id") and row.get("video_rel"):
                id_to_rel[str(row["id"])] = str(row["video_rel"])
    log(f"待译 {len(files)} 个 EN（backend={args.backend}）")
    done = failed = 0
    for path in files:
        # path is foo.en.srt → foo.zh.srt
        zh = Path(str(path)[: -len(".en.srt")] + ".zh.srt")
        if zh.exists() and zh.stat().st_size > 0 and not args.force:
            done += 1
            continue
        cues = parse_srt(path)
        if not cues:
            log(f"空字幕 {path.name}")
            failed += 1
            continue
        try:
            out_cues = []
            for i in range(0, len(cues), args.batch):
                chunk = cues[i : i + args.batch]
                texts = [c["text"] for c in chunk]
                if args.backend == "ollama":
                    zh_texts = translate_ollama(
                        texts, base=args.llm_base, model=args.llm_model
                    )
                else:
                    zh_texts = translate_ecs(
                        texts, ssh_host=args.ssh_host, model=args.ecs_model
                    )
                for cue, zh_text in zip(chunk, zh_texts):
                    out_cues.append(
                        {"start": cue["start"], "end": cue["end"], "text": zh_text}
                    )
            write_srt(zh, out_cues)
            if args.push_oss:
                item_id = path.name[: -len(".en.srt")]
                video_rel = id_to_rel.get(item_id) or ""
                if not video_rel.endswith(".mp4"):
                    raise RuntimeError(f"catalog 缺 video_rel：{item_id}")
                zh_rel = video_rel[: -len(".mp4")] + ".zh.srt"
                from oss_auto_upload import upload_srt_pairs  # noqa: WPS433

                ok_n, fail_n, errs = upload_srt_pairs(
                    [(zh, zh_rel)], ssh_host=args.ssh_host
                )
                if fail_n:
                    raise RuntimeError(
                        f"OSS 上传失败：{(errs or [''])[0][:200]}"
                    )
                log(f"OK {path.name} → {zh.name} ({len(out_cues)} cues) · OSS×{ok_n}")
            else:
                log(f"OK {path.name} → {zh.name} ({len(out_cues)} cues)")
            done += 1
        except Exception as exc:
            failed += 1
            log(f"FAIL {path.name}: {exc}")
    log(f"完成 {done}，失败 {failed}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())

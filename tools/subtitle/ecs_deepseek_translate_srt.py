#!/usr/bin/env python3
"""Run on ECS: translate SRT files with DeepSeek (key from services/api/.env).

Supports both directions:
  zh2en — Chinese softsub → English track
  en2zh — English softsub → Chinese track

Usage (on ECS):
  python3 ecs_deepseek_translate_srt.py --jobs /tmp/ae_ds_jobs.json
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

_HAN = re.compile(r"[\u4e00-\u9fff]")
_LATIN = re.compile(r"[A-Za-z]")


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def load_env(env_path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not env_path.is_file():
        return out
    for line in env_path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def parse_srt(text: str) -> list[dict]:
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
        left, right = [p.strip() for p in lines[0].split("-->", 1)]
        body = " ".join(lines[1:]).strip()
        if body:
            cues.append({"start": left, "end": right, "text": body})
    return cues


def write_srt(path: Path, cues: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    lines: list[str] = []
    for idx, cue in enumerate(cues, 1):
        lines.append(str(idx))
        lines.append(f"{cue['start']} --> {cue['end']}")
        lines.append(cue["text"])
        lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8")


def parse_numbered(raw: str) -> dict[int, str]:
    mapping: dict[int, str] = {}
    for line in raw.splitlines():
        m = re.match(r"^\s*(\d+)[.、)]\s*(.+)$", line.strip())
        if m:
            mapping[int(m.group(1))] = m.group(2).strip()
    return mapping


def deepseek_chat(
    texts: list[str],
    *,
    direction: str,
    key: str,
    base: str,
    model: str,
    timeout: int = 180,
    retries: int = 4,
) -> list[str]:
    numbered = "\n".join(f"{i + 1}. {t}" for i, t in enumerate(texts))
    if direction == "zh2en":
        prompt = (
            "Translate the following Chinese subtitle cues into natural spoken English. "
            "Keep the same count and order. Each line must start with \"N. \". "
            "Do not merge cues, do not explain, do not add notes:\n"
            + numbered
        )
    else:
        prompt = (
            "把下面的英文字幕逐条翻译成简体中文，保持条数和顺序，每行以“序号. ”开头，"
            "不要合并、不要解释、不要添加说明：\n"
            + numbered
        )
    body = json.dumps(
        {
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "temperature": 0.2,
        },
        ensure_ascii=False,
    ).encode("utf-8")
    url = base.rstrip("/")
    if not url.endswith("/chat/completions"):
        url = url + "/chat/completions"
    last_err: Exception | None = None
    data: dict = {}
    for attempt in range(max(1, retries)):
        req = urllib.request.Request(
            url,
            data=body,
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {key}",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            last_err = None
            break
        except Exception as exc:  # noqa: BLE001
            last_err = exc
            wait = min(20.0, 1.5 * (2**attempt))
            log(f"deepseek retry {attempt + 1}/{retries}: {exc} (sleep {wait:.1f}s)")
            time.sleep(wait)
    if last_err is not None:
        raise last_err
    content = (
        ((data.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
    ).strip()
    mapping = parse_numbered(content)
    out: list[str] = []
    for i, src in enumerate(texts, 1):
        hit = mapping.get(i) or ""
        if direction == "zh2en":
            ok = bool(hit) and bool(_LATIN.search(hit))
        else:
            ok = bool(hit) and bool(_HAN.search(hit))
        out.append(hit if ok else src)
    return out


def translate_cues(
    cues: list[dict],
    *,
    direction: str,
    key: str,
    base: str,
    model: str,
    batch: int,
) -> list[dict]:
    out: list[dict] = []
    for i in range(0, len(cues), batch):
        chunk = cues[i : i + batch]
        texts = [c["text"] for c in chunk]
        translated = deepseek_chat(
            texts, direction=direction, key=key, base=base, model=model
        )
        for cue, text in zip(chunk, translated):
            out.append({"start": cue["start"], "end": cue["end"], "text": text})
        time.sleep(0.08)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=Path, required=True)
    ap.add_argument(
        "--media-root",
        type=Path,
        default=Path("/opt/acquireenglish/services/api/media"),
    )
    ap.add_argument(
        "--env-file",
        type=Path,
        default=Path("/opt/acquireenglish/services/api/.env"),
    )
    ap.add_argument("--batch", type=int, default=20)
    ap.add_argument("--model", default="")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--result", type=Path, default=Path("/tmp/ae_ds_result.json"))
    args = ap.parse_args()

    env = load_env(args.env_file)
    # also allow process env override
    key = (
        os.environ.get("DEEPSEEK_API_KEY")
        or env.get("DEEPSEEK_API_KEY")
        or env.get("OPENAI_API_KEY")
        or ""
    )
    if not key:
        raise SystemExit("no DEEPSEEK_API_KEY on ECS")
    base = (
        os.environ.get("DEEPSEEK_BASE_URL")
        or env.get("DEEPSEEK_BASE_URL")
        or "https://api.deepseek.com"
    )
    model = args.model or env.get("DEEPSEEK_MODEL") or "deepseek-chat"

    jobs = json.loads(args.jobs.read_text(encoding="utf-8"))
    if not isinstance(jobs, list):
        raise SystemExit("jobs must be a JSON list")

    results: list[dict] = []
    for job in jobs:
        item_id = str(job.get("id") or "")
        direction = str(job.get("direction") or "").strip().lower()
        src_rel = str(job.get("src_rel") or "").lstrip("/")
        dst_rel = str(job.get("dst_rel") or "").lstrip("/")
        if direction not in {"zh2en", "en2zh"} or not src_rel or not dst_rel:
            results.append(
                {
                    "id": item_id,
                    "ok": False,
                    "error": "bad job fields",
                }
            )
            continue
        src = args.media_root / src_rel
        dst = args.media_root / dst_rel
        if not src.is_file():
            results.append(
                {"id": item_id, "ok": False, "error": f"missing src {src_rel}"}
            )
            continue
        if dst.is_file() and dst.stat().st_size > 0 and not args.force:
            results.append(
                {
                    "id": item_id,
                    "ok": True,
                    "skipped": True,
                    "dst_rel": dst_rel,
                    "cues": 0,
                }
            )
            continue
        try:
            cues = parse_srt(src.read_text(encoding="utf-8", errors="ignore"))
            if not cues:
                results.append(
                    {"id": item_id, "ok": False, "error": "empty src cues"}
                )
                continue
            log(f"{item_id} {direction} cues={len(cues)} → {dst_rel}")
            out = translate_cues(
                cues,
                direction=direction,
                key=key,
                base=base,
                model=model,
                batch=max(1, args.batch),
            )
            write_srt(dst, out)
            results.append(
                {
                    "id": item_id,
                    "ok": True,
                    "skipped": False,
                    "dst_rel": dst_rel,
                    "cues": len(out),
                    "direction": direction,
                }
            )
        except Exception as exc:  # noqa: BLE001
            results.append({"id": item_id, "ok": False, "error": str(exc)[:400]})
            log(f"FAIL {item_id}: {exc}")

    args.result.write_text(
        json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    ok_n = sum(1 for r in results if r.get("ok"))
    fail_n = len(results) - ok_n
    log(f"done ok={ok_n} fail={fail_n} → {args.result}")
    print(json.dumps({"ok": ok_n, "fail": fail_n, "result": str(args.result)}))
    return 0 if fail_n == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())

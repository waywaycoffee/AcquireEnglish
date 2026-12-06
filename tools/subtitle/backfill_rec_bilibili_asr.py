#!/usr/bin/env python3
"""推荐位 B 站视频：拉音频 → ASR 出英文轨 → 缺中文则 LLM 机翻 → 写共享字幕库。

在 API 服务器上运行（需要 BILIBILI_COOKIE / DASHSCOPE_API_KEY / DEEPSEEK_API_KEY）：

  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/subtitle/backfill_rec_bilibili_asr.py --limit 3

规则（与 video_taxonomy.json#distribution_rules 一致）：
- 推荐位只收内容是英语的片子；本脚本 ASR 出英文轨后把 content_language 标成 en
- 中文轨只作为学习位的中英对照字幕存在，不用于推荐位展示
- 已有可用英文字幕的条目不重复跑（断点续跑）
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import httpx

API = Path("/opt/acquireenglish/services/api")
os.chdir(API)
sys.path.insert(0, str(API))

from app.asr_dashscope import transcribe_file_to_srt  # noqa: E402
from app.config import settings  # noqa: E402
from app.database import SessionLocal  # noqa: E402
from app.link_import import fetch_bilibili_official_subs, _bilibili_headers  # noqa: E402
from app.models import SharedBilibiliSubtitle  # noqa: E402
from app.shared_subtitle_store import upsert_shared_bilibili_pack  # noqa: E402
from sqlalchemy import select  # noqa: E402

CATALOG = API / "data" / "video_classified_catalog.json"


def _load_env(path: Path) -> None:
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        raw = line.strip()
        if not raw or raw.startswith("#") or "=" not in raw:
            continue
        key, value = raw.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


def _bilibili_bvids() -> list[str]:
    try:
        data = json.loads(CATALOG.read_text(encoding="utf-8"))
    except Exception:
        return []
    out: list[str] = []
    for row in data.get("items") or []:
        if not isinstance(row, dict):
            continue
        if str(row.get("source_type") or "").lower() != "bilibili":
            continue
        bvid = str(row.get("external_id") or "").strip()
        if bvid.upper().startswith("BV") and bvid not in out:
            out.append(bvid)
    return out


def _parse_srt(text: str) -> list[dict]:
    cues: list[dict] = []
    for block in re.split(r"\n\s*\n", (text or "").strip()):
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if len(lines) < 3 or "-->" not in lines[1]:
            continue
        start, end = [x.strip() for x in lines[1].split("-->", 1)]
        cues.append({"start": start, "end": end, "text": " ".join(lines[2:]).strip()})
    return cues


def _to_srt(cues: list[dict]) -> str:
    blocks = []
    for i, cue in enumerate(cues, start=1):
        blocks.append(f"{i}\n{cue['start']} --> {cue['end']}\n{cue.get('text') or ''}")
    return "\n\n".join(blocks) + "\n"


def translate_srt(srt: str, *, batch: int = 12, timeout: float = 60.0) -> str:
    """EN→ZH 机翻：DeepSeek chat，按条返回中文，失败时回退原文。"""
    key = os.environ.get("DEEPSEEK_API_KEY") or os.environ.get("OPENAI_API_KEY") or ""
    base = (
        os.environ.get("DEEPSEEK_BASE_URL")
        or os.environ.get("OPENAI_BASE_URL")
        or "https://api.deepseek.com/v1"
    ).rstrip("/")
    model = os.environ.get("DEEPSEEK_MODEL") or "deepseek-chat"
    cues = _parse_srt(srt)
    if not cues or not key:
        return ""
    out: list[dict] = []
    for i in range(0, len(cues), batch):
        chunk = cues[i : i + batch]
        payload = [{"i": j, "en": c["text"]} for j, c in enumerate(chunk)]
        prompt = (
            "把下面每一句英语字幕翻译成自然、口语化的简体中文。"
            "只输出 JSON 数组，每项 {\"i\":序号,\"zh\":译文}，不要解释。\n"
            + json.dumps(payload, ensure_ascii=False)
        )
        translated: dict[int, str] = {}
        try:
            resp = httpx.post(
                f"{base}/chat/completions",
                headers={"Authorization": f"Bearer {key}"},
                json={
                    "model": model,
                    "messages": [{"role": "user", "content": prompt}],
                    "temperature": 0.2,
                },
                timeout=timeout,
            )
            resp.raise_for_status()
            text = resp.json()["choices"][0]["message"]["content"]
            match = re.search(r"\[[\s\S]*\]", text)
            if match:
                for item in json.loads(match.group(0)):
                    translated[int(item.get("i", -1))] = str(item.get("zh") or "").strip()
        except Exception as exc:  # noqa: BLE001
            print(f"  translate batch {i} failed: {exc}", flush=True)
        for j, cue in enumerate(chunk):
            out.append(
                {
                    "start": cue["start"],
                    "end": cue["end"],
                    "text": translated.get(j) or cue["text"],
                }
            )
    return _to_srt(out)


async def process(
    client: httpx.AsyncClient,
    *,
    bvid: str,
    max_pages: int,
    dry_run: bool,
    no_translate: bool,
) -> dict:
    view = await client.get(
        "https://api.bilibili.com/x/web-interface/view", params={"bvid": bvid}
    )
    root = view.json()
    if root.get("code") != 0:
        return {"bvid": bvid, "error": root.get("message") or "view failed"}
    pages = [p for p in (root.get("data") or {}).get("pages") or [] if isinstance(p, dict)]
    pages = pages[:max_pages]
    stored = skipped = failed = 0
    for page in pages:
        number = int(page.get("page") or 1)
        cid = page.get("cid")
        if not cid:
            failed += 1
            continue
        async with SessionLocal() as db:
            existing = await db.scalar(
                select(SharedBilibiliSubtitle).where(
                    SharedBilibiliSubtitle.bvid == bvid.upper(),
                    SharedBilibiliSubtitle.page == number,
                )
            )
            if existing and existing.subtitle_en_srt:
                skipped += 1
                print(f"  {bvid} p{number}: already stored", flush=True)
                continue
        if dry_run:
            print(f"  {bvid} p{number}: dry-run", flush=True)
            stored += 1
            continue
        try:
            play = await client.get(
                "https://api.bilibili.com/x/player/playurl",
                params={"bvid": bvid, "cid": cid, "fnval": 16, "qn": 16},
            )
            audio = ((play.json().get("data") or {}).get("dash") or {}).get("audio") or []
            if not audio:
                raise RuntimeError("No accessible audio stream")
            track = min(audio, key=lambda x: x.get("bandwidth", 0))
            url = track.get("baseUrl") or track.get("base_url")
            with tempfile.TemporaryDirectory(prefix="rec-bili-asr-") as folder:
                source = Path(folder) / "source.m4a"
                # bilivideo CDN 会 302 到另一路 CDN，httpx 流式跟随在 ECS 上会 WriteTimeout，
                # 改用 curl -L 拉取（实测稳定，7MB/秒级）。
                subprocess.run(
                    [
                        "curl", "-sL", "--max-time", "600",
                        "-H", "Referer: https://www.bilibili.com/",
                        "-H", "User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
                        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36",
                        url, "-o", str(source),
                    ],
                    check=True,
                )
                if source.stat().st_size < 100_000:
                    raise RuntimeError(f"audio too small: {source.stat().st_size}B")
                wav = Path(folder) / "audio.wav"
                subprocess.run(
                    ["ffmpeg", "-loglevel", "error", "-i", str(source), "-ar", "16000", "-ac", "1", str(wav)],
                    check=True,
                )
                english = await transcribe_file_to_srt(
                    wav, api_key=settings.dashscope_api_key, language="en"
                )
            _, official_zh = await fetch_bilibili_official_subs(
                client, bvid=bvid, cid=int(cid)
            )
            chinese = official_zh or ""
            if not chinese and not no_translate:
                chinese = translate_srt(english)
            async with SessionLocal() as db:
                result = await upsert_shared_bilibili_pack(
                    db,
                    bvid=bvid,
                    page=number,
                    cid=int(cid),
                    duration_sec=int(page.get("duration") or 0) or None,
                    subtitle_en_srt=english,
                    subtitle_zh_srt=chinese or None,
                    source_origin="asr+zh" if chinese else "asr",
                )
                if not result.stored:
                    raise RuntimeError(f"quality gate rejected: {result.reason}")
            stored += 1
            print(
                f"  {bvid} p{number}: stored q={result.quality_score:.2f} cues={result.cue_count} zh={bool(chinese)}",
                flush=True,
            )
        except Exception as exc:  # noqa: BLE001
            failed += 1
            print(f"  {bvid} p{number}: FAILED {type(exc).__name__}: {exc}", flush=True)
            if os.environ.get("REC_BILI_DEBUG"):
                import traceback

                traceback.print_exc()
    return {"bvid": bvid, "stored": stored, "skipped": skipped, "failed": failed}


async def amain(args: argparse.Namespace) -> int:
    _load_env(API / ".env")
    from app.config import settings as s

    s.bilibili_cookie = os.environ.get("BILIBILI_COOKIE", s.bilibili_cookie)
    bvids = args.bvid or _bilibili_bvids()
    if args.limit:
        bvids = bvids[: args.limit]
    print("bvids", len(bvids), bvids[:5], flush=True)
    summary = []
    async with httpx.AsyncClient(
        headers=_bilibili_headers(s.bilibili_cookie), timeout=60, follow_redirects=True
    ) as client:
        for bvid in bvids:
            print("==>", bvid, flush=True)
            try:
                summary.append(
                    await process(
                        client,
                        bvid=bvid,
                        max_pages=args.max_pages,
                        dry_run=args.dry_run,
                        no_translate=args.no_translate,
                    )
                )
            except Exception as exc:  # noqa: BLE001
                summary.append({"bvid": bvid, "error": str(exc)})
    print(json.dumps(summary, ensure_ascii=False, indent=2), flush=True)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bvid", action="append", default=[])
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--max-pages", type=int, default=1)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--no-translate", action="store_true")
    return asyncio.run(amain(ap.parse_args()))


if __name__ == "__main__":
    raise SystemExit(main())

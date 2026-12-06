#!/usr/bin/env python3
"""ECS: probe+download EN/ZH softsubs for both-missing KEEP BVs."""
from __future__ import annotations

import json
from pathlib import Path

import httpx

API = Path("/opt/acquireenglish/services/api")
MEDIA = API / "media"
BVIDS = Path("/tmp/missing_both_bvids.json")
REPORT = Path("/tmp/missing_softsub_fetch.json")
OUT = Path("/tmp/missing_softsubs")


def load_cookie() -> str:
    for line in (API / ".env").read_text(encoding="utf-8", errors="ignore").splitlines():
        if line.startswith("BILIBILI_COOKIE="):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    return ""


def ts(sec: float) -> str:
    ms = max(0, int(round(sec * 1000)))
    h, ms = divmod(ms, 3600000)
    m, ms = divmod(ms, 60000)
    s, ms = divmod(ms, 1000)
    return f"{h:02}:{m:02}:{s:02},{ms:03}"


def json_to_srt(payload: dict | list) -> str:
    body = payload.get("body") if isinstance(payload, dict) else payload
    if not isinstance(body, list):
        return ""
    blocks: list[str] = []
    for i, cue in enumerate(body, 1):
        if not isinstance(cue, dict):
            continue
        text = str(cue.get("content") or cue.get("text") or "").strip()
        if not text:
            continue
        start = float(cue.get("from") or cue.get("start") or 0)
        end = float(cue.get("to") or cue.get("end") or (start + 1))
        blocks.append(f"{i}\n{ts(start)} --> {ts(end)}\n{text}\n")
    return "\n".join(blocks)


def pick_urls(soft: list[dict]) -> tuple[str | None, str | None]:
    en_url = zh_url = zh_ai = None
    for s in soft:
        lan = (s.get("lan") or "").lower()
        url = s.get("url") or ""
        if not url:
            continue
        if ("en" in lan or "英" in str(s.get("lan_doc") or "")) and not en_url:
            en_url = url
        if lan.startswith("zh") and "ai" not in lan:
            zh_url = url
        elif "中" in str(s.get("lan_doc") or "") or "ai-zh" in lan:
            zh_ai = zh_ai or url
    return en_url, zh_url or zh_ai


def main() -> int:
    bvids = json.loads(BVIDS.read_text(encoding="utf-8"))
    cookie = load_cookie()
    headers = {
        "User-Agent": "Mozilla/5.0",
        "Referer": "https://www.bilibili.com",
        "Cookie": cookie,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    report: list[dict] = []
    with httpx.Client(headers=headers, timeout=45.0, follow_redirects=True) as client:
        for bvid in bvids:
            row: dict = {"bvid": bvid, "en": False, "zh": False, "soft": []}
            try:
                r = client.get(
                    "https://api.bilibili.com/x/web-interface/view",
                    params={"bvid": bvid},
                )
                data = (r.json() or {}).get("data") or {}
                pages = data.get("pages") or []
                cid = (pages[0] if pages else {}).get("cid") or data.get("cid")
                if not cid:
                    row["error"] = "no_cid"
                    report.append(row)
                    continue
                pr = client.get(
                    "https://api.bilibili.com/x/player/v2",
                    params={"bvid": bvid, "cid": cid},
                )
                soft = (
                    (((pr.json() or {}).get("data") or {}).get("subtitle") or {}).get(
                        "subtitles"
                    )
                    or []
                )
                row["soft"] = [
                    (s.get("lan") or "") for s in soft if isinstance(s, dict)
                ]
                en_url, zh_url = pick_urls(
                    [
                        {
                            "lan": s.get("lan"),
                            "lan_doc": s.get("lan_doc"),
                            "url": s.get("subtitle_url") or s.get("url"),
                        }
                        for s in soft
                    ]
                )
                dest = MEDIA / "subtitles" / "bilibili" / bvid
                dest.mkdir(parents=True, exist_ok=True)
                tmp = OUT / bvid
                tmp.mkdir(parents=True, exist_ok=True)
                for kind, url in (("en", en_url), ("zh", zh_url)):
                    if not url:
                        continue
                    if url.startswith("//"):
                        url = "https:" + url
                    payload = client.get(url).json()
                    srt = json_to_srt(payload)
                    if not srt.strip():
                        continue
                    (tmp / f"{kind}.srt").write_text(srt, encoding="utf-8")
                    (dest / f"{kind}.srt").write_text(srt, encoding="utf-8")
                    row[kind] = True
            except Exception as exc:  # noqa: BLE001
                row["error"] = str(exc)[:200]
            report.append(row)
            print(
                f"{bvid} en={row.get('en')} zh={row.get('zh')} soft={row.get('soft')}",
                flush=True,
            )
    REPORT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    got = sum(1 for r in report if r.get("en") or r.get("zh"))
    print(f"done got_any={got}/{len(report)} → {REPORT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

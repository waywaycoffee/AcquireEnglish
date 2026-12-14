"""Fetch metadata + captions for YouTube / Bilibili paste links."""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from urllib.parse import parse_qs, urlsplit

import httpx

_YT_ID = re.compile(
    r"(?:youtu\.be/|youtube\.com/(?:watch\?v=|embed/|shorts/|live/))([A-Za-z0-9_-]{6,})",
    re.I,
)
_BV = re.compile(r"bilibili\.com/video/(BV[0-9A-Za-z]+)", re.I)
_AV = re.compile(r"bilibili\.com/video/(?:av)?(\d+)", re.I)
_BV_ONLY = re.compile(r"^BV[0-9A-Za-z]+$", re.I)
_AV_ONLY = re.compile(r"^av?(\d+)$", re.I)

_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
        "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    ),
    "Referer": "https://www.bilibili.com",
    "Accept": "application/json, text/plain, */*",
}


def _normalize_bilibili_cookie(cookie: str | None) -> str | None:
    raw = (cookie or "").strip()
    if not raw:
        return None
    if "sessdata=" not in raw.lower():
        return f"SESSDATA={raw}"
    return raw


def _bilibili_headers(cookie: str | None = None) -> dict[str, str]:
    """Browser-like headers for Bilibili API / CDN. Cookie unlocks login-gated CC."""
    headers = dict(_HEADERS)
    normalized = _normalize_bilibili_cookie(cookie)
    if normalized:
        headers["Cookie"] = normalized
    return headers


@dataclass
class LinkImportPayload:
    source: str
    external_id: str
    title: str
    author: str | None
    watch_url: str
    duration_sec: int
    subtitle_en_srt: str | None
    subtitle_zh_srt: str | None


def detect_source(url: str) -> str | None:
    raw = url.strip()
    if _YT_ID.search(raw) or re.fullmatch(r"[A-Za-z0-9_-]{11}", raw):
        return "youtube"
    if (
        "b23.tv" in raw.lower()
        or _BV.search(raw)
        or _AV.search(raw)
        or _BV_ONLY.match(raw)
        or _AV_ONLY.match(raw)
    ):
        return "bilibili"
    return None


async def _resolve_bilibili_short_url(url: str) -> str:
    """Follow b23.tv (and similar) redirects to a canonical watch URL."""
    raw = url.strip()
    if "b23.tv" not in raw.lower():
        return raw
    headers = _bilibili_headers()
    async with httpx.AsyncClient(headers=headers, timeout=15.0, follow_redirects=True) as client:
        response = await client.get(raw)
        return str(response.url)


def _fmt_ts(seconds: float) -> str:
    total_ms = int(round(seconds * 1000))
    h, rem = divmod(total_ms, 3600_000)
    m, rem = divmod(rem, 60_000)
    s, ms = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


_CJK = re.compile(r"[\u4e00-\u9fff]")


def _srt_looks_chinese(srt: str) -> bool:
    """True when most non-empty cue lines contain CJK (mislabeled en tracks)."""
    lines = [ln.strip() for ln in srt.splitlines() if ln.strip() and "-->" not in ln and not ln.strip().isdigit()]
    if not lines:
        return False
    hits = sum(1 for ln in lines if _CJK.search(ln))
    return hits * 2 >= len(lines)


def _cues_to_srt(cues: list[tuple[float, float, str]]) -> str | None:
    if not cues:
        return None
    lines: list[str] = []
    for i, (start, end, text) in enumerate(cues, start=1):
        content = text.strip()
        if not content:
            continue
        lines.append(str(i))
        lines.append(f"{_fmt_ts(start)} --> {_fmt_ts(end)}")
        lines.append(content)
        lines.append("")
    return "\n".join(lines) if lines else None


async def import_link(url: str, *, bilibili_cookie: str | None = None) -> LinkImportPayload:
    source = detect_source(url)
    if source == "youtube":
        return await _import_youtube(url)
    if source == "bilibili":
        resolved = await _resolve_bilibili_short_url(url)
        query = parse_qs(urlsplit(resolved).query)
        page = query.get("p", ["1"])[0]
        if not re.fullmatch(r"[1-9][0-9]{0,4}", page):
            raise ValueError("B站分集编号无效")
        return await _import_bilibili(resolved, cookie=bilibili_cookie, page=int(page))
    raise ValueError("仅支持 YouTube 或 Bilibili 链接")


async def _import_youtube(raw: str) -> LinkImportPayload:
    match = _YT_ID.search(raw.strip())
    video_id = match.group(1) if match else raw.strip()
    if not re.fullmatch(r"[A-Za-z0-9_-]{6,}", video_id):
        raise ValueError("无效的 YouTube 链接")
    watch = f"https://www.youtube.com/watch?v={video_id}"
    title = f"YouTube {video_id}"
    author = None
    duration = 60
    en_srt = None
    zh_srt = None

    async with httpx.AsyncClient(headers=_HEADERS, timeout=25.0, follow_redirects=True) as client:
        try:
            oembed = await client.get(
                "https://www.youtube.com/oembed",
                params={"url": watch, "format": "json"},
            )
            if oembed.status_code == 200:
                data = oembed.json()
                title = data.get("title") or title
                author = data.get("author_name")
        except Exception:
            pass

        for lang, bucket in (("en", "en"), ("zh-Hans", "zh"), ("zh-CN", "zh"), ("a.en", "en")):
            try:
                timed = await client.get(
                    "https://www.youtube.com/api/timedtext",
                    params={"v": video_id, "lang": lang, "fmt": "vtt"},
                )
                if timed.status_code != 200 or not timed.text.strip():
                    continue
                srt = _vtt_to_srt(timed.text)
                if bucket == "en" and en_srt is None:
                    en_srt = srt
                if bucket == "zh" and zh_srt is None:
                    zh_srt = srt
            except Exception:
                continue

    return LinkImportPayload(
        source="youtube",
        external_id=video_id,
        title=title,
        author=author,
        watch_url=watch,
        duration_sec=duration,
        subtitle_en_srt=en_srt,
        subtitle_zh_srt=zh_srt,
    )


def _vtt_to_srt(vtt: str) -> str | None:
    cues: list[tuple[float, float, str]] = []
    blocks = re.split(r"\n\n+", vtt.replace("\r", "").strip())
    for block in blocks:
        lines = [ln for ln in block.split("\n") if ln.strip()]
        if not lines:
            continue
        time_line = next((ln for ln in lines if "-->" in ln), None)
        if not time_line:
            continue
        left, right = [p.strip() for p in time_line.split("-->")]
        right = right.split(" ")[0]
        start = _parse_vtt_ts(left)
        end = _parse_vtt_ts(right)
        text = " ".join(ln for ln in lines if ln != time_line and not ln.isdigit())
        text = re.sub(r"<[^>]+>", "", text).strip()
        if text:
            cues.append((start, end, text))
    return _cues_to_srt(cues)


def _parse_vtt_ts(value: str) -> float:
    value = value.strip().replace(",", ".")
    parts = value.split(":")
    if len(parts) == 3:
        h, m, s = parts
    elif len(parts) == 2:
        h = "0"
        m, s = parts
    else:
        return 0.0
    return int(h) * 3600 + int(m) * 60 + float(s)


async def fetch_bilibili_official_subs(
    client: httpx.AsyncClient,
    *,
    bvid: str,
    cid: int,
) -> tuple[str | None, str | None]:
    """Pull EN/ZH official or AI CC tracks for one cid. Returns (en_srt, zh_srt)."""
    en_srt = None
    zh_srt = None
    try:
        player = await client.get(
            "https://api.bilibili.com/x/player/v2",
            params={"bvid": bvid, "cid": cid},
        )
        player_root = player.json()
        subs = (((player_root.get("data") or {}).get("subtitle") or {}).get("subtitles")) or []
        for item in subs:
            lan = (item.get("lan") or "").lower()
            sub_url = item.get("subtitle_url") or ""
            if not sub_url:
                continue
            if sub_url.startswith("//"):
                sub_url = "https:" + sub_url
            is_zh = "zh" in lan or "中" in lan
            is_en = lan.startswith("en") or "英" in lan
            if not is_zh and not is_en:
                continue
            sub_res = await client.get(sub_url)
            body = (
                sub_res.json()
                if sub_res.headers.get("content-type", "").startswith("application/json")
                else json.loads(sub_res.text)
            )
            cues = [
                (float(c.get("from") or 0), float(c.get("to") or 0), str(c.get("content") or ""))
                for c in (body.get("body") or [])
            ]
            srt = _cues_to_srt(cues)
            if not srt:
                continue
            # lan tags lie often (ai-en with Chinese body). Prefer body.
            body_zh = _srt_looks_chinese(srt)
            if is_en and en_srt is None and not body_zh:
                en_srt = srt
            elif (is_zh or body_zh) and zh_srt is None:
                zh_srt = srt
            elif is_en and en_srt is None and body_zh and zh_srt is None:
                zh_srt = srt
    except Exception:
        return en_srt, zh_srt
    return en_srt, zh_srt


async def _import_bilibili(
    raw: str, *, cookie: str | None = None, page: int = 1
) -> LinkImportPayload:
    text = raw.strip()
    params: dict[str, str] = {}
    bv = _BV.search(text)
    if bv:
        params["bvid"] = bv.group(1)
    elif _BV_ONLY.match(text):
        params["bvid"] = text
    else:
        av = _AV.search(text) or _AV_ONLY.match(text)
        if not av:
            raise ValueError("无效的 Bilibili 链接")
        params["aid"] = av.group(1)

    want_page = max(1, int(page or 1))
    headers = _bilibili_headers(cookie)
    async with httpx.AsyncClient(headers=headers, timeout=25.0, follow_redirects=True) as client:
        try:
            view = await client.get(
                "https://api.bilibili.com/x/web-interface/view",
                params=params, timeout=8.0,
            )
            view.raise_for_status()
        except (httpx.TransportError, httpx.HTTPStatusError) as exc:
            if isinstance(exc, httpx.HTTPStatusError) and exc.response.status_code not in {412, 429}:
                raise
            # A curated entry can be saved without claiming the stream or
            # subtitles are available. Never substitute another episode.
            from app.services.recommended_bilibili import load_catalog

            wanted = params.get("bvid")
            if wanted and want_page == 1:
                for channel in load_catalog():
                    for entry in channel.get("videos") or []:
                        if entry.get("bvid") == wanted and entry.get("title"):
                            return LinkImportPayload(
                                source="bilibili", external_id=wanted,
                                title=entry["title"], author=channel.get("display_name"),
                                watch_url=f"https://www.bilibili.com/video/{wanted}",
                                duration_sec=int(entry.get("duration_sec") or 0),
                                subtitle_en_srt=None, subtitle_zh_srt=None,
                            )
            raise
        root = view.json()
        if root.get("code") != 0:
            raise ValueError(root.get("message") or "无法获取 Bilibili 视频")
        data = root.get("data") or {}
        bvid = data.get("bvid") or params.get("bvid") or ""
        aid = data.get("aid") or params.get("aid")
        title = (data.get("title") or "").strip() or (bvid or f"av{aid}")
        author = (data.get("owner") or {}).get("name")
        pages = data.get("pages") if isinstance(data.get("pages"), list) else []
        page_row = None
        for row in pages:
            if isinstance(row, dict) and int(row.get("page") or 0) == want_page:
                page_row = row
                break
        if page_row is None and pages and want_page == 1 and isinstance(pages[0], dict):
            page_row = pages[0]
        if page_row is None and want_page > 1:
            raise ValueError("未找到指定的B站分集")
        cid = (page_row or {}).get("cid") if isinstance(page_row, dict) else data.get("cid")
        duration = int(
            (page_row or {}).get("duration")
            if isinstance(page_row, dict) and page_row.get("duration")
            else data.get("duration") or 60
        )
        if isinstance(page_row, dict) and page_row.get("part"):
            part = str(page_row.get("part") or "").strip()
            if part and part not in title:
                title = f"{title} · {part}"
        watch = f"https://www.bilibili.com/video/{bvid}" if bvid else f"https://www.bilibili.com/video/av{aid}"
        if want_page > 1 and bvid:
            watch = f"{watch}?p={want_page}"
        external_id = bvid or f"av{aid}"
        if want_page > 1 and bvid:
            external_id = f"{bvid}-p{want_page}"

        en_srt = None
        zh_srt = None
        if cid and bvid:
            en_srt, zh_srt = await fetch_bilibili_official_subs(
                client, bvid=str(bvid), cid=int(cid)
            )

    return LinkImportPayload(
        source="bilibili",
        external_id=external_id,
        title=title,
        author=author,
        watch_url=watch,
        duration_sec=duration,
        subtitle_en_srt=en_srt,
        subtitle_zh_srt=zh_srt,
    )


def to_course_out(row_id: int, payload: LinkImportPayload | None = None, *, row=None) -> dict:
    """Build CourseOut-compatible dict from DB row or payload."""
    if row is not None:
        source = row.source
        external_id = row.external_id
        title = row.title
        author = row.author
        watch_url = row.watch_url
        duration_sec = row.duration_sec
        has_en = bool(row.subtitle_en_srt)
        has_zh = bool(row.subtitle_zh_srt)
        course_id = f"link-{row.id}"
    else:
        assert payload is not None
        source = payload.source
        external_id = payload.external_id
        title = payload.title
        author = payload.author
        watch_url = payload.watch_url
        duration_sec = payload.duration_sec
        has_en = bool(payload.subtitle_en_srt)
        has_zh = bool(payload.subtitle_zh_srt)
        course_id = f"link-preview-{external_id}"

    lesson_id = f"{course_id}-01"
    tag = source
    video_url = watch_url
    if row is not None and str(source).endswith("_netdisk"):
        from app.services.netdisk_play import signed_play_url

        video_url = signed_play_url(row.id, row.user_id)
    return {
        "id": course_id,
        "title": title,
        "titleZh": title,
        "description": f"{author + ' · ' if author else ''}{watch_url}",
        "coverUrl": None,
        "level": "A2",
        "tags": [tag, "import"],
        "lessons": [
            {
                "id": lesson_id,
                "title": title,
                "index": 1,
                "durationSec": float(duration_sec),
                "videoUrl": video_url,
                "subtitles": {
                    "en": f"/api/imports/{row.id}/srt/en" if row is not None and has_en else "",
                    "zh": f"/api/imports/{row.id}/srt/zh" if row is not None and has_zh else None,
                },
            }
        ],
    }

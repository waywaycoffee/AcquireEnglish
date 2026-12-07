"""闪卡插画的物件编号标注：视觉模型定位 + 本地绘制数字徽章。

出图模型（Seedream）画不准数字，所以编号不在生成阶段画，而是生成后用
Qwen3-VL 定位每个目标词在图中的位置，再由 PIL 画上深底白字小徽章。
编号顺序与卡片正面的词条顺序一致（1..N），所以徽章 = 词条。
"""

from __future__ import annotations

import base64
import io
import json
import logging
import re

import httpx
from PIL import Image, ImageDraw, ImageFont

from app.config import settings

logger = logging.getLogger(__name__)

_JSON_ARRAY_RE = re.compile(r"\[[\s\S]*\]")
_DASHSCOPE_URL = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"

_SYSTEM = (
    "You locate target objects inside an illustration for English learners. "
    "Return ONLY a JSON array, no markdown. Each item: "
    '{"n":1,"x":0.42,"y":0.55}. '
    "n is the target number given by the user, x/y are the normalized center "
    "(0-1, origin top-left) of the object that represents that target word. "
    "Rules: return exactly one item per target when the object is clearly visible; "
    "skip a target if you truly cannot find it; never invent coordinates for "
    "objects that are absent; prefer the object itself, not a shadow or reflection."
)


def _clamp01(value: object) -> float | None:
    try:
        n = float(value)  # type: ignore[arg-type]
    except (TypeError, ValueError):
        return None
    return min(1.0, max(0.0, n))


_OBJ_RE = re.compile(r'\{\s*"n"\s*:\s*(\d+)([^{}]*)\}')
_NUM_RE = re.compile(r'-?\d+(?:\.\d+)?')


def _parse(raw: str) -> list[dict[str, float]]:
    """Tolerant parse: the model sometimes drops the "y" key mid-array."""
    out: list[dict[str, float]] = []
    seen: set[int] = set()
    for match in _OBJ_RE.finditer(raw or ""):
        n = int(match.group(1))
        if n in seen:
            continue
        nums = [float(v) for v in _NUM_RE.findall(match.group(2))]
        nums = [v for v in nums if 0.0 <= v <= 1.0]
        if len(nums) < 2:
            continue
        seen.add(n)
        out.append({"n": float(n), "x": nums[0], "y": nums[1]})
    return out


def _shrink(image: bytes, max_side: int = 1024, quality: int = 88) -> bytes:
    """Repack to a small JPEG — 2K PNGs are ~8 MB and get rejected by DashScope."""
    try:
        img = Image.open(io.BytesIO(image)).convert("RGB")
    except OSError:
        return image
    img.thumbnail((max_side, max_side), Image.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=quality)
    return buf.getvalue()


def _targets(words: list[dict]) -> list[tuple[int, str, str]]:
    rows: list[tuple[int, str, str]] = []
    for item in words:
        lemma = str(item.get("lemma") or "").strip()
        if not lemma:
            continue
        rows.append((len(rows) + 1, lemma, str(item.get("gloss") or "").strip()))
    return rows


async def locate_words(image: bytes, words: list[dict]) -> list[dict[str, float]]:
    """Return [{n, x, y}] normalized centers; empty list on failure."""
    api_key = (settings.dashscope_api_key or "").strip()
    targets = _targets(words)
    if not api_key or not targets:
        return []
    listing = "；".join(f'{n}. {lemma}（{gloss or lemma}）' for n, lemma, gloss in targets)
    b64 = base64.b64encode(_shrink(image)).decode()
    mime = "image/jpeg"
    payload = {
        "model": (getattr(settings, "scene_vl_model", None) or "qwen3-vl-plus").strip(),
        "messages": [
            {"role": "system", "content": _SYSTEM},
            {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            f"Targets: {listing}\n"
                            "Locate each target object in this illustration and return "
                            "the JSON array now."
                        ),
                    },
                    {"type": "image_url", "image_url": {"url": f"data:{mime};base64,{b64}"}},
                ],
            },
        ],
        "temperature": 0.1,
    }
    try:
        async with httpx.AsyncClient(timeout=60) as client:
            resp = await client.post(
                _DASHSCOPE_URL,
                headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
                json=payload,
            )
        if resp.status_code >= 400:
            logger.warning("flashcard badge locate failed %s: %s", resp.status_code, resp.text[:200])
            return []
        content = (
            resp.json().get("choices", [{}])[0].get("message", {}).get("content", "")
        )
    except (httpx.HTTPError, ValueError) as exc:
        logger.warning("flashcard badge locate error: %s", exc)
        return []
    hits = _parse(content if isinstance(content, str) else str(content))
    valid = {n for n, _, _ in targets}
    return [h for h in hits if int(h["n"]) in valid]


def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for name in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/dejavu/DejaVuSans-Bold.ttf",
        "/opt/acquireenglish/services/api/assets/fonts/DejaVuSans-Bold.ttf",
    ):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def paint_badges(png: bytes, anchors: list[dict[str, float]]) -> bytes:
    """Draw numbered badges on the image; returns PNG bytes (unchanged on error)."""
    if not anchors:
        return png
    try:
        img = Image.open(io.BytesIO(png)).convert("RGB")
    except OSError:
        return png
    draw = ImageDraw.Draw(img, "RGBA")
    side = min(img.width, img.height)
    radius = max(14, int(side * 0.033))
    font = _font(int(radius * 1.25))
    for anchor in anchors:
        cx = int(anchor["x"] * img.width)
        cy = int(anchor["y"] * img.height)
        cx = min(max(cx, radius + 2), img.width - radius - 2)
        cy = min(max(cy, radius + 2), img.height - radius - 2)
        draw.ellipse(
            (cx - radius, cy - radius, cx + radius, cy + radius),
            fill=(38, 33, 28, 232),
            outline=(251, 243, 228, 235),
            width=max(2, radius // 9),
        )
        text = str(int(anchor["n"]))
        box = draw.textbbox((0, 0), text, font=font)
        tw, th = box[2] - box[0], box[3] - box[1]
        draw.text(
            (cx - tw / 2 - box[0], cy - th / 2 - box[1]),
            text,
            font=font,
            fill=(252, 248, 240, 255),
        )
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


async def label_image(png: bytes, words: list[dict]) -> bytes:
    """Locate targets then paint badges; falls back to the original image."""
    if len(_targets(words)) < 2:
        return png
    anchors = await locate_words(png, words)
    if not anchors:
        logger.info("flashcard badges skipped: no anchors")
        return png
    if len(anchors) < max(2, int(len(_targets(words)) * 0.6)):
        logger.info(
            "flashcard badges skipped: %s/%s located", len(anchors), len(_targets(words))
        )
        return png
    try:
        return paint_badges(png, anchors)
    except Exception as exc:  # noqa: BLE001
        logger.warning("flashcard badge paint failed: %s", exc)
        return png

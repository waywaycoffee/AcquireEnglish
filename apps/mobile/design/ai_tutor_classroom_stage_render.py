#!/usr/bin/env python3
"""Render AI私教课堂 Pencil frames → PNG for design confirmation.

Layout (inspired by Ages 4-6 classroom screenshot):
  Left  ~70%  large lesson STAGE card
  Right ~28%  teacher video (top) + student cam (bottom)
  Bottom center floating pill: mic / end / camera

Dark-first tokens by default; one calm light classroom variant for comparison.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "ai_tutor_classroom_stage.pen"
EXPORT = ROOT / "exports" / "ai-tutor-classroom-stage"

W, H = 1280, 800


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    candidates = (
        "/System/Library/Fonts/STHeiti Medium.ttc" if bold else "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
    )
    for path in candidates:
        try:
            return ImageFont.truetype(path, size, index=0)
        except OSError:
            continue
    return ImageFont.load_default()


def rr(draw: ImageDraw.ImageDraw, box, r, fill, outline=None, width=1):
    draw.rounded_rectangle(box, radius=r, fill=fill, outline=outline, width=width)


def txt(draw, xy, s, f, fill, anchor=None):
    draw.text(xy, s, font=f, fill=fill, anchor=anchor)


def star(draw, cx, cy, r, fill):
    pts = []
    for i in range(10):
        ang = -math.pi / 2 + i * math.pi / 5
        rad = r if i % 2 == 0 else r * 0.45
        pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    draw.polygon(pts, fill=fill)


def draw_person(draw, box, *, hair, skin, shirt, label, label_fill, label_bg):
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    # soft room bg
    rr(draw, box, 14, "#3A2E28", "#4A3A32", 1)
    # window light
    draw.rectangle((x0 + 10, y0 + 10, x0 + bw // 3, y0 + bh // 3), fill="#5A6A78")
    # head + torso
    hx = x0 + bw // 2
    hy = y0 + int(bh * 0.38)
    hr = int(min(bw, bh) * 0.16)
    draw.ellipse((hx - hr, hy - hr, hx + hr, hy + hr), fill=skin)
    draw.ellipse((hx - hr - 4, hy - hr - 8, hx + hr + 4, hy - 4), fill=hair)
    draw.ellipse(
        (hx - int(hr * 1.4), hy + hr // 2, hx + int(hr * 1.4), y1 - 18),
        fill=shirt,
    )
    # badge
    tw = max(72, len(label) * 12 + 20)
    bx0 = x0 + 12
    by0 = y1 - 36
    rr(draw, (bx0, by0, bx0 + tw, by0 + 24), 10, label_bg)
    txt(draw, (bx0 + tw // 2, by0 + 12), label, font(11, True), label_fill, anchor="mm")


def draw_vocab_tile(draw, box, emoji_like: str, word: str, gloss: str, accent, soft, text, muted):
    x0, y0, x1, y1 = box
    rr(draw, box, 22, soft, accent, 2)
    # illustration circle
    cx = (x0 + x1) // 2
    cy = y0 + 78
    draw.ellipse((cx - 46, cy - 46, cx + 46, cy + 46), fill=accent)
    txt(draw, (cx, cy), emoji_like, font(34, True), "#FFFFFF", anchor="mm")
    txt(draw, (cx, y1 - 58), word, font(28, True), text, anchor="mm")
    txt(draw, (cx, y1 - 28), gloss, font(13), muted, anchor="mm")


def draw_controls(draw, cx, cy, *, pill, blue, red, icon):
    # pill background
    rr(draw, (cx - 150, cy - 28, cx + 150, cy + 28), 28, pill, None)
    # mic
    draw.ellipse((cx - 118, cy - 22, cx - 74, cy + 22), fill=blue)
    txt(draw, (cx - 96, cy), "🎙", font(16), icon, anchor="mm")
    # end
    draw.ellipse((cx - 22, cy - 22, cx + 22, cy + 22), fill=red)
    txt(draw, (cx, cy), "✕", font(18, True), icon, anchor="mm")
    # cam
    draw.ellipse((cx + 74, cy - 22, cx + 118, cy + 22), fill=blue)
    txt(draw, (cx + 96, cy), "📷", font(15), icon, anchor="mm")


def render_session(*, dark: bool, mode: str = "vocab") -> Image.Image:
    if dark:
        bg = "#1A1C20"
        stage = "#22252E"
        stage_border = "#343845"
        text = "#F3F4F6"
        muted = "#9AA0AE"
        accent = "#4DBAF0"
        soft_a = "#1C2A3A"
        soft_b = "#3A3220"
        soft_c = "#1E3A28"
        accent_b = "#FFD58C"
        accent_c = "#58CC02"
        pill = "#2A2E38"
        blue = "#4DBAF0"
        red = "#F26D5B"
        icon = "#FFFFFF"
        chip_bg = "#3D2A28"
        chip_fg = "#F26D5B"
        demo_bg = "#163038"
        demo_fg = "#40C4AA"
    else:
        bg = "#AED9E0"
        stage = "#FFFFFF"
        stage_border = "#C5DCE2"
        text = "#1A3A4A"
        muted = "#5A7A88"
        accent = "#2F80ED"
        soft_a = "#E8F4FF"
        soft_b = "#FFF6D8"
        soft_c = "#E6F8EC"
        accent_b = "#E8A800"
        accent_c = "#2E9B4A"
        pill = "#FFFFFF"
        blue = "#2F80ED"
        red = "#E74C3C"
        icon = "#FFFFFF"
        chip_bg = "#FFE8E4"
        chip_fg = "#E74C3C"
        demo_bg = "#E6F7F2"
        demo_fg = "#0F766E"

    img = Image.new("RGB", (W, H), hex_rgb(bg))
    draw = ImageDraw.Draw(img)

    # stage
    sx0, sy0, sx1, sy1 = 24, 56, 924, 680
    rr(draw, (sx0, sy0, sx1, sy1), 28, stage, stage_border, 2)

    # stage header
    star(draw, sx0 + 36, sy0 + 36, 10, accent_b if not dark else "#FFC800")
    txt(draw, (sx0 + 56, sy0 + 36), "今日私教 · 咖啡店点单", font(16, True), muted, anchor="lm")
    rr(draw, (sx1 - 120, sy0 + 22, sx1 - 24, sy0 + 50), 12, chip_bg)
    txt(draw, (sx1 - 72, sy0 + 36), "讲解中", font(12, True), chip_fg, anchor="mm")

    if mode == "vocab":
        # three vocab tiles — reference Cat/Dog/Apple composition
        gap = 24
        tile_w = (sx1 - sx0 - 64 - gap * 2) // 3
        tile_h = 280
        ty0 = sy0 + 100
        tiles = [
            ("☕", "Order", "点单", accent, soft_a),
            ("🥛", "Latte", "拿铁", accent_b, soft_b),
            ("🧾", "Receipt", "小票", accent_c, soft_c),
        ]
        for i, (glyph, word, gloss, ac, soft) in enumerate(tiles):
            tx0 = sx0 + 32 + i * (tile_w + gap)
            draw_vocab_tile(
                draw,
                (tx0, ty0, tx0 + tile_w, ty0 + tile_h),
                glyph,
                word,
                gloss,
                ac,
                soft,
                text,
                muted,
            )
        # decorative stars
        star(draw, sx0 + 80, sy0 + 420, 8, accent_b)
        star(draw, sx1 - 90, sy0 + 140, 7, accent)
        star(draw, sx0 + 420, sy1 - 80, 6, accent_c)
        # coach line
        rr(draw, (sx0 + 32, sy1 - 120, sx1 - 32, sy1 - 36), 16, soft_a if dark else soft_a)
        txt(
            draw,
            ((sx0 + sx1) // 2, sy1 - 78),
            "先认这三个词，再跟老师点一杯拿铁。",
            font(18, True),
            text,
            anchor="mm",
        )
    else:
        # shadow / speak stage
        txt(draw, ((sx0 + sx1) // 2, sy0 + 120), "跟读这一句", font(18, True), muted, anchor="mm")
        rr(draw, (sx0 + 48, sy0 + 160, sx1 - 48, sy0 + 320), 24, demo_bg, demo_fg, 2)
        txt(
            draw,
            ((sx0 + sx1) // 2, sy0 + 230),
            "I'd like to order a latte, please.",
            font(32, True),
            text,
            anchor="mm",
        )
        txt(
            draw,
            ((sx0 + sx1) // 2, sy0 + 280),
            "我想点一杯拿铁。",
            font(16),
            muted,
            anchor="mm",
        )
        # hold to speak CTA
        rr(draw, (sx0 + 280, sy0 + 380, sx1 - 280, sy0 + 460), 28, "#F26D5B" if dark else "#0D9488")
        txt(
            draw,
            ((sx0 + sx1) // 2, sy0 + 420),
            "按住说话 · 跟读评分",
            font(18, True),
            "#FFFFFF",
            anchor="mm",
        )
        txt(
            draw,
            ((sx0 + sx1) // 2, sy1 - 70),
            "右下出镜即可 · 说完松手",
            font(14),
            muted,
            anchor="mm",
        )

    # right videos
    vx0, vx1 = 948, 1256
    teacher = (vx0, 56, vx1, 360)
    student = (vx0, 376, vx1, 680)
    draw_person(
        draw,
        teacher,
        hair="#2A1A14",
        skin="#E8B890",
        shirt="#4A6FA5",
        label="老师 · 小爱",
        label_fill="#FFFFFF" if dark else "#1A3A4A",
        label_bg="#00000099" if dark else "#FFFFFFCC",
    )
    draw_person(
        draw,
        student,
        hair="#3A2818",
        skin="#F0C8A0",
        shirt="#3D8B6E",
        label="我 · 出镜",
        label_fill="#FFFFFF" if dark else "#1A3A4A",
        label_bg="#00000099" if dark else "#FFFFFFCC",
    )

    # bottom controls
    draw_controls(draw, W // 2, 740, pill=pill, blue=blue, red=red, icon=icon)

    # corner note
    txt(draw, (W - 24, H - 18), "确认后再改 Flutter", font(11), muted, anchor="rm")
    return img


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    frames = [
        ("01_session_dark.png", True, "vocab"),
        ("02_session_light.png", False, "vocab"),
        ("03_shadow_dark.png", True, "shadow"),
    ]
    written = []
    for name, dark, mode in frames:
        path = EXPORT / name
        render_session(dark=dark, mode=mode).save(path, "PNG")
        written.append(str(path.resolve()))

    readme = EXPORT / "README.md"
    readme.write_text(
        """# AI私教课堂 · 舞台布局（待确认）

参考 Ages 4-6 课堂截图：**左大舞台 + 右双视频 + 底控制条**。

| # | 文件 | 说明 |
|---|------|------|
| 1 | `01_session_dark.png` | 暗色（dark-first tokens）讲解态 |
| 2 | `02_session_light.png` | 浅色课堂氛围（对照参考图） |
| 3 | `03_shadow_dark.png` | 暗色跟读态 |

源：`apps/mobile/design/ai_tutor_classroom_stage.pen`  
渲染：`ai_tutor_classroom_stage_render.py`

**请确认图片后再改 Flutter 课堂页。**
""",
        encoding="utf-8",
    )
    # keep .pen in sync note
    if PEN_PATH.is_file():
        meta = json.loads(PEN_PATH.read_text(encoding="utf-8"))
        assert meta.get("version")
    print("\n".join(written))


if __name__ == "__main__":
    main()

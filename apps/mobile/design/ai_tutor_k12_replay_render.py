#!/usr/bin/env python3
"""AI私教 · 少儿英语外教直播回放 — K12 soft sky-blue education vibe（设计确认稿）

BRIEF（竖屏主布局 · 结构不变）:
  顶栏 · 大视频(+右下圆 PiP) · 回放控制条 · 功能按钮组 · 课件/词汇/笔记 tabs

ATMOSPHERE（靠近 Ages 4-6 English 参考）:
  柔和天蓝氛围底 · 可选软星星 · 白圆角课件卡 · 友好填充插画词块 · 轻浮控件感
  不切换为「左课件 + 双竖视频」课堂布局。

Pencil MCP 不可用时，本脚本为高保真 PNG 导出源；.pen 记录帧清单与组件映射。
"""
from __future__ import annotations

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "ai_tutor_k12_replay.pen"
EXPORT = ROOT / "exports" / "ai-tutor-k12-replay"

# Portrait phone
W, H = 390, 844
# Tablet landscape sketch
TW, TH = 1024, 680

# —— Soft sky-blue K12 tokens (PRIMARY · Ages 4-6 vibe) ——
BG = "#B8E0F0"  # soft sky ambient
BG_WASH = "#C9EAF6"
CARD = "#FFFFFF"
SOFT = "#EAF6FC"
SOFT2 = "#D4ECF7"
BORDER = "#C5DDEA"
TEXT = "#1F4A6A"  # friendly deep blue
MUTED = "#6E93A8"
ACCENT = "#5BA8D4"  # low-sat sky blue
ACCENT_DK = "#3E8FBE"
ACCENT_SOFT = "#DFF1FA"
VIDEO = "#3A6B86"
VIDEO_DEEP = "#2C5570"
PIP_RING = "#FFFFFF"
CHIP = "#F4FAFD"
GREEN = "#5CB88A"
GREEN_SOFT = "#E5F7EE"
AMBER = "#E8B45A"
AMBER_SOFT = "#FFF6E4"
CORAL = "#E07A6A"
CORAL_SOFT = "#FCECEA"
STAR_Y = "#F5E39A"
STAR_B = "#7EB8D8"
ILLUST_CREAM = "#FFF8EE"

# Dark optional
D_BG = "#1A1C20"
D_CARD = "#22252E"
D_SOFT = "#2A2E38"
D_BORDER = "#343845"
D_TEXT = "#F3F4F6"
D_MUTED = "#9AA0AE"
D_ACCENT = "#4DBAF0"
D_VIDEO = "#0E141A"


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    if len(h) == 8:
        h = h[:6]
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def hex_rgba(h: str, a: int = 255) -> tuple[int, int, int, int]:
    r, g, b = hex_rgb(h)
    return (r, g, b, a)


def font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    candidates = (
        "/System/Library/Fonts/STHeiti Medium.ttc" if bold else "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
        "C:/Windows/Fonts/msyhbd.ttc" if bold else "C:/Windows/Fonts/msyh.ttc",
        "C:/Windows/Fonts/segoeuib.ttf" if bold else "C:/Windows/Fonts/segoeui.ttf",
    )
    for path in candidates:
        try:
            return ImageFont.truetype(path, size, index=0)
        except OSError:
            continue
    return ImageFont.load_default()


def rr(draw: ImageDraw.ImageDraw, box, r, fill, outline=None, width=1):
    fill_c = hex_rgb(fill) if isinstance(fill, str) else fill
    out_c = hex_rgb(outline) if outline else None
    draw.rounded_rectangle(box, radius=r, fill=fill_c, outline=out_c, width=width)


def tx(draw, xy, s, f, fill, anchor=None):
    draw.text(xy, s, font=f, fill=hex_rgb(fill) if isinstance(fill, str) else fill, anchor=anchor)


def soft_shadow(base: Image.Image, box, radius=16, blur=8, alpha=40) -> Image.Image:
    """Composite a soft drop shadow under a rounded rect region."""
    x0, y0, x1, y1 = [int(v) for v in box]
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((x0 + 2, y0 + 4, x1 + 2, y1 + 6), radius=radius, fill=(30, 70, 100, alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    out = base.convert("RGBA")
    out = Image.alpha_composite(out, layer)
    return out


def draw_star(draw, cx, cy, r=5, fill=STAR_Y, points=5):
    """Soft filled star (decorative ambient)."""
    coords = []
    for i in range(points * 2):
        ang = -math.pi / 2 + i * math.pi / points
        rad = r if i % 2 == 0 else r * 0.42
        coords.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    draw.polygon(coords, fill=hex_rgb(fill))


def paint_ambient(img: Image.Image, *, light: bool = True) -> Image.Image:
    """Sky wash + soft stars for Ages 4-6 ambient feel."""
    if not light:
        return img
    base = img.convert("RGBA")
    wash = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wash)
    # soft vertical gradient wash (lighter top)
    for y in range(H):
        t = y / H
        a = int(28 * (1 - t) + 8 * t)
        wd.line([(0, y), (W, y)], fill=(255, 255, 255, a))
    stars = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(stars)
    placements = [
        (28, 96, 6, STAR_Y),
        (62, 148, 4, STAR_B),
        (340, 110, 7, STAR_Y),
        (368, 168, 4, STAR_B),
        (18, 420, 5, STAR_B),
        (372, 480, 6, STAR_Y),
        (30, 620, 4, STAR_Y),
        (350, 700, 5, STAR_B),
        (80, 780, 4, STAR_Y),
        (300, 760, 5, STAR_B),
        (200, 400, 3, STAR_Y),
        (310, 330, 4, STAR_B),
    ]
    for cx, cy, r, col in placements:
        draw_star(sd, cx, cy, r=r, fill=col)
    # tiny sparkles (dots)
    for cx, cy, col in [(48, 200, STAR_Y), (330, 450, STAR_B), (100, 520, STAR_Y)]:
        sd.ellipse((cx - 1, cy - 1, cx + 2, cy + 2), fill=hex_rgb(col))
    stars = stars.filter(ImageFilter.GaussianBlur(0.4))
    out = Image.alpha_composite(base, wash)
    out = Image.alpha_composite(out, stars)
    return out.convert("RGB")


def phone_canvas(bg: str = BG) -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGB", (W, H), hex_rgb(bg))
    img = paint_ambient(img, light=True)
    return img, ImageDraw.Draw(img)


def status_bar(draw, *, light: bool = True):
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    tx(draw, (20, 22), "9:41", font(14, True), text, anchor="lm")
    tx(draw, (W - 20, 22), "■■■  LTE", font(10), muted, anchor="rm")


def home_indicator(draw, y: int = H - 12, *, light: bool = True):
    c = "#A8C8D8" if light else "#4A4E58"
    rr(draw, (W // 2 - 54, y - 3, W // 2 + 54, y + 3), 3, c)


def draw_person_bust(draw, box, *, hair, skin, shirt, light_bg=True):
    """Softer bust for video / PiP placeholders."""
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    if light_bg:
        rr(draw, box, 0, "#4A7A96")
        # soft window glow
        draw.ellipse(
            (x0 + bw * 0.15, y0 + bh * 0.08, x0 + bw * 0.55, y0 + bh * 0.42),
            fill=hex_rgb("#6A9AB4"),
        )
    else:
        rr(draw, box, 0, "#243040")
    hx = x0 + bw // 2
    hy = y0 + int(bh * 0.42)
    hr = int(min(bw, bh) * 0.18)
    draw.ellipse((hx - hr - 3, hy - hr - 6, hx + hr + 3, hy - 2), fill=hex_rgb(hair))
    draw.ellipse((hx - hr, hy - hr, hx + hr, hy + hr), fill=hex_rgb(skin))
    draw.ellipse(
        (hx - int(hr * 1.55), hy + hr // 2, hx + int(hr * 1.55), y1 + 8),
        fill=hex_rgb(shirt),
    )


def draw_loading_ring(draw, cx, cy, r=14, color="#FFFFFF"):
    bbox = (cx - r, cy - r, cx + r, cy + r)
    draw.ellipse(bbox, outline=(255, 255, 255, 90) if False else hex_rgb("#FFFFFF66"), width=3)
    for i in range(8):
        a0 = -math.pi / 2 + i * 0.22
        a1 = a0 + 0.18
        draw.arc(bbox, start=math.degrees(a0), end=math.degrees(a1), fill=hex_rgb(color), width=3)


def top_bar(draw, title: str, duration: str, *, light: bool = True, hidden: bool = False):
    if hidden:
        return
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    tx(draw, (16, 58), "‹", font(24, True), text, anchor="lm")
    tx(draw, (W // 2, 50), title, font(14, True), text, anchor="mm")
    tx(draw, (W // 2, 68), duration, font(11), muted, anchor="mm")
    tx(draw, (W - 18, 58), "···", font(16, True), muted, anchor="rm")


def video_stage(
    draw,
    y0: int,
    y1: int,
    *,
    light: bool = True,
    show_pip: bool = True,
    show_loading: bool = True,
    dim: bool = False,
    img: Image.Image | None = None,
):
    """Softer video chrome: inset rounded stage on sky canvas."""
    # outer soft inset card feel
    inset = 10
    box = (inset, y0, W - inset, y1)
    if img is not None and light:
        # draw shadow via temporary composite on caller — here just fill
        pass
    bg = VIDEO if light else D_VIDEO
    rr(draw, box, 18, bg)
    # inner bust clipped-ish to rounded area
    draw_person_bust(
        draw,
        (inset + 2, y0 + 2, W - inset - 2, y1 - 2),
        hair="#2A1A14",
        skin="#E8B890",
        shirt="#E8C15A",  # warmer yellow shirt like reference teacher
        light_bg=True,
    )
    # re-round mask edge: soft border ring
    draw.rounded_rectangle(box, radius=18, outline=hex_rgb("#FFFFFF55"), width=2)

    # teacher label — softer pill
    rr(draw, (inset + 12, y0 + 12, inset + 100, y0 + 34), 12, "#1F4A6AAA")
    tx(draw, (inset + 56, y0 + 23), "外教 · Emma", font(10, True), "#FFFFFF", anchor="mm")

    if show_loading:
        draw_loading_ring(draw, W // 2, (y0 + y1) // 2 - 8, r=16, color="#FFFFFF")
        tx(draw, (W // 2, (y0 + y1) // 2 + 22), "加载中", font(11), "#FFFFFFCC", anchor="mm")

    if show_pip:
        pr = 36
        cx, cy = W - inset - 28 - pr, y1 - 28 - pr
        # soft white ring
        draw.ellipse((cx - pr - 4, cy - pr - 4, cx + pr + 4, cy + pr + 4), fill=hex_rgb(PIP_RING))
        draw.ellipse((cx - pr, cy - pr, cx + pr, cy + pr), fill=hex_rgb("#6BB8D8"))
        draw.ellipse((cx - 18, cy - 22, cx + 18, cy + 14), fill=hex_rgb("#F0C8A0"))
        draw.ellipse((cx - 20, cy - 28, cx + 20, cy - 10), fill=hex_rgb("#3A2818"))
        draw.ellipse((cx - 28, cy + 8, cx + 28, cy + pr + 4), fill=hex_rgb("#7EC8E0"))
        tx(draw, (cx, cy + pr + 12), "我", font(9, True), "#FFFFFFCC", anchor="mm")

    if dim:
        pass


def control_bar(draw, y: int, *, light: bool = True, visible: bool = True):
    if not visible:
        return y
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    accent = ACCENT if light else D_ACCENT
    soft = SOFT if light else D_SOFT
    border = BORDER if light else D_BORDER

    # progress — softer track
    rr(draw, (16, y + 8, W - 16, y + 12), 3, soft)
    rr(draw, (16, y + 8, 148, y + 12), 3, accent)
    draw.ellipse((140, y + 3, 156, y + 19), fill=hex_rgb(accent))
    draw.ellipse((143, y + 6, 153, y + 16), fill=hex_rgb("#FFFFFF"))
    tx(draw, (16, y + 28), "12:36", font(10), muted, anchor="lm")
    tx(draw, (W - 16, y + 28), "28:00", font(10), muted, anchor="rm")

    # transport — floating light pills
    ty = y + 48
    draw.ellipse((W // 2 - 22, ty - 4, W // 2 + 22, ty + 40), fill=hex_rgb(accent))
    tx(draw, (W // 2 + 1, ty + 18), "❚❚", font(12, True), "#FFFFFF", anchor="mm")

    rr(draw, (24, ty + 4, 72, ty + 32), 14, CARD, border)
    draw.polygon([(36, ty + 14), (44, ty + 14), (52, ty + 8), (52, ty + 28), (44, ty + 22), (36, ty + 22)], fill=hex_rgb(text))
    draw.arc((50, ty + 10, 62, ty + 26), 300, 60, fill=hex_rgb(text), width=2)

    rr(draw, (W - 132, ty + 4, W - 76, ty + 32), 14, CARD, border)
    tx(draw, (W - 104, ty + 18), "1.0x", font(11, True), text, anchor="mm")

    rr(draw, (W - 68, ty + 4, W - 20, ty + 32), 14, CARD, border)
    fx, fy = W - 44, ty + 18
    for dx, dy in [(-8, -6), (8, -6), (-8, 6), (8, 6)]:
        draw.line((fx + dx, fy + dy, fx + dx // 2, fy + dy), fill=hex_rgb(text), width=2)
        draw.line((fx + dx, fy + dy, fx + dx, fy + dy // 2), fill=hex_rgb(text), width=2)

    return y + 92


def _icon_mic(draw, cx, cy, color):
    draw.rounded_rectangle((cx - 5, cy - 10, cx + 5, cy + 2), radius=5, fill=hex_rgb(color))
    draw.arc((cx - 9, cy - 4, cx + 9, cy + 10), 0, 180, fill=hex_rgb(color), width=2)
    draw.line((cx, cy + 10, cx, cy + 14), fill=hex_rgb(color), width=2)
    draw.line((cx - 6, cy + 14, cx + 6, cy + 14), fill=hex_rgb(color), width=2)


def _icon_hand(draw, cx, cy, color):
    draw.ellipse((cx - 7, cy - 9, cx + 7, cy + 5), outline=hex_rgb(color), width=2)
    draw.line((cx, cy + 5, cx, cy + 12), fill=hex_rgb(color), width=2)


def _icon_quiz(draw, cx, cy, color):
    draw.rounded_rectangle((cx - 9, cy - 10, cx + 9, cy + 10), radius=3, outline=hex_rgb(color), width=2)
    draw.line((cx - 5, cy - 3, cx + 5, cy - 3), fill=hex_rgb(color), width=2)
    draw.line((cx - 5, cy + 2, cx + 3, cy + 2), fill=hex_rgb(color), width=2)


def _icon_chat(draw, cx, cy, color):
    draw.rounded_rectangle((cx - 10, cy - 8, cx + 10, cy + 6), radius=4, outline=hex_rgb(color), width=2)
    draw.polygon([(cx - 2, cy + 6), (cx - 8, cy + 12), (cx + 4, cy + 6)], outline=hex_rgb(color))


def _icon_book(draw, cx, cy, color):
    draw.rounded_rectangle((cx - 9, cy - 10, cx + 9, cy + 10), radius=2, outline=hex_rgb(color), width=2)
    draw.line((cx, cy - 10, cx, cy + 10), fill=hex_rgb(color), width=2)


def _icon_note(draw, cx, cy, color):
    draw.rounded_rectangle((cx - 8, cy - 10, cx + 8, cy + 10), radius=2, outline=hex_rgb(color), width=2)
    draw.line((cx - 4, cy - 3, cx + 4, cy - 3), fill=hex_rgb(color), width=2)
    draw.line((cx - 4, cy + 2, cx + 4, cy + 2), fill=hex_rgb(color), width=2)
    draw.line((cx - 4, cy + 7, cx + 1, cy + 7), fill=hex_rgb(color), width=2)


def action_row(draw, y: int, *, light: bool = True, visible: bool = True):
    """Gentler floating circular chips (Ages 4-6 control feel)."""
    if not visible:
        return y
    muted = MUTED if light else D_MUTED
    accent = ACCENT if light else D_ACCENT
    ink = TEXT if light else D_TEXT

    items = [
        (_icon_mic, "麦克风", True),
        (_icon_hand, "举手", False),
        (_icon_quiz, "答题卡", False),
        (_icon_chat, "聊天", False),
        (_icon_book, "生词本", True),
        (_icon_note, "笔记", False),
    ]
    gap = W / len(items)
    for i, (icon_fn, lab, hi) in enumerate(items):
        cx = int(gap * i + gap / 2)
        if hi:
            # soft filled circle like reference mic button (sky blue float)
            draw.ellipse((cx - 21, y - 1, cx + 21, y + 41), fill=hex_rgb("#9AD0EA"))
            draw.ellipse((cx - 20, y, cx + 20, y + 40), fill=hex_rgb(accent))
            icon_fn(draw, cx, y + 20, "#FFFFFF")
        else:
            draw.ellipse((cx - 20, y, cx + 20, y + 40), fill=hex_rgb("#FFFFFF"))
            draw.ellipse((cx - 20, y, cx + 20, y + 40), outline=hex_rgb("#B5D6E8"), width=1)
            icon_fn(draw, cx, y + 20, accent)
        tx(draw, (cx, y + 52), lab, font(9), muted, anchor="mm")
    return y + 68


def tab_bar(draw, y: int, active: str, *, light: bool = True):
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    accent = ACCENT if light else D_ACCENT
    border = BORDER if light else D_BORDER
    card = CARD if light else D_CARD

    rr(draw, (12, y, W - 12, y + 40), 14, card, border)
    tabs = [("courseware", "课件"), ("vocab", "词汇卡片"), ("notes", "课堂笔记")]
    tw = (W - 24) // 3
    for i, (key, lab) in enumerate(tabs):
        cx = 12 + tw * i + tw // 2
        on = key == active
        tx(draw, (cx, y + 16), lab, font(13, True if on else False), accent if on else muted, anchor="mm")
        if on:
            rr(draw, (cx - 22, y + 30, cx + 22, y + 34), 2, accent)
    return y + 48


# —— Friendly filled illustrations (Cat/Dog/Apple style, cafe theme) ——

def _illust_coffee(draw, cx, cy):
    # cup body
    draw.ellipse((cx - 18, cy - 4, cx + 18, cy + 22), fill=hex_rgb("#F2E6D8"))
    draw.rounded_rectangle((cx - 16, cy - 8, cx + 16, cy + 16), radius=4, fill=hex_rgb("#FFF5EA"))
    draw.ellipse((cx - 14, cy - 12, cx + 14, cy - 2), fill=hex_rgb("#C48A5A"))
    # handle
    draw.arc((cx + 12, cy - 4, cx + 26, cy + 14), 270, 90, fill=hex_rgb("#E8C9A8"), width=3)
    # steam
    draw.arc((cx - 8, cy - 24, cx - 2, cy - 10), 200, 340, fill=hex_rgb("#A8C8D8"), width=2)
    draw.arc((cx + 2, cy - 26, cx + 8, cy - 12), 200, 340, fill=hex_rgb("#A8C8D8"), width=2)


def _illust_milk(draw, cx, cy):
    # bottle
    draw.polygon(
        [(cx - 12, cy - 6), (cx - 8, cy - 18), (cx + 8, cy - 18), (cx + 12, cy - 6), (cx + 14, cy + 18), (cx - 14, cy + 18)],
        fill=hex_rgb("#F5FBFF"),
    )
    draw.polygon(
        [(cx - 12, cy - 6), (cx - 8, cy - 18), (cx + 8, cy - 18), (cx + 12, cy - 6), (cx + 14, cy + 18), (cx - 14, cy + 18)],
        outline=hex_rgb("#B8D4E4"),
    )
    # milk fill
    draw.rounded_rectangle((cx - 10, cy + 2, cx + 10, cy + 16), radius=3, fill=hex_rgb("#FFFDF8"))
    # cap
    rr(draw, (cx - 7, cy - 22, cx + 7, cy - 14), 3, "#7EB8D8")
    # cute spot
    draw.ellipse((cx - 4, cy + 6, cx + 2, cy + 12), fill=hex_rgb("#DCEAF5"))


def _illust_apple(draw, cx, cy):
    # friendly apple (Ages 4-6 reference style) for cafe fruit add-on
    draw.ellipse((cx - 16, cy - 10, cx + 16, cy + 18), fill=hex_rgb("#E85D5D"))
    draw.ellipse((cx - 10, cy - 12, cx + 4, cy + 2), fill=hex_rgb("#F07878"))
    # leaf
    draw.ellipse((cx + 2, cy - 20, cx + 14, cy - 10), fill=hex_rgb("#6DBF7A"))
    # stem
    draw.line((cx, cy - 12, cx + 2, cy - 20), fill=hex_rgb("#8B5A3C"), width=2)
    # highlight
    draw.ellipse((cx - 10, cy - 4, cx - 4, cy + 4), fill=hex_rgb("#FFB0B0"))


def courseware_panel(draw, y: int, *, light: bool = True, highlight_word: bool = True):
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    accent = ACCENT if light else D_ACCENT
    soft = SOFT if light else D_SOFT
    border = BORDER if light else D_BORDER
    card = CARD if light else D_CARD

    rr(draw, (12, y, W - 12, H - 28), 20, card, border)
    # header badge + title (Ages 4-6 star badge vibe)
    draw.rounded_rectangle((24, y + 14, 44, y + 34), radius=8, fill=hex_rgb(ACCENT_SOFT))
    draw_star(draw, 34, y + 24, r=6, fill=AMBER)
    tx(draw, (52, y + 24), "互动课件 · Unit 3 Cafe", font(13, True), text, anchor="lm")
    tx(draw, (W - 28, y + 24), "可点词", font(10), accent, anchor="rm")

    # slide card — cream-ish soft panel
    rr(draw, (28, y + 44, W - 28, y + 200), 16, ILLUST_CREAM if light else soft, border)
    tx(draw, (W // 2, y + 72), "I'd like a latte, please.", font(16, True), text, anchor="mm")
    tx(draw, (W // 2, y + 96), "我想要一杯拿铁。", font(12), muted, anchor="mm")

    words = [("I'd", False), ("like", False), ("a", False), ("latte", True), (",", False), ("please", False)]
    x = 40
    wy = y + 124
    for w, hi in words:
        fw = max(28, len(w) * 9 + 12)
        if hi and highlight_word:
            rr(draw, (x, wy, x + fw, wy + 28), 10, ACCENT_SOFT if light else "#1C2A3A", accent)
            tx(draw, (x + fw // 2, wy + 14), w, font(12, True), accent, anchor="mm")
        else:
            tx(draw, (x + fw // 2, wy + 14), w, font(12), text, anchor="mm")
        x += fw + 4

    rr(draw, (28, y + 168, W - 28, y + 190), 10, GREEN_SOFT if light else "#1E3A28")
    tx(draw, (W // 2, y + 179), "点亮单词 → 弹出单词卡 · 联动爱快英语词库", font(10), GREEN if light else "#8EE6A0", anchor="mm")

    # illustration-friendly vocab tiles (filled, not wireframe)
    tiles = [
        ("Coffee", _illust_coffee),
        ("Milk", _illust_milk),
        ("Apple", _illust_apple),
    ]
    for i, (lab, illust) in enumerate(tiles):
        x0 = 28 + i * 110
        rr(draw, (x0, y + 208, x0 + 100, y + 300), 16, CHIP if light else D_SOFT, border)
        # soft inner wash
        rr(draw, (x0 + 6, y + 214, x0 + 94, y + 268), 12, "#FFFFFF" if light else D_SOFT)
        illust(draw, x0 + 50, y + 242)
        tx(draw, (x0 + 50, y + 284), lab, font(12, True), text, anchor="mm")


def vocab_panel(draw, y: int, *, light: bool = True):
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    accent = ACCENT if light else D_ACCENT
    soft = SOFT if light else D_SOFT
    border = BORDER if light else D_BORDER
    card = CARD if light else D_CARD

    rr(draw, (12, y, W - 12, H - 28), 20, card, border)
    draw.rounded_rectangle((24, y + 12, 44, y + 32), radius=8, fill=hex_rgb(ACCENT_SOFT))
    draw_star(draw, 34, y + 22, r=6, fill=AMBER)
    tx(draw, (52, y + 22), "本节课生词 · 6", font(13, True), text, anchor="lm")
    tx(draw, (W - 28, y + 22), "加入背词", font(11, True), accent, anchor="rm")

    rows = [
        ("latte", "/ˈlɑːteɪ/", "拿铁咖啡", True),
        ("order", "/ˈɔːrdər/", "点单；订单", False),
        ("receipt", "/rɪˈsiːt/", "收据；小票", False),
        ("please", "/pliːz/", "请", True),
        ("menu", "/ˈmenjuː/", "菜单", False),
        ("apple", "/ˈæpl/", "苹果", False),
    ]
    yy = y + 48
    for word, ipa, gloss, added in rows:
        rr(draw, (24, yy, W - 24, yy + 52), 14, soft, border)
        # mini color blob left
        draw.ellipse((34, yy + 16, 50, yy + 32), fill=hex_rgb(ACCENT_SOFT if not added else GREEN_SOFT))
        tx(draw, (60, yy + 16), word, font(15, True), text, anchor="lm")
        tx(draw, (60, yy + 36), f"{ipa}  ·  {gloss}", font(11), muted, anchor="lm")
        if added:
            rr(draw, (W - 108, yy + 14, W - 40, yy + 38), 12, GREEN_SOFT if light else "#1E3A28")
            tx(draw, (W - 74, yy + 26), "已加入", font(10, True), GREEN if light else "#8EE6A0", anchor="mm")
        else:
            rr(draw, (W - 108, yy + 14, W - 40, yy + 38), 12, CARD if light else "#1C2A3A", accent)
            tx(draw, (W - 74, yy + 26), "+ 背词", font(10, True), accent, anchor="mm")
        yy += 58


def notes_panel(draw, y: int, *, light: bool = True):
    text = TEXT if light else D_TEXT
    muted = MUTED if light else D_MUTED
    accent = ACCENT if light else D_ACCENT
    soft = SOFT if light else D_SOFT
    border = BORDER if light else D_BORDER
    card = CARD if light else D_CARD

    rr(draw, (12, y, W - 12, H - 28), 20, card, border)
    draw.rounded_rectangle((24, y + 12, 44, y + 32), radius=8, fill=hex_rgb(ACCENT_SOFT))
    draw_star(draw, 34, y + 22, r=6, fill=AMBER)
    tx(draw, (52, y + 22), "课堂笔记", font(13, True), text, anchor="lm")
    tx(draw, (W - 28, y + 22), "只读浏览", font(10), muted, anchor="rm")

    notes = [
        ("12:08", "点单句型：I'd like a …, please."),
        ("15:40", "latte = espresso + steamed milk"),
        ("18:22", "礼貌用语：please / thank you"),
        ("22:10", "跟读：I'd like a latte, please."),
    ]
    yy = y + 48
    for t, body in notes:
        rr(draw, (24, yy, W - 24, yy + 60), 14, soft, border)
        rr(draw, (36, yy + 12, 88, yy + 32), 10, ACCENT_SOFT if light else "#1C2A3A")
        tx(draw, (62, yy + 22), t, font(10, True), accent, anchor="mm")
        tx(draw, (36, yy + 44), body, font(12), text, anchor="lm")
        yy += 70


def frame_01_courseware_controls():
    """Portrait: controls visible + 课件 tab."""
    img, d = phone_canvas()
    status_bar(d)
    top_bar(d, "咖啡店点单 · 直播回放", "28 分钟")
    video_stage(d, 84, 300, show_loading=True, show_pip=True)
    y = control_bar(d, 308, visible=True)
    y = action_row(d, y + 4, visible=True)
    y = tab_bar(d, y + 4, "courseware")
    courseware_panel(d, y + 4)
    home_indicator(d)
    return img


def frame_02_controls_hidden():
    """Portrait: 3s idle — chrome auto-hidden; video + tabs remain."""
    img, d = phone_canvas()
    status_bar(d)
    video_stage(d, 44, 320, show_loading=False, show_pip=True)
    rr(d, (W // 2 - 70, 290, W // 2 + 70, 312), 12, "#1F4A6A88")
    tx(d, (W // 2, 301), "轻触显示控件", font(10), "#FFFFFF", anchor="mm")
    y = 328
    y = tab_bar(d, y, "courseware")
    courseware_panel(d, y + 4, highlight_word=True)
    home_indicator(d)
    return img


def frame_03_vocab():
    img, d = phone_canvas()
    status_bar(d)
    top_bar(d, "咖啡店点单 · 直播回放", "28 分钟")
    video_stage(d, 84, 270, show_loading=False, show_pip=True)
    y = control_bar(d, 278, visible=True)
    y = action_row(d, y + 2, visible=True)
    y = tab_bar(d, y + 2, "vocab")
    vocab_panel(d, y + 4)
    home_indicator(d)
    return img


def frame_04_notes():
    img, d = phone_canvas()
    status_bar(d)
    top_bar(d, "咖啡店点单 · 直播回放", "28 分钟")
    video_stage(d, 84, 270, show_loading=False, show_pip=True)
    y = control_bar(d, 278, visible=True)
    y = action_row(d, y + 2, visible=True)
    y = tab_bar(d, y + 2, "notes")
    notes_panel(d, y + 4)
    home_indicator(d)
    return img


def frame_05_word_popup():
    """课件上点词 → 单词卡弹层."""
    img = frame_01_courseware_controls()
    overlay = Image.new("RGBA", (W, H), (31, 74, 106, 110))
    base = img.convert("RGBA")
    base = Image.alpha_composite(base, overlay)
    d = ImageDraw.Draw(base)

    text, muted, accent, border, card = TEXT, MUTED, ACCENT, BORDER, CARD
    cx0, cy0, cx1, cy1 = 32, 190, W - 32, 560
    # soft shadow under popup
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle((cx0 + 4, cy0 + 8, cx1 + 4, cy1 + 10), radius=22, fill=(20, 50, 80, 50))
    shadow = shadow.filter(ImageFilter.GaussianBlur(10))
    base = Image.alpha_composite(base, shadow)
    d = ImageDraw.Draw(base)

    rr(d, (cx0, cy0, cx1, cy1), 22, card, border, 2)
    # star badge
    rr(d, (W // 2 - 14, cy0 + 16, W // 2 + 14, cy0 + 44), 10, ACCENT_SOFT)
    draw_star(d, W // 2, cy0 + 30, r=8, fill=AMBER)

    tx(d, (cx1 - 20, cy0 + 28), "✕", font(14), muted, anchor="mm")
    tx(d, (W // 2, cy0 + 58), "单词卡 · 爱快英语", font(12, True), muted, anchor="mm")
    tx(d, (W // 2, cy0 + 100), "latte", font(32, True), text, anchor="mm")
    tx(d, (W // 2, cy0 + 136), "/ˈlɑːteɪ/", font(15), accent, anchor="mm")
    tx(d, (W // 2, cy0 + 168), "n. 拿铁咖啡", font(16), text, anchor="mm")

    # mini coffee illust
    _illust_coffee(d, W // 2, cy0 + 210)

    rr(d, (cx0 + 24, cy0 + 248, cx1 - 24, cy0 + 300), 14, SOFT, border)
    tx(d, (W // 2, cy0 + 266), "课堂例句", font(11, True), muted, anchor="mm")
    tx(d, (W // 2, cy0 + 286), "I'd like a latte, please.", font(14, True), text, anchor="mm")

    rr(d, (cx0 + 24, cy0 + 316, W // 2 - 8, cy0 + 358), 16, ACCENT_SOFT, accent)
    tx(d, ((cx0 + 24 + W // 2 - 8) // 2, cy0 + 337), "加入背词", font(13, True), accent, anchor="mm")
    rr(d, (W // 2 + 8, cy0 + 316, cx1 - 24, cy0 + 358), 16, accent)
    tx(d, ((W // 2 + 8 + cx1 - 24) // 2, cy0 + 337), "打开词库", font(13, True), "#FFFFFF", anchor="mm")

    return base.convert("RGB")


def frame_06_tablet_landscape():
    """Adaptive reflow sketch: video left, tabs+content right — soft sky ambient."""
    img = Image.new("RGB", (TW, TH), hex_rgb(BG))
    # ambient wash + stars
    wash = Image.new("RGBA", (TW, TH), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wash)
    for y in range(TH):
        t = y / TH
        a = int(24 * (1 - t) + 6 * t)
        wd.line([(0, y), (TW, y)], fill=(255, 255, 255, a))
    stars = Image.new("RGBA", (TW, TH), (0, 0, 0, 0))
    sd = ImageDraw.Draw(stars)
    for cx, cy, r, col in [
        (40, 80, 5, STAR_Y),
        (120, 640, 4, STAR_B),
        (980, 90, 5, STAR_Y),
        (900, 600, 4, STAR_B),
        (500, 40, 3, STAR_B),
    ]:
        draw_star(sd, cx, cy, r=r, fill=col)
    img = Image.alpha_composite(img.convert("RGBA"), wash)
    img = Image.alpha_composite(img, stars).convert("RGB")
    d = ImageDraw.Draw(img)

    rr(d, (0, 0, TW, 52), 0, CARD)
    d.line((0, 52, TW, 52), fill=hex_rgb(BORDER), width=1)
    tx(d, (20, 26), "‹", font(22, True), TEXT, anchor="lm")
    tx(d, (48, 20), "咖啡店点单 · 直播回放", font(15, True), TEXT, anchor="lm")
    tx(d, (48, 38), "28 分钟 · 外教 Emma", font(11), MUTED, anchor="lm")
    tx(d, (TW - 24, 26), "···", font(16, True), MUTED, anchor="rm")
    rr(d, (TW - 160, 14, TW - 56, 38), 12, SOFT, BORDER)
    tx(d, (TW - 108, 26), "平板横屏", font(11, True), ACCENT, anchor="mm")

    vx1 = int(TW * 0.58)
    rr(d, (16, 68, vx1 - 8, TH - 16), 20, CARD, BORDER)
    video_box = (28, 80, vx1 - 20, TH - 140)
    rr(d, video_box, 16, VIDEO)
    draw_person_bust(
        d,
        video_box,
        hair="#2A1A14",
        skin="#E8B890",
        shirt="#E8C15A",
    )
    pr = 40
    cx, cy = vx1 - 20 - pr - 16, TH - 140 - pr - 16
    d.ellipse((cx - pr - 3, cy - pr - 3, cx + pr + 3, cy + pr + 3), fill=hex_rgb("#FFFFFF"))
    d.ellipse((cx - pr, cy - pr, cx + pr, cy + pr), fill=hex_rgb("#6BB8D8"))
    d.ellipse((cx - 18, cy - 20, cx + 18, cy + 12), fill=hex_rgb("#F0C8A0"))

    cy0 = TH - 120
    rr(d, (36, cy0, vx1 - 28, cy0 + 4), 3, SOFT)
    rr(d, (36, cy0, 220, cy0 + 4), 3, ACCENT)
    tx(d, (36, cy0 + 18), "12:36 / 28:00", font(11), MUTED, anchor="lm")
    d.ellipse((vx1 // 2 - 18, cy0 + 28, vx1 // 2 + 18, cy0 + 64), fill=hex_rgb(ACCENT))
    tx(d, (vx1 // 2, cy0 + 46), "❚❚", font(11, True), "#FFFFFF", anchor="mm")
    tx(d, (vx1 - 120, cy0 + 46), "1.0x  ·  ⛶", font(12), TEXT, anchor="mm")

    rx0 = vx1 + 8
    labels = ["麦克风", "举手", "答题卡", "聊天", "生词本", "笔记"]
    x = rx0
    for i, lab in enumerate(labels):
        ww = 70
        if i == 0 or i == 4:
            rr(d, (x, 68, x + ww, 100), 18, ACCENT)
            tx(d, (x + ww // 2, 84), lab, font(10, True), "#FFFFFF", anchor="mm")
        else:
            rr(d, (x, 68, x + ww, 100), 18, CARD, BORDER)
            tx(d, (x + ww // 2, 84), lab, font(10, True), TEXT, anchor="mm")
        x += ww + 6

    rr(d, (rx0, 116, TW - 16, 156), 14, CARD, BORDER)
    for i, (lab, on) in enumerate([("课件", True), ("词汇卡片", False), ("课堂笔记", False)]):
        cx = rx0 + 40 + i * 110
        tx(d, (cx, 132), lab, font(13, True if on else False), ACCENT if on else MUTED, anchor="lm")
        if on:
            rr(d, (cx, 146, cx + 36, 150), 2, ACCENT)

    rr(d, (rx0, 168, TW - 16, TH - 16), 20, CARD, BORDER)
    draw_star(d, rx0 + 32, 190, r=7, fill=AMBER)
    tx(d, (rx0 + 48, 190), "互动课件 · Unit 3 Cafe", font(14, True), TEXT, anchor="lm")
    rr(d, (rx0 + 20, 210, TW - 36, 360), 16, ILLUST_CREAM, BORDER)
    tx(d, ((rx0 + TW - 16) // 2, 270), "I'd like a latte, please.", font(18, True), TEXT, anchor="mm")
    tx(d, ((rx0 + TW - 16) // 2, 300), "点亮 latte → 单词卡", font(12), ACCENT, anchor="mm")

    for i, (lab, illust) in enumerate([("Coffee", _illust_coffee), ("Milk", _illust_milk), ("Apple", _illust_apple)]):
        x0 = rx0 + 20 + i * 120
        rr(d, (x0, 380, x0 + 108, 490), 16, CHIP, BORDER)
        rr(d, (x0 + 8, 388, x0 + 100, 458), 12, "#FFFFFF")
        illust(d, x0 + 54, 420)
        tx(d, (x0 + 54, 472), lab, font(13, True), TEXT, anchor="mm")

    tx(d, (TW - 24, TH - 24), "自适应：左视频 / 右内容 · 组件统一", font(11), MUTED, anchor="rm")
    return img


def frame_07_dark_optional():
    """Optional dark variant of 01 for token check — not primary."""
    img = Image.new("RGB", (W, H), hex_rgb(D_BG))
    d = ImageDraw.Draw(img)
    status_bar(d, light=False)
    top_bar(d, "咖啡店点单 · 直播回放", "28 分钟", light=False)
    video_stage(d, 84, 300, light=False, show_loading=True, show_pip=True)
    y = control_bar(d, 308, light=False, visible=True)
    y = action_row(d, y + 4, light=False, visible=True)
    y = tab_bar(d, y + 4, "courseware", light=False)
    courseware_panel(d, y + 4, light=False)
    home_indicator(d, light=False)
    return img


def write_pen() -> None:
    frames = [
        ("01_courseware_controls", "01 竖屏 · 控件可见 + 课件", 0, 0, W, H, BG),
        ("02_controls_hidden", "02 竖屏 · 控件自动收起", 430, 0, W, H, BG),
        ("03_vocab_cards", "03 竖屏 · 词汇卡片", 860, 0, W, H, BG),
        ("04_notes", "04 竖屏 · 课堂笔记", 1290, 0, W, H, BG),
        ("05_word_popup", "05 竖屏 · 单词卡弹层", 1720, 0, W, H, BG),
        ("06_tablet_landscape", "06 平板横屏 · 自适应重排", 0, 900, TW, TH, BG),
        ("07_dark_optional", "07 暗色对照（可选）", 1100, 900, W, H, D_BG),
    ]
    children = []
    for fid, name, x, y, w, h, fill in frames:
        children.append(
            {
                "type": "frame",
                "id": fid,
                "name": name,
                "x": x,
                "y": y,
                "width": w,
                "height": h,
                "fill": fill,
                "clip": True,
                "layout": "none",
                "children": [
                    {
                        "type": "text",
                        "id": f"{fid}_label",
                        "x": 16,
                        "y": 12,
                        "content": name,
                        "fontFamily": "Inter",
                        "fontSize": 13,
                        "fontWeight": "700",
                        "fill": D_TEXT if fill == D_BG else TEXT,
                    },
                    {
                        "type": "text",
                        "id": f"{fid}_hint",
                        "x": 16,
                        "y": 36,
                        "content": f"PNG: exports/ai-tutor-k12-replay/{fid}.png · soft sky-blue · 以 PNG 确认为准",
                        "fontFamily": "Inter",
                        "fontSize": 10,
                        "fill": D_MUTED if fill == D_BG else MUTED,
                    },
                ],
            }
        )
    children.append(
        {
            "type": "frame",
            "id": "component_map",
            "name": "组件映射 · phone/tablet/web",
            "x": 1600,
            "y": 900,
            "width": 520,
            "height": 460,
            "fill": CARD,
            "cornerRadius": 16,
            "children": [
                {
                    "type": "text",
                    "id": "map_title",
                    "x": 20,
                    "y": 20,
                    "content": "组件映射（后续自适应）",
                    "fontFamily": "Inter",
                    "fontSize": 14,
                    "fontWeight": "700",
                    "fill": TEXT,
                },
                {
                    "type": "text",
                    "id": "map_body",
                    "x": 20,
                    "y": 52,
                    "content": (
                        "Atmosphere: soft sky-blue + stars (Ages 4-6)\n"
                        "Layout KEEP: portrait replay stack\n"
                        "  (NOT left-courseware + dual video)\n\n"
                        "TutorReplayTopBar\n"
                        "TutorReplayVideoStage (+ StudentPipCircle)\n"
                        "TutorReplayTransportBar\n"
                        "TutorReplayActionStrip (floating chips)\n"
                        "TutorReplayTabBar + TabViews\n"
                        "  · CoursewareInteractiveView (+ illust tiles)\n"
                        "  · VocabListView → WordCardSheet\n"
                        "  · ClassNotesView\n"
                        "SafeAreaBottomInset\n\n"
                        "Phone: column stack\n"
                        "Tablet/Web: video | content split\n"
                        "Auto-hide: TopBar+Transport+Actions (3s)"
                    ),
                    "fontFamily": "Inter",
                    "fontSize": 12,
                    "fill": MUTED,
                },
            ],
        }
    )
    meta = {
        "version": "2.26",
        "children": children,
        "meta": {
            "brief": "K12 soft sky-blue 外教直播回放 · Ages 4-6 atmosphere",
            "primaryTheme": "light-sky",
            "layout": "portrait-replay (keep); not dual-video classroom",
            "exports": "apps/mobile/design/exports/ai-tutor-k12-replay/",
            "supersedesDraft": "ai_tutor_classroom_stage (keep old exports)",
            "atmosphereRef": "Ages 4-6 English soft blue / white card / friendly illust",
        },
    }
    PEN_PATH.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    write_pen()

    outs = [
        ("01_courseware_controls.png", frame_01_courseware_controls),
        ("02_controls_hidden.png", frame_02_controls_hidden),
        ("03_vocab_cards.png", frame_03_vocab),
        ("04_notes.png", frame_04_notes),
        ("05_word_popup.png", frame_05_word_popup),
        ("06_tablet_landscape.png", frame_06_tablet_landscape),
        ("07_dark_optional.png", frame_07_dark_optional),
    ]
    written = []
    for name, fn in outs:
        path = EXPORT / name
        fn().save(path, "PNG", optimize=True)
        written.append(str(path.resolve()))

    (EXPORT / "README.md").write_text(
        """# AI私教 · K12 外教直播回放（待确认）

氛围对齐 Ages 4-6 English：**柔和天蓝底 + 白圆角课件卡 + 友好填充插画**，竖屏回放结构不变。  
旧稿 `exports/ai-tutor-classroom-stage/` 保留不改。

| # | 文件 | 说明 |
|---|------|------|
| 1 | `01_courseware_controls.png` | **主帧** · 控件可见 + 课件 tab |
| 2 | `02_controls_hidden.png` | 3s 无操作 · 控件自动收起 |
| 3 | `03_vocab_cards.png` | 词汇卡片 tab |
| 4 | `04_notes.png` | 课堂笔记 tab |
| 5 | `05_word_popup.png` | 点词 → 单词卡弹层（联动词库） |
| 6 | `06_tablet_landscape.png` | 平板横屏自适应草图 |
| 7 | `07_dark_optional.png` | 暗色对照（非主推） |

源：`apps/mobile/design/ai_tutor_k12_replay.pen`  
渲染：`ai_tutor_k12_replay_render.py`

**请确认 PNG 后再改 Flutter。**
""",
        encoding="utf-8",
    )
    print("\n".join(written))


if __name__ == "__main__":
    main()

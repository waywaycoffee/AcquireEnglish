#!/usr/bin/env python3
"""Photo-tutor interactive course redesign — .pen + PNG for confirmation.

Frames (390×844, dark-first):
  01 lobby     — retained multi-words + compact teacher picker + start CTA
  02 teach     — small avatar stage, sticky 继续 + 停下, multi-word chips
  03 score     — tall score sheet without 标准/高精
  04 celebrate — stars + happy teacher + continue

Pencil MCP unavailable → Pillow PNG is the confirmation source; .pen mirrors frames.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "photo_tutor_course.pen"
EXPORT = ROOT / "exports" / "photo-tutor-course"

W, H = 390, 844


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


# Dark-first tokens (aligned with AppDesignTokens softWhite / appWhite / navAccent)
BG = "#16181E"
CARD = "#1E222A"
SOFT = "#262B36"
TEXT = "#F2F4F8"
MUTED = "#9AA3B2"
ACCENT = "#E85A4F"
GREEN = "#5FCF8B"
TEAL = "#3DB8C5"
BORDER = "#343A46"
PURPLE = "#2A2440"


def status_bar(draw, y=14):
    txt(draw, (24, y), "16:08", font(13, True), TEXT)
    txt(draw, (W - 24, y), "5G  40%", font(12), MUTED, anchor="ra")


def phone_chrome(img: Image.Image) -> Image.Image:
    return img


def frame_lobby() -> Image.Image:
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    status_bar(d)
    txt(d, (24, 48), "←  互动识词课", font(18, True), TEXT)
    txt(d, (24, 78), "认物 → 精讲 → 跟读 → 今日复习", font(11), MUTED)

    # Scene preview (course stage, not camera form)
    rr(d, (16, 108, W - 16, 300), 22, "#12151B", BORDER, 1)
    # fake photo tags
    for i, (lab, x, y) in enumerate(
        [
            ("tree · 树", 36, 140),
            ("bush · 灌木", 150, 168),
            ("jeans · 牛仔裤", 70, 220),
            ("sweater · 毛衣", 210, 240),
        ]
    ):
        tw = 12 * len(lab) // 2 + 18
        rr(d, (x, y, x + tw, y + 26), 12, ACCENT)
        txt(d, (x + 10, y + 5), lab, font(11, True), "#FFFFFF")

    rr(d, (16, 316, W - 16, 400), 16, CARD, BORDER, 1)
    txt(d, (28, 328), "本节保留词（将全部讲解）", font(12, True), MUTED)
    chips = ["tree", "bush", "jeans"]
    x = 28
    for c in chips:
        rr(d, (x, 356, x + 64, 382), 14, ACCENT)
        txt(d, (x + 32, 369), c, font(12, True), "#FFFFFF", anchor="mm")
        x += 72

    # Compact teacher row
    txt(d, (24, 420), "上课老师", font(13, True), TEXT)
    rr(d, (16, 448, 92, 532), 16, PURPLE)
    d.ellipse((28, 458, 80, 510), fill="#E8B4A0")
    d.ellipse((34, 452, 74, 478), fill="#2A1A12")

    rr(d, (104, 448, W - 16, 486), 12, SOFT, BORDER, 1)
    txt(d, (118, 458), "中文老师 · 中英夹杂", font(12, True), MUTED)
    rr(d, (104, 494, W - 16, 532), 12, ACCENT)
    txt(d, (118, 504), "纯外教 · English only", font(12, True), "#FFFFFF")

    rr(d, (16, 560, W - 16, 616), 16, GREEN)
    txt(d, (W // 2, 588), "开始互动课", font(16, True), "#102018", anchor="mm")
    txt(
        d,
        (W // 2, 640),
        "像外教课一样听讲 · 开口 · 得星",
        font(11),
        MUTED,
        anchor="mm",
    )
    return img


def frame_teach() -> Image.Image:
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    status_bar(d)
    txt(d, (24, 46), "✕", font(18, True), TEXT)
    txt(d, (W // 2, 48), "tree · bush · jeans", font(14, True), TEXT, anchor="ma")
    txt(d, (W - 24, 48), "2/7", font(12, True), MUTED, anchor="ra")
    rr(d, (16, 72, W - 16, 80), 4, SOFT)
    rr(d, (16, 72, 110, 80), 4, GREEN)

    # Compact avatar strip (not a tall hero)
    rr(d, (16, 96, W - 16, 196), 18, PURPLE)
    d.ellipse((W // 2 - 34, 108, W // 2 + 34, 176), fill="#E8B4A0")
    d.ellipse((W // 2 - 28, 100, W // 2 + 28, 132), fill="#2A1A12")
    txt(d, (W // 2, 186), "老师正在讲解…  可点「停下」", font(11), MUTED, anchor="mm")

    rr(d, (16, 212, W - 16, 430), 18, "#183D45")
    txt(d, (32, 228), "讲解", font(12, True), TEAL)
    txt(d, (32, 252), "眼前的词：tree / bush / jeans", font(16, True), TEXT)
    txt(d, (32, 286), "There is a big tree by the bush.", font(15, True), TEAL)
    txt(
        d,
        (32, 320),
        "Look at these three words from your photo.\n"
        "Tree is countable. Bush is a small tree.\n"
        "Jeans are always plural.",
        font(13),
        "#DFE9EB",
    )
    y = 400
    for chip in ("tree (树)", "bush (灌木)", "jeans (牛仔裤)"):
        rr(d, (28, y, 28 + 8 * len(chip) + 18, y + 22), 11, SOFT, BORDER, 1)
        txt(d, (36, y + 3), chip, font(11), MUTED)
        # next chip on same row-ish — simplified stack
        break
    x = 28
    for chip in ("tree (树)", "bush (灌木)", "jeans"):
        tw = max(70, 7 * len(chip) + 16)
        rr(d, (x, 398, x + tw, 420), 11, SOFT, BORDER, 1)
        txt(d, (x + 8, 401), chip, font(11), MUTED)
        x += tw + 8

    # Sticky bottom bar
    rr(d, (0, 700, W, H), 0, CARD)
    rr(d, (16, 716, 186, 758), 14, SOFT, "#C45C5C", 1)
    txt(d, (101, 737), "⏹ 老师停下", font(13, True), "#F0A0A0", anchor="mm")
    rr(d, (198, 716, W - 16, 758), 14, SOFT, BORDER, 1)
    txt(d, (294, 737), "听示范句", font(13, True), TEXT, anchor="mm")
    rr(d, (16, 772, W - 16, 820), 16, GREEN)
    txt(d, (W // 2, 796), "继续 →", font(15, True), "#102018", anchor="mm")
    return img


def frame_score() -> Image.Image:
    img = Image.new("RGB", (W, H), "#0A0C10")
    d = ImageDraw.Draw(img)
    status_bar(d)
    # dimmed stage behind
    rr(d, (40, 100, W - 40, 260), 20, "#1A2030")
    txt(d, (W // 2, 170), "（讲解舞台）", font(12), MUTED, anchor="mm")

    # Tall score sheet (~88%)
    rr(d, (12, 200, W - 12, H - 18), 24, CARD)
    txt(d, (28, 220), "跟读发音打分", font(16, True), TEXT)
    txt(d, (W - 28, 220), "✕", font(16), MUTED, anchor="ra")
    rr(d, (28, 256, W - 28, 330), 14, SOFT)
    txt(d, (40, 268), "参考文本", font(11), MUTED)
    txt(d, (40, 290), "There is a big tree by the bush.", font(14, True), TEXT)

    # NO 标准/高精 — replaced by single score path hint
    txt(d, (28, 348), "云端评测 · 标准路径", font(11), MUTED)

    rr(d, (28, 372, W - 28, 428), 16, "#7B4DFF")
    txt(d, (W // 2, 400), "⏹ 停止录音", font(15, True), "#FFFFFF", anchor="mm")

    # Result visible in-sheet
    d.ellipse((48, 460, 128, 540), outline=TEAL, width=6)
    txt(d, (88, 490), "92", font(22, True), TEXT, anchor="mm")
    txt(d, (88, 552), "匹配分", font(11), MUTED, anchor="mm")
    words = "there is a big tree by the bush".split()
    x, y = 150, 470
    for w in words:
        tw = 8 * len(w) + 16
        if x + tw > W - 28:
            x = 150
            y += 32
        rr(d, (x, y, x + tw, y + 26), 12, "#2F6B4A")
        txt(d, (x + 8, y + 5), w, font(11, True), "#B8F0C8")
        x += tw + 6

    txt(d, (28, 580), "● 正确   ● 读错   ● 漏读", font(11), MUTED)
    txt(d, (28, 612), "逐音素点评 ▾", font(12, True), MUTED)
    txt(d, (28, 650), "波形对照（可选） ▸", font(12, True), MUTED)
    rr(d, (28, 700, W - 28, 760), 16, GREEN)
    txt(d, (W // 2, 730), "完成并继续", font(14, True), "#102018", anchor="mm")
    return img


def frame_celebrate() -> Image.Image:
    img = Image.new("RGB", (W, H), "#080A0E")
    d = ImageDraw.Draw(img)
    status_bar(d)
    # dialog card
    rr(d, (36, 210, W - 36, 620), 28, CARD, GREEN, 2)
    d.ellipse((W // 2 - 40, 240, W // 2 + 40, 320), fill="#E8B4A0")
    d.ellipse((W // 2 - 34, 232, W // 2 + 34, 270), fill="#2A1A12")
    txt(d, (W // 2, 350), "太棒了！", font(22, True), TEXT, anchor="mm")
    txt(d, (W // 2, 382), "得分 92", font(14, True), GREEN, anchor="mm")
    # stars
    for i, filled in enumerate((True, True, True)):
        cx = W // 2 - 56 + i * 56
        color = "#FFC857" if filled else BORDER
        txt(d, (cx, 430), "★", font(36, True), color, anchor="mm")
    txt(
        d,
        (W // 2, 490),
        "That sounded natural — nice work!\nLet’s keep going.",
        font(13),
        MUTED,
        anchor="mm",
    )
    rr(d, (60, 540, W - 60, 590), 16, GREEN)
    txt(d, (W // 2, 565), "继续上课", font(15, True), "#102018", anchor="mm")
    return img


FRAMES = (
    ("01_lobby", "01 互动识词课 · 开课大厅", frame_lobby),
    ("02_teach", "02 讲解舞台 · 停下+继续", frame_teach),
    ("03_score", "03 打分半屏 · 无标准高精", frame_score),
    ("04_celebrate", "04 得星鼓励弹窗", frame_celebrate),
)


def write_pen() -> None:
    children = []
    x = 0
    for i, (slug, name, _) in enumerate(FRAMES):
        children.append(
            {
                "type": "frame",
                "id": f"photo-tutor-{slug}",
                "name": name,
                "x": x,
                "y": 0,
                "width": W,
                "height": H,
                "fill": BG,
                "layout": "none",
                "clip": True,
                "children": [
                    {
                        "type": "text",
                        "id": f"note-{slug}",
                        "x": 24,
                        "y": 24,
                        "content": f"{name}\nPNG: exports/photo-tutor-course/{slug}.png",
                        "fontFamily": "Inter",
                        "fontSize": 14,
                        "fill": TEXT,
                    }
                ],
            }
        )
        x += W + 48
    doc = {
        "version": "2.22",
        "children": children,
        "notes": [
            "Photo-tutor interactive course redesign (awaiting visual confirmation).",
            "Do not full Flutter visual rewrite until frames are approved.",
            "Functional fixes 1–6 shipped with interim denser layout.",
        ],
    }
    PEN_PATH.write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    write_pen()
    readme = [
        "# 拍照识物 · 互动课 UI（确认稿）",
        "",
        "源：`apps/mobile/design/photo_tutor_course.pen`",
        "渲染：`photo_tutor_course_render.py`",
        "",
        "请确认下列 PNG 后再做完整 Flutter 视觉重写。",
        "",
    ]
    for slug, name, fn in FRAMES:
        img = phone_chrome(fn())
        path = EXPORT / f"{slug}.png"
        img.save(path, "PNG")
        abs_path = path.resolve()
        readme.append(f"- **{name}**: `{abs_path}`")
        print(abs_path)
    (EXPORT / "README.md").write_text("\n".join(readme) + "\n", encoding="utf-8")
    print(f"Wrote {PEN_PATH}")


if __name__ == "__main__":
    main()

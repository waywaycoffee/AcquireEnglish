"""数字人精讲 · 直播课设计稿（仅保留 2 个 canonical 课堂帧）

Canonical（唯一正式课堂 UI）:
  1) 影视精讲 · 对话+截图穿插  → 02_explain_film
  2) 小说精讲 · 对话+插图穿插  → 02b_explain_novel

布局：左 = 对话 / 问答主轴（配图嵌在对话流）；右上数字人 · 右下摄像头。
右侧人物形象禁止拉伸：数字人用 1:1 圆裁切；摄像头用固定 3:4 框 + cover/contain。
"""
from __future__ import annotations

import json
import os
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parent
EXPORT = ROOT / "exports" / "ai-course-liveclass"
PEN_PATH = ROOT / "ai_course_liveclass.pen"

W, H = 1024, 640
BG = "#12141A"
CARD = "#1C1F28"
SOFT = "#262A34"
BORDER = "#343845"
TEXT = "#F3F4F6"
MUTED = "#9AA0AE"
CORAL = "#F26D5B"
CORAL_SOFT = "#3D2A28"
TEAL = "#40C4AA"
TEAL_SOFT = "#163038"
GREEN = "#58CC02"
GREEN_SOFT = "#1E3A28"
AMBER = "#FFD58C"
AMBER_SOFT = "#3A3220"
LILAC = "#D2BBFF"
LILAC_SOFT = "#2A2438"
MINT = "#8EE6D0"
BLUE = "#4DBAF0"
STAGE = "#0B0E14"
CAM = "#1A2230"
INK = "#2C241C"

# Avatar geometry — Flutter should mirror these contracts (never stretch).
DH_AVATAR_DIAMETER = 116  # 1:1 circle viewport
CAM_FRAME_ASPECT = 3 / 4  # width / height portrait box
CAM_FRAME_H = 148


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    windir = os.environ.get("WINDIR", r"C:\Windows")
    candidates = (
        os.path.join(windir, "Fonts", "msyhbd.ttc") if bold else os.path.join(windir, "Fonts", "msyh.ttc"),
        os.path.join(windir, "Fonts", "msyh.ttc"),
        os.path.join(windir, "Fonts", "simhei.ttf"),
        os.path.join(windir, "Fonts", "simsun.ttc"),
        "/System/Library/Fonts/STHeiti Medium.ttc" if bold else "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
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


def base() -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGB", (W, H), hex_rgb(BG))
    return img, ImageDraw.Draw(img)


def top_bar(draw: ImageDraw.ImageDraw, title: str, step: str, live: bool = True):
    rr(draw, (12, 10, W - 12, 52), 12, CARD, BORDER)
    txt(draw, (28, 31), "‹", font(20, True), TEXT, anchor="lm")
    txt(draw, (52, 31), title, font(15, True), TEXT, anchor="lm")
    if live:
        rr(draw, (420, 20, 488, 42), 10, CORAL_SOFT, CORAL)
        draw.ellipse((430, 26, 442, 38), fill=CORAL)
        txt(draw, (464, 31), "LIVE", font(11, True), CORAL, anchor="mm")
    txt(draw, (W - 28, 31), step, font(13, True), MUTED, anchor="rm")


def dialogue_chrome(draw, kind: str, kind_color: str, subtitle: str = "对话 · 问答 · 配图穿插"):
    """Left panel shell — conversation thread, not a dashboard stage."""
    rr(draw, (16, 64, 700, 560), 18, STAGE, BORDER, 2)
    rr(draw, (16, 64, 700, 96), 18, CARD)
    draw.rectangle((16, 82, 700, 96), fill=CARD)
    txt(draw, (36, 80), kind, font(13, True), kind_color, anchor="lm")
    # active underline under「讲解」
    underline_w = max(28, len(kind) * 13)
    draw.rectangle((36, 90, 36 + underline_w, 93), fill=kind_color)
    txt(draw, (36 + underline_w + 16, 80), subtitle, font(12), MUTED, anchor="lm")
    txt(draw, (684, 80), "对话流", font(11, True), TEAL, anchor="rm")


def source_chip(draw: ImageDraw.ImageDraw, xy: tuple[int, int], label: str, kind: str = "film"):
    x, y = xy
    fill = "#1C2A3A" if kind == "film" else LILAC_SOFT
    outline = BLUE if kind == "film" else LILAC
    w = max(120, len(label) * 9 + 24)
    rr(draw, (x, y, x + w, y + 22), 8, fill, outline)
    txt(draw, (x + 10, y + 11), label, font(10, True), outline, anchor="lm")


def draw_film_still(
    draw: ImageDraw.ImageDraw,
    box: tuple[int, int, int, int],
    *,
    title: str = "Friends · S02E05",
    subtitle: str = "Can I borrow this?",
    source: str = "影视截图",
):
    x0, y0, x1, y1 = box
    rr(draw, box, 12, "#0A0A0A", BORDER, 2)
    band = max(14, (y1 - y0) // 12)
    draw.rectangle((x0 + 2, y0 + 2, x1 - 2, y0 + band), fill="#000000")
    draw.rectangle((x0 + 2, y1 - band, x1 - 2, y1 - 2), fill="#000000")
    mid_y0, mid_y1 = y0 + band, y1 - band
    draw.rectangle((x0 + 2, mid_y0, x1 - 2, mid_y1), fill="#2A2430")
    draw.ellipse((x0 + 24, mid_y0 + 6, x0 + 72, mid_y0 + 42), fill="#5A4030")
    cx = (x0 + x1) // 2
    cy = (mid_y0 + mid_y1) // 2 + 6
    draw.ellipse((cx - 54, cy - 40, cx - 22, cy - 10), fill="#C4A484")
    draw.ellipse((cx - 60, cy - 10, cx - 16, cy + 40), fill="#3D5A80")
    draw.ellipse((cx + 22, cy - 36, cx + 52, cy - 8), fill="#E0B090")
    draw.ellipse((cx + 16, cy - 8, cx + 58, cy + 40), fill="#6B3A4A")
    draw.rectangle((cx - 8, cy + 6, cx + 14, cy + 30), fill="#D4C4A0", outline="#8B6914")
    sw = min(x1 - x0 - 28, len(subtitle) * 9 + 28)
    sx = (x0 + x1 - sw) // 2
    rr(draw, (sx, y1 - band - 28, sx + sw, y1 - band - 8), 6, "#000000")
    txt(draw, ((x0 + x1) // 2, y1 - band - 18), subtitle, font(11, True), "#FFFFFF", anchor="mm")
    txt(draw, (x0 + 10, y0 + band // 2), f"课堂画面 · {title}", font(9, True), MUTED, anchor="lm")
    source_chip(draw, (x0 + 8, mid_y0 + 6), source, "film")


def draw_novel_art(
    draw: ImageDraw.ImageDraw,
    box: tuple[int, int, int, int],
    *,
    book: str = "《小王子》",
    caption: str = "狐狸与麦田",
    source: str = "小说插图",
):
    x0, y0, x1, y1 = box
    rr(draw, box, 12, "#1A1612", "#8B7355", 2)
    draw.rectangle((x0 + 6, y0 + 6, x1 - 6, y1 - 6), fill="#E8DCC8")
    draw.rectangle((x0 + 6, y0 + 6, x1 - 6, y0 + (y1 - y0) // 2), fill="#C9D6E3")
    dune_y = y0 + int((y1 - y0) * 0.55)
    draw.polygon(
        [
            (x0 + 6, y1 - 6),
            (x0 + 6, dune_y),
            (x0 + (x1 - x0) // 3, dune_y - 14),
            (x0 + 2 * (x1 - x0) // 3, dune_y + 8),
            (x1 - 6, dune_y - 6),
            (x1 - 6, y1 - 6),
        ],
        fill="#D4B896",
    )
    px = x0 + (x1 - x0) // 2 - 22
    py = dune_y - 6
    draw.ellipse((px - 10, py - 28, px + 10, py - 8), fill="#F2C4A0")
    draw.ellipse((px - 14, py - 8, px + 14, py + 28), fill="#2F5D50")
    fx = px + 36
    draw.ellipse((fx - 12, py + 8, fx + 12, py + 26), fill="#C45C26")
    draw.ellipse((fx - 8, py - 2, fx + 8, py + 12), fill="#C45C26")
    rr(draw, (x0 + 10, y1 - 36, x1 - 10, y1 - 12), 6, "#F5EFE3", "#8B7355")
    txt(draw, ((x0 + x1) // 2, y1 - 24), f"{book} · {caption}", font(10, True), INK, anchor="mm")
    source_chip(draw, (x0 + 10, y0 + 10), source, "novel")


def coach_bubble(draw, x0: int, y0: int, w: int, lines: list[str], accent: str = TEAL) -> int:
    """Left-aligned coach message. Returns bottom y."""
    line_h = 18
    pad = 12
    h = pad * 2 + line_h * len(lines) + 4
    rr(draw, (x0, y0, x0 + w, y0 + h), 14, TEAL_SOFT if accent == TEAL else SOFT, accent)
    draw.ellipse((x0 + 10, y0 + 10, x0 + 28, y0 + 28), fill=CARD, outline=accent, width=2)
    txt(draw, (x0 + 19, y0 + 19), "爱", font(9, True), accent, anchor="mm")
    for i, line in enumerate(lines):
        txt(draw, (x0 + 36, y0 + pad + 2 + i * line_h), line, font(12, True if i == 0 else False), TEXT)
    return y0 + h


def user_bubble(draw, x1: int, y0: int, w: int, lines: list[str]) -> int:
    """Right-aligned learner message. Returns bottom y."""
    line_h = 18
    pad = 12
    h = pad * 2 + line_h * len(lines)
    x0 = x1 - w
    rr(draw, (x0, y0, x1, y0 + h), 14, CORAL_SOFT, CORAL)
    for i, line in enumerate(lines):
        txt(draw, (x0 + pad, y0 + pad + i * line_h), line, font(12, True if i == 0 else False), TEXT)
    return y0 + h


def media_caption(draw, x0: int, y: int, text: str, color: str = MUTED) -> int:
    txt(draw, (x0, y), text, font(10), color)
    return y + 16


def paste_cover_contain(
    canvas: Image.Image,
    src: Image.Image,
    box: tuple[int, int, int, int],
    *,
    mode: str = "cover",
    circle_clip: bool = False,
) -> None:
    """Paste src into box without axis stretch.

    mode:
      - cover: scale uniformly to fill box, center-crop overflow
      - contain: scale uniformly to fit inside box, letterbox with soft fill
    circle_clip: if True, mask to a circle inscribed in the (square) box.
    """
    x0, y0, x1, y1 = box
    bw, bh = max(1, x1 - x0), max(1, y1 - y0)
    sw, sh = src.size
    if mode == "contain":
        scale = min(bw / sw, bh / sh)
    else:
        scale = max(bw / sw, bh / sh)
    nw, nh = max(1, int(round(sw * scale))), max(1, int(round(sh * scale)))
    resized = src.resize((nw, nh), Image.Resampling.LANCZOS)
    # center crop / pad into bw×bh
    layer = Image.new("RGBA", (bw, bh), (*hex_rgb(SOFT), 255))
    ox = (bw - nw) // 2
    oy = (bh - nh) // 2
    if mode == "cover":
        # crop overflow
        cx0 = max(0, -ox)
        cy0 = max(0, -oy)
        cx1 = cx0 + bw
        cy1 = cy0 + bh
        cropped = resized.crop((cx0, cy0, min(nw, cx1), min(nh, cy1)))
        layer.paste(cropped.convert("RGBA"), (max(0, ox), max(0, oy)))
    else:
        layer.paste(resized.convert("RGBA"), (ox, oy), resized.convert("RGBA") if resized.mode == "RGBA" else None)

    if circle_clip:
        mask = Image.new("L", (bw, bh), 0)
        md = ImageDraw.Draw(mask)
        md.ellipse((0, 0, bw - 1, bh - 1), fill=255)
        out = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
        out.paste(layer, (0, 0))
        out.putalpha(mask)
        canvas.paste(out, (x0, y0), out)
    else:
        canvas.paste(layer.convert("RGB"), (x0, y0))


def draw_dh_avatar_circle(
    img: Image.Image,
    draw: ImageDraw.ImageDraw,
    cx: int,
    cy: int,
    diameter: int = DH_AVATAR_DIAMETER,
    *,
    label: str = "小爱",
    outline: str = CORAL,
    avatar_src: Image.Image | None = None,
):
    """1:1 square viewport → circular clip. Never stretch non-square sources.

    Flutter mirror:
      SizedBox.square → ClipOval → Image(..., fit: BoxFit.cover)
    """
    r = diameter // 2
    box = (cx - r, cy - r, cx + r, cy + r)
    # square hit-area outline (debug-friendly geometry; clipped content is circle)
    if avatar_src is not None:
        paste_cover_contain(img, avatar_src, box, mode="cover", circle_clip=True)
    else:
        draw.ellipse(box, fill=SOFT, outline=outline, width=3)
        txt(draw, (cx, cy), label, font(20, True), outline, anchor="mm")
    draw.ellipse(box, outline=outline, width=3)


def draw_cam_portrait_frame(
    img: Image.Image,
    draw: ImageDraw.ImageDraw,
    center_x: int,
    top: int,
    *,
    height: int = CAM_FRAME_H,
    aspect: float = CAM_FRAME_ASPECT,
    outline: str = BLUE,
    cam_src: Image.Image | None = None,
):
    """Fixed-aspect portrait camera viewport (default 3:4). Never stretch.

    Flutter mirror:
      AspectRatio(aspectRatio: 3/4) → ClipRRect →
      Image / CameraPreview(..., fit: BoxFit.cover)
    """
    fw = int(round(height * aspect))
    fh = height
    x0 = center_x - fw // 2
    y0 = top
    x1 = x0 + fw
    y1 = y0 + fh
    rr(draw, (x0, y0, x1, y1), 12, "#121820", outline, 2)
    if cam_src is not None:
        # inset content so border stays visible
        paste_cover_contain(img, cam_src, (x0 + 3, y0 + 3, x1 - 3, y1 - 3), mode="cover", circle_clip=False)
    else:
        # wireframe person — drawn with equal-scale circles/ovals inside fixed box (no stretch)
        inner_cx = (x0 + x1) // 2
        head_r = max(12, fw // 5)
        head_cy = y0 + int(fh * 0.28)
        draw.ellipse(
            (inner_cx - head_r, head_cy - head_r, inner_cx + head_r, head_cy + head_r),
            outline=outline,
            width=2,
        )
        torso_w = int(fw * 0.55)
        torso_top = head_cy + head_r + 8
        torso_bot = y1 - 16
        draw.ellipse(
            (inner_cx - torso_w // 2, torso_top, inner_cx + torso_w // 2, torso_bot),
            outline=outline,
            width=2,
        )
    return (x0, y0, x1, y1)


def draw_right_rail(
    img: Image.Image,
    draw: ImageDraw.ImageDraw,
    *,
    dh_speaking: bool = True,
    cam_hint: str = "本机摄像头",
    mic_active: bool = False,
    score_hint: str | None = None,
    dh_status: str | None = None,
    dh_avatar: Image.Image | None = None,
    cam_frame: Image.Image | None = None,
):
    """Right column: digital-human (circle 1:1) + user camera (3:4). No stretch."""
    rx0, rx1 = 716, 1008
    rr(draw, (rx0, 64, rx1, 300), 16, CORAL_SOFT, BORDER, 2)
    txt(draw, (rx0 + 14, 80), "数字人 · 小爱", font(12, True), CORAL)
    status = dh_status or ("讲解中" if dh_speaking else "候场")
    rr(draw, (rx1 - 78, 72, rx1 - 14, 94), 8, CORAL if dh_speaking else SOFT, CORAL if dh_speaking else BORDER)
    txt(draw, (rx1 - 46, 83), status, font(10, True), "#FFFFFF" if dh_speaking else MUTED, anchor="mm")

    cx = (rx0 + rx1) // 2
    draw_dh_avatar_circle(img, draw, cx, 178, DH_AVATAR_DIAMETER, avatar_src=dh_avatar)
    txt(draw, (cx, 268), "中文老师 · 可换形象", font(11), MUTED, anchor="mm")

    rr(draw, (rx0, 316, rx1, 560), 16, CAM, BORDER, 2)
    txt(draw, (rx0 + 14, 332), "我", font(12, True), BLUE)
    rr(draw, (rx1 - 88, 324, rx1 - 14, 346), 8, GREEN_SOFT if mic_active else SOFT, GREEN if mic_active else BORDER)
    txt(
        draw,
        (rx1 - 51, 335),
        "跟读中" if mic_active else "摄像头开",
        font(10, True),
        GREEN if mic_active else MUTED,
        anchor="mm",
    )
    draw_cam_portrait_frame(img, draw, cx, 360, height=CAM_FRAME_H, cam_src=cam_frame)
    if score_hint:
        txt(draw, (cx, 520), score_hint, font(12, True), AMBER, anchor="mm")
        txt(draw, (cx, 542), cam_hint, font(11, True), MUTED, anchor="mm")
    else:
        txt(draw, (cx, 532), cam_hint, font(12, True), MUTED, anchor="mm")


def bottom_dock(draw: ImageDraw.ImageDraw, primary: str, secondary: str = "退出课堂", tertiary: str | None = None):
    rr(draw, (16, 576, W - 16, 624), 14, CARD, BORDER)
    txt(draw, (36, 600), secondary, font(13, True), MUTED, anchor="lm")
    if tertiary:
        rr(draw, (160, 588, 300, 612), 10, SOFT, BORDER)
        txt(draw, (230, 600), tertiary, font(12, True), TEXT, anchor="mm")
    rr(draw, (W - 240, 586, W - 32, 614), 12, CORAL)
    txt(draw, (W - 136, 600), primary, font(13, True), "#FFFFFF", anchor="mm")


def composer_bar(draw, y: int = 508, hint: str = "按住说话回答 · 或点选下方选项"):
    rr(draw, (36, y, 680, y + 36), 12, SOFT, BORDER)
    txt(draw, (52, y + 18), hint, font(11), MUTED, anchor="lm")
    rr(draw, (600, y + 6, 668, y + 30), 10, CORAL)
    txt(draw, (634, y + 18), "按住", font(11, True), "#FFFFFF", anchor="mm")


# ── Canonical frames (ONLY these two are exported) ─────────────────────

def frame_02_explain_film() -> Image.Image:
    """影视素材：对话流内嵌截图。Canonical classroom #1."""
    img, draw = base()
    top_bar(draw, "基础课 · 借还书", "1 / 5")
    dialogue_chrome(draw, "讲解", MINT, "对话精讲 · 影视截图穿插")

    y = coach_bubble(
        draw,
        36,
        112,
        500,
        [
            "先看这段片里的借书瞬间——",
            "角色正伸手拿书。我们只盯这句：Can I borrow this?",
        ],
    )
    y += 10
    draw_film_still(
        draw,
        (36, y, 360, y + 150),
        title="Friends · S02E05",
        subtitle="Can I borrow this?",
        source="来自你看过的影视截图",
    )
    y += 160
    media_caption(draw, 36, y, "截图作板书 · 点不进原片", BLUE)
    y += 18
    y = coach_bubble(
        draw,
        36,
        y,
        520,
        [
            "borrow = 借入。想一想：如果你是馆员，会怎么回？",
        ],
    )
    y += 10
    y = user_bubble(draw, 680, y, 280, ["Sure, you can borrow it."])
    y += 10
    y = coach_bubble(
        draw,
        36,
        y,
        480,
        ["很好。下一幕我们跟读这句，注意 borrow 的重音。"],
        accent=GREEN,
    )
    composer_bar(draw, 508)
    draw_right_rail(img, draw, dh_speaking=True, cam_hint="听讲中 · 摄像头待命")
    bottom_dock(draw, "下一幕 · 跟读", "退出课堂", "重播本段")
    return img


def frame_02b_explain_novel() -> Image.Image:
    """小说课：对话流内嵌检索插图。Canonical classroom #2."""
    img, draw = base()
    top_bar(draw, "阅读伴学 · 小王子", "1 / 4")
    dialogue_chrome(draw, "讲解", LILAC, "对话精讲 · 小说插图穿插")

    y = coach_bubble(
        draw,
        36,
        112,
        520,
        [
            "《小王子》里狐狸说「驯服」——",
            "不是征服，是建立联系。先看这张检索到的插图。",
        ],
        accent=LILAC,
    )
    y += 10
    draw_novel_art(
        draw,
        (36, y, 340, y + 160),
        book="《小王子》",
        caption="狐狸与麦田",
        source="来自小说插图检索",
    )
    y += 170
    media_caption(draw, 36, y, "插图按书名+情节检索 · 公版/授权优先", LILAC)
    y += 18
    y = coach_bubble(
        draw,
        36,
        y,
        500,
        ['句子：You become responsible… for what you have tamed.'],
        accent=LILAC,
    )
    y += 8
    y = coach_bubble(
        draw,
        36,
        y,
        460,
        ["tame 在这里更接近「建立羁绊」。你用中文说说？"],
        accent=TEAL,
    )
    composer_bar(draw, 508, "可以说中文 · 老师会帮你落到英文")
    draw_right_rail(img, draw, dh_speaking=True, cam_hint="听讲中")
    bottom_dock(draw, "下一幕 · 跟读", "退出课堂", "换一张插图")
    return img


# Canonical export set — do not add lobby / photo / shadow / quiz / summary here
# unless product re-opens the set. Photo 识景 folds into the same dialogue pattern later.
FRAMES = [
    ("02_explain_film", "01 影视精讲 · 对话+截图穿插", frame_02_explain_film),
    ("02b_explain_novel", "02 小说精讲 · 对话+插图穿插", frame_02b_explain_novel),
]

# Old slugs kept only so re-export can delete non-canonical PNGs from the folder.
DEPRECATED_EXPORT_SLUGS = (
    "01_lobby",
    "02c_explain_photo",
    "03_shadow_live",
    "04_quiz_live",
    "05_summary_live",
    "06_phone_rotate",
)


def build_pen(meta: list[tuple[str, str, int, int]]) -> dict:
    children = []
    x = 0
    for slug, title, fw, fh in meta:
        children.append(
            {
                "type": "frame",
                "id": slug,
                "name": title,
                "x": x,
                "y": 0,
                "width": fw,
                "height": fh,
                "fill": BG,
                "clip": True,
                "layout": "none",
                "children": [
                    {
                        "type": "text",
                        "id": f"{slug}_label",
                        "x": 20,
                        "y": 20,
                        "content": title,
                        "fontFamily": "Inter",
                        "fontSize": 14,
                        "fontWeight": "700",
                        "fill": TEXT,
                    },
                    {
                        "type": "text",
                        "id": f"{slug}_hint",
                        "x": 20,
                        "y": 48,
                        "content": f"导出: exports/ai-course-liveclass/{slug}.png",
                        "fontFamily": "Inter",
                        "fontSize": 11,
                        "fill": MUTED,
                    },
                    {
                        "type": "text",
                        "id": f"{slug}_avatar_note",
                        "x": 20,
                        "y": 72,
                        "content": "右栏防拉伸: 数字人 ClipOval+BoxFit.cover · 摄像头 AspectRatio(3/4)+cover",
                        "fontFamily": "Inter",
                        "fontSize": 10,
                        "fill": TEAL,
                    },
                ],
            }
        )
        x += fw + 40
    return {"version": "2.25", "children": children}


def write_readme(meta: list[tuple[str, str, int, int]]) -> None:
    lines = [
        "# 数字人精讲 · 对话课堂（Canonical = 仅 2 帧）",
        "",
        "用户已确认：**课程界面设计只保留以下两个布局**；右侧人物形象不得拉伸变形。",
        "",
        "**布局**：左 = 对话 / 问答主轴（配图嵌在气泡流）；右上数字人 · 右下摄像头。",
        "",
        "## Canonical 帧（正式导出）",
        "",
        "源：`apps/mobile/design/ai_course_liveclass.pen`  · 渲染：`ai_course_papermorph_render.py`",
        "",
        "| # | 文件 | 说明 |",
        "|---|------|------|",
    ]
    for i, (slug, title, _, _) in enumerate(meta, start=1):
        lines.append(f"| {i} | `{slug}.png` | {title} |")
    lines += [
        "",
        "## 右侧人物 · 禁止拉伸（实现契约）",
        "",
        "| 区域 | 视口 | 贴图规则 | Flutter 对照 |",
        "|------|------|----------|--------------|",
        "| 数字人 · 小爱 | **1:1 正方形 → 圆形裁切**（直径固定） | 等比缩放后 `cover` 填满圆，绝不按椭圆轴拉伸 | `SizedBox.square` → `ClipOval` → `Image(fit: BoxFit.cover)` |",
        "| 我 · 摄像头 | **固定 3:4 竖框**（宽=高×3/4） | 等比 `BoxFit.cover`（或 contain+letterbox），圆角裁切 | `AspectRatio(aspectRatio: 3/4)` → `ClipRRect` → `CameraPreview` / `Image(fit: BoxFit.cover)` |",
        "",
        "- 渲染脚本辅助：`paste_cover_contain` / `draw_dh_avatar_circle` / `draw_cam_portrait_frame`。",
        "- 设计色跟随 dark-first `AppDesignTokens`（`softWhite` 画布、`appWhite` 卡片、coral 主 CTA）。",
        "",
        "## 设计原则",
        "",
        "- **左边不是课程大屏仪表盘**：聊天气泡 + 问答为主。",
        "- **配图是对话里的板书卡片**：影视截图 / 小说插图缩小嵌入流中。",
        "- **拍照识景**不再作为独立主课堂 chrome；若需要，以后折进同一「对话+配图」模式。",
        "",
        "## Deprecated（已移出 canonical，不再导出）",
        "",
        "以下旧帧 **不再属于正式课程 UI 集**（历史 PNG 会在重新渲染时删除）：",
        "",
        "- `01_lobby.png` — 进房三卡预览",
        "- `02c_explain_photo.png` — 拍照识景独立讲解帧",
        "- `03_shadow_live.png` / `04_quiz_live.png` / `05_summary_live.png` — 跟读/练习/小结独立帧",
        "- `06_phone_rotate.png` — 竖屏提示",
        "",
        "**请用户确认这两张 canonical 图后再改 Flutter。**",
        "",
    ]
    (EXPORT / "README.md").write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    meta: list[tuple[str, str, int, int]] = []
    keep_names = {f"{slug}.png" for slug, _, _ in FRAMES} | {"README.md"}
    for slug, title, fn in FRAMES:
        img = fn()
        path = EXPORT / f"{slug}.png"
        img.save(path, "PNG")
        meta.append((slug, title, img.width, img.height))
        print(f"wrote {path}")

    for slug in DEPRECATED_EXPORT_SLUGS:
        stale = EXPORT / f"{slug}.png"
        if stale.exists():
            stale.unlink()
            print(f"removed deprecated {stale}")

    # Sweep any other stray PNGs that are not canonical
    for png in EXPORT.glob("*.png"):
        if png.name not in keep_names:
            png.unlink()
            print(f"removed non-canonical {png}")

    PEN_PATH.write_text(json.dumps(build_pen(meta), ensure_ascii=False, indent=2), encoding="utf-8")
    write_readme(meta)
    print(f"wrote {PEN_PATH}")
    print(f"wrote {EXPORT / 'README.md'}")


if __name__ == "__main__":
    main()

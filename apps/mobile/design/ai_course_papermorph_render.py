"""AI 课程 · 直播课布局（左大屏图文并茂 / 右上数字人 / 右下摄像头）"""
from __future__ import annotations

import json
import math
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
WOOD = "#3A2E24"
WOOD2 = "#5A4636"
SHELF = "#2A3340"
PAPER = "#E8E0D0"
INK = "#2C241C"


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        "/System/Library/Fonts/STHeiti Medium.ttc" if bold else "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/Supplemental/Songti.ttc",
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


def progress_pills(draw, y: int, kinds: list[tuple[str, str]], active: int):
    x = 36
    for i, (lab, col) in enumerate(kinds):
        on = i == active
        done = i < active
        fill = SOFT if not on else TEAL_SOFT
        outline = col if (on or done) else BORDER
        rr(draw, (x, y, x + 68, y + 24), 8, fill, outline)
        txt(draw, (x + 34, y + 12), lab, font(10, True), col if (on or done) else MUTED, anchor="mm")
        x += 76


def stage_chrome(draw, kind: str, kind_color: str, subtitle: str = "课程大屏 · 图文课件"):
    rr(draw, (16, 64, 700, 560), 18, STAGE, BORDER, 2)
    rr(draw, (16, 64, 700, 96), 18, CARD)
    draw.rectangle((16, 82, 700, 96), fill=CARD)
    txt(draw, (36, 80), kind, font(13, True), kind_color, anchor="lm")
    txt(draw, (100, 80), subtitle, font(12), MUTED, anchor="lm")
    txt(draw, (684, 80), "共享画面", font(11, True), TEAL, anchor="rm")


def stage_transport(draw):
    rr(draw, (36, 508, 680, 544), 12, SOFT)
    txt(draw, (56, 526), "◀  上一幕", font(12, True), MUTED, anchor="lm")
    txt(draw, (358, 526), "❚❚  暂停", font(12, True), TEXT, anchor="mm")
    txt(draw, (640, 526), "下一幕  ▶", font(12, True), CORAL, anchor="rm")


# ── Media stills / novel art (课件配图来源) ───────────────────────────────
# 产品约定：
# - 影视课：取自用户「看过的」影视素材截图（片源本地/导入媒体）
# - 小说课：检索该小说公开插图 / 封面场景图（非自制扁平插画）


def source_chip(draw: ImageDraw.ImageDraw, xy: tuple[int, int], label: str, kind: str = "film"):
    """kind: film | novel"""
    x, y = xy
    fill = "#1C2A3A" if kind == "film" else LILAC_SOFT
    outline = BLUE if kind == "film" else LILAC
    # measure approx width
    w = max(160, len(label) * 9 + 28)
    rr(draw, (x, y, x + w, y + 24), 8, fill, outline)
    txt(draw, (x + 10, y + 12), label, font(10, True), outline, anchor="lm")


def draw_film_still(
    draw: ImageDraw.ImageDraw,
    box: tuple[int, int, int, int],
    *,
    title: str = "Friends · S02E05",
    tc: str = "00:12:34",
    subtitle: str = "Can I borrow this?",
        source: str = "课堂板书 · 影视截图",
):
    """Classroom still (letterbox + burn-in). Attribution only — no seek / no jump-back."""
    x0, y0, x1, y1 = box
    rr(draw, box, 14, "#0A0A0A", BORDER, 2)
    # letterbox
    band = max(18, (y1 - y0) // 10)
    draw.rectangle((x0 + 2, y0 + 2, x1 - 2, y0 + band), fill="#000000")
    draw.rectangle((x0 + 2, y1 - band, x1 - 2, y1 - 2), fill="#000000")
    # faux scene: cafe / library interior gradient blocks
    mid_y0, mid_y1 = y0 + band, y1 - band
    draw.rectangle((x0 + 2, mid_y0, x1 - 2, mid_y1), fill="#2A2430")
    # warm practical light
    draw.ellipse((x0 + 40, mid_y0 + 10, x0 + 120, mid_y0 + 70), fill="#5A4030")
    # two characters silhouettes
    cx = (x0 + x1) // 2
    cy = (mid_y0 + mid_y1) // 2 + 10
    draw.ellipse((cx - 70, cy - 55, cx - 30, cy - 15), fill="#C4A484")
    draw.ellipse((cx - 78, cy - 15, cx - 22, cy + 55), fill="#3D5A80")
    draw.ellipse((cx + 30, cy - 50, cx + 70, cy - 10), fill="#E0B090")
    draw.ellipse((cx + 22, cy - 10, cx + 78, cy + 55), fill="#6B3A4A")
    # prop book
    draw.rectangle((cx - 10, cy + 10, cx + 18, cy + 42), fill="#D4C4A0", outline="#8B6914")
    # burn-in subtitle
    sw = min(x1 - x0 - 40, len(subtitle) * 10 + 40)
    sx = (x0 + x1 - sw) // 2
    rr(draw, (sx, y1 - band - 36, sx + sw, y1 - band - 10), 6, "#000000")
    txt(draw, ((x0 + x1) // 2, y1 - band - 23), subtitle, font(12, True), "#FFFFFF", anchor="mm")
    # quiet attribution only (not a seek bar / not tappable back to source)
    txt(draw, (x0 + 12, y0 + band // 2), f"课堂画面 · {title}", font(10, True), MUTED, anchor="lm")
    source_chip(draw, (x0 + 10, mid_y0 + 8), source, "film")
    # no progress scrubber — 真正上课，不跳回原片


def draw_novel_art(
    draw: ImageDraw.ImageDraw,
    box: tuple[int, int, int, int],
    *,
    book: str = "《小王子》",
    caption: str = "插画检索 · 沙漠与狐狸",
    source: str = "来自小说插图检索",
):
    """Public-domain / searched novel illustration placeholder."""
    x0, y0, x1, y1 = box
    rr(draw, box, 14, "#1A1612", "#8B7355", 2)
    # parchment field
    draw.rectangle((x0 + 8, y0 + 8, x1 - 8, y1 - 8), fill="#E8DCC8")
    # soft sky wash
    draw.rectangle((x0 + 8, y0 + 8, x1 - 8, y0 + (y1 - y0) // 2), fill="#C9D6E3")
    # desert dune
    dune_y = y0 + int((y1 - y0) * 0.55)
    draw.polygon(
        [
            (x0 + 8, y1 - 8),
            (x0 + 8, dune_y),
            (x0 + (x1 - x0) // 3, dune_y - 20),
            (x0 + 2 * (x1 - x0) // 3, dune_y + 10),
            (x1 - 8, dune_y - 8),
            (x1 - 8, y1 - 8),
        ],
        fill="#D4B896",
    )
    # little prince + fox dots
    px = x0 + (x1 - x0) // 2 - 30
    py = dune_y - 10
    draw.ellipse((px - 14, py - 40, px + 14, py - 12), fill="#F2C4A0")
    draw.ellipse((px - 18, py - 12, px + 18, py + 40), fill="#2F5D50")
    fx = px + 50
    draw.ellipse((fx - 16, py + 10, fx + 16, py + 36), fill="#C45C26")
    draw.ellipse((fx - 10, py - 2, fx + 10, py + 16), fill="#C45C26")
    # caption plate
    rr(draw, (x0 + 14, y1 - 48, x1 - 14, y1 - 16), 8, "#F5EFE3", "#8B7355")
    txt(draw, ((x0 + x1) // 2, y1 - 32), f"{book}  ·  {caption}", font(11, True), INK, anchor="mm")
    source_chip(draw, (x0 + 14, y0 + 14), source, "novel")


def draw_library_scene(draw: ImageDraw.ImageDraw, box: tuple[int, int, int, int]):
    """Fallback vignette — prefer film/novel helpers in course frames."""
    draw_film_still(draw, box)


def draw_word_card(
    draw: ImageDraw.ImageDraw,
    box: tuple[int, int, int, int],
    word: str,
    gloss: str,
    accent: str,
    glyph: str,
):
    x0, y0, x1, y1 = box
    soft = {
        MINT: TEAL_SOFT,
        GREEN: GREEN_SOFT,
        AMBER: AMBER_SOFT,
        LILAC: LILAC_SOFT,
        CORAL: CORAL_SOFT,
        BLUE: "#1C2A3A",
    }.get(accent, SOFT)
    rr(draw, box, 14, soft, accent, 2)
    # glyph circle
    gx, gy = x0 + 36, (y0 + y1) // 2
    draw.ellipse((gx - 22, gy - 22, gx + 22, gy + 22), fill=CARD, outline=accent, width=2)
    txt(draw, (gx, gy), glyph, font(16, True), accent, anchor="mm")
    txt(draw, (x0 + 70, y0 + 22), word, font(18, True), TEXT, anchor="lm")
    txt(draw, (x0 + 70, y0 + 48), gloss, font(12), MUTED, anchor="lm")


def draw_sentence_strip(
    draw: ImageDraw.ImageDraw,
    box: tuple[int, int, int, int],
    sentence: str,
    highlight: str | None = None,
):
    x0, y0, x1, y1 = box
    rr(draw, box, 14, TEAL_SOFT, TEAL, 2)
    txt(draw, (x0 + 16, y0 + 14), "例句画面", font(11, True), TEAL)
    # word chips
    words = sentence.split()
    x = x0 + 16
    y = y0 + 40
    for w in words:
        ww = max(36, len(w) * 11 + 16)
        hot = highlight is not None and highlight.lower() in w.lower()
        rr(draw, (x, y, x + ww, y + 34), 10, GREEN_SOFT if hot else CARD, GREEN if hot else BORDER)
        txt(draw, (x + ww // 2, y + 17), w, font(14, True), MINT if hot else TEXT, anchor="mm")
        x += ww + 8
        if x > x1 - 80:
            x = x0 + 16
            y += 42


def draw_right_rail(
    draw: ImageDraw.ImageDraw,
    *,
    dh_speaking: bool = True,
    cam_hint: str = "本机摄像头",
    mic_active: bool = False,
    score_hint: str | None = None,
):
    rx0, rx1 = 716, 1008
    rr(draw, (rx0, 64, rx1, 300), 16, CORAL_SOFT, BORDER, 2)
    txt(draw, (rx0 + 14, 80), "数字人 · 小爱", font(12, True), CORAL)
    if dh_speaking:
        rr(draw, (rx1 - 78, 72, rx1 - 14, 94), 8, CORAL)
        txt(draw, (rx1 - 46, 83), "讲解中", font(10, True), "#FFFFFF", anchor="mm")
    cx, cy, r = (rx0 + rx1) // 2, 190, 58
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=SOFT, outline=CORAL, width=3)
    txt(draw, (cx, cy), "小爱", font(20, True), CORAL, anchor="mm")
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
    cx2, cy2 = (rx0 + rx1) // 2, 430
    draw.ellipse((cx2 - 36, cy2 - 70, cx2 + 36, cy2 - 0), fill=SOFT, outline=BLUE, width=2)
    draw.ellipse((cx2 - 55, cy2 + 10, cx2 + 55, cy2 + 90), fill=SOFT, outline=BLUE, width=2)
    draw.rectangle((rx0 + 2, 520, rx1 - 2, 558), fill=CAM)
    txt(draw, (cx2, 536), cam_hint, font(12, True), MUTED, anchor="mm")
    if score_hint:
        txt(draw, (cx2, 500), score_hint, font(12, True), AMBER, anchor="mm")


def bottom_dock(draw: ImageDraw.ImageDraw, primary: str, secondary: str = "退出课堂", tertiary: str | None = None):
    rr(draw, (16, 576, W - 16, 624), 14, CARD, BORDER)
    txt(draw, (36, 600), secondary, font(13, True), MUTED, anchor="lm")
    if tertiary:
        rr(draw, (160, 588, 280, 612), 10, SOFT, BORDER)
        txt(draw, (220, 600), tertiary, font(12, True), TEXT, anchor="mm")
    rr(draw, (W - 220, 586, W - 32, 614), 12, CORAL)
    txt(draw, (W - 126, 600), primary, font(13, True), "#FFFFFF", anchor="mm")


KINDS = [
    ("讲解", MINT),
    ("跟读", GREEN),
    ("讲解", MINT),
    ("练习", AMBER),
    ("小结", LILAC),
]


# ── Frames ─────────────────────────────────────────────────────────────

def frame_01_lobby() -> Image.Image:
    img, draw = base()
    top_bar(draw, "今日 AI 直播课 · 借还书", "准备中", live=False)
    stage_chrome(draw, "预告", TEAL, "课程大屏 · 配图来自真实素材")

    txt(draw, (36, 112), "配图从哪来？", font(18, True), TEXT)
    txt(draw, (36, 140), "跟你学过的内容对齐：看过的片取截图，读过的书搜插图", font(12), MUTED)

    # two source cards
    draw_film_still(
        draw,
        (36, 168, 350, 340),
        title="你看过的 · TED",
        tc="00:03:12",
        subtitle="I'd like to borrow…",
        source="影视截图",
    )
    draw_novel_art(
        draw,
        (366, 168, 680, 340),
        book="《小王子》",
        caption="插图检索示意",
        source="小说插图",
    )

    # source rules strip
    rr(draw, (36, 356, 680, 420), 12, CARD, BORDER)
    txt(draw, (52, 378), "影视课", font(13, True), BLUE)
    txt(draw, (120, 378), "抽帧进大屏当板书 · 上课中不跳回原片", font(12), MUTED, anchor="lm")
    txt(draw, (52, 402), "小说课", font(13, True), LILAC)
    txt(draw, (120, 402), "检索插图进大屏 · 同样只留在课堂里", font(12), MUTED, anchor="lm")

    # short timeline
    titles = [("讲解", MINT), ("跟读", GREEN), ("练习", AMBER), ("小结", LILAC)]
    x = 36
    for lab, col in titles:
        rr(draw, (x, 440, x + 150, 484), 10, SOFT, col)
        txt(draw, (x + 75, 462), lab, font(13, True), col, anchor="mm")
        x += 162

    draw_right_rail(draw, dh_speaking=False, cam_hint="检查摄像头与麦克风")
    bottom_dock(draw, "进入直播课堂", "稍后", "额度 2/3")
    return img


def frame_02_explain() -> Image.Image:
    """影视素材课：大屏主视觉 = 用户看过的截图。"""
    img, draw = base()
    top_bar(draw, "基础课 · 借还书", "1 / 5")
    stage_chrome(draw, "讲解", MINT, "课程大屏 · 影视截图")
    progress_pills(draw, 108, KINDS, 0)

    draw_film_still(
        draw,
        (36, 144, 420, 360),
        title="Friends · S02E05",
        tc="00:12:34",
        subtitle="Can I borrow this?",
        source="来自你看过的影视截图",
    )
    txt(draw, (36, 378), "截图只作课堂板书画面 · 不能点进原片", font(11), MUTED)

    txt(draw, (440, 148), "认识 borrow", font(18, True), TEXT)
    draw_word_card(draw, (440, 184, 680, 250), "borrow", "借入（从片中情景）", MINT, "借")
    draw_word_card(draw, (440, 264, 680, 330), "return", "归还（下一幕同片源）", GREEN, "还")
    rr(draw, (440, 348, 680, 400), 10, TEAL_SOFT, TEAL)
    txt(draw, (560, 374), "课堂画面 · 不跳转原片", font(11, True), TEAL, anchor="mm")

    draw_sentence_strip(
        draw,
        (36, 410, 680, 490),
        "Can I borrow this book?",
        highlight="borrow",
    )
    stage_transport(draw)
    draw_right_rail(draw, dh_speaking=True, cam_hint="听讲中 · 摄像头待命")
    bottom_dock(draw, "下一幕 · 跟读", "退出课堂", "重播本幕")
    return img


def frame_02b_novel_explain() -> Image.Image:
    """小说课：大屏主视觉 = 检索到的小说插图。"""
    img, draw = base()
    top_bar(draw, "阅读伴学 · 小王子", "1 / 4")
    stage_chrome(draw, "讲解", LILAC, "课程大屏 · 小说插图")
    progress_pills(draw, 108, [("讲解", LILAC), ("跟读", GREEN), ("练习", AMBER), ("小结", LILAC)], 0)

    draw_novel_art(
        draw,
        (36, 144, 420, 400),
        book="《小王子》",
        caption="插画检索 · 狐狸与麦田",
        source="来自小说插图检索",
    )
    txt(draw, (440, 160), "认识 tame", font(18, True), TEXT)
    txt(draw, (440, 192), "「驯服」——建立联系", font(13), MUTED)
    draw_word_card(draw, (440, 230, 680, 300), "tame", "驯服；建立联系", LILAC, "驯")
    rr(draw, (440, 320, 680, 400), 12, LILAC_SOFT, LILAC)
    txt(draw, (560, 348), "插图按书名+情节检索", font(12, True), LILAC, anchor="mm")
    txt(draw, (560, 374), "优先公版/授权图源", font(11), MUTED, anchor="mm")

    rr(draw, (36, 420, 680, 490), 12, CARD, BORDER)
    txt(draw, (52, 448), "You become responsible, forever, for what you have tamed.", font(13, True), TEXT)
    txt(draw, (52, 472), "配图 = 检索插图，不是 AI 乱画场景", font(11), MUTED)

    draw_right_rail(draw, dh_speaking=True, cam_hint="听讲中")
    bottom_dock(draw, "下一幕 · 跟读", "退出课堂", "换一张插图")
    return img


def frame_03_shadow() -> Image.Image:
    img, draw = base()
    top_bar(draw, "基础课 · 借还书", "2 / 5")
    stage_chrome(draw, "跟读", GREEN, "课程大屏 · 影视截图+字幕")
    progress_pills(draw, 108, KINDS, 1)

    # still as hero for shadowing
    rr(draw, (36, 144, 680, 300), 16, "#121820", TEAL, 2)
    draw_film_still(
        draw,
        (48, 156, 320, 288),
        title="Friends · S02E05",
        tc="00:12:34",
        subtitle="Can I borrow this?",
        source="影视截图",
    )
    txt(draw, (340, 175), "跟片中这句", font(13, True), GREEN)
    txt(draw, (340, 210), "Can I borrow this?", font(22, True), TEXT)
    txt(draw, (340, 248), "看截图口型 · 右下出镜", font(13), MUTED)
    txt(draw, (340, 276), "截图当板书 · 不跳原片", font(11), MUTED)

    # word score row with mini pictograms
    chips = [
        ("Lena", GREEN, "人"),
        ("borrows", CORAL, "借"),
        ("a", GREEN, "a"),
        ("book", AMBER, "书"),
        ("library", GREEN, "馆"),
    ]
    x = 36
    for w, c, g in chips:
        rr(draw, (x, 320, x + 120, 390), 12, CARD, c)
        draw.ellipse((x + 42, 330, x + 78, 366), fill=SOFT, outline=c, width=2)
        txt(draw, (x + 60, 348), g, font(12, True), c, anchor="mm")
        txt(draw, (x + 60, 376), w, font(12, True), TEXT, anchor="mm")
        x += 130

    rr(draw, (36, 410, 680, 490), 14, GREEN_SOFT, GREEN)
    txt(draw, (56, 438), "按住右下麦克风跟读 · 松手送评（腾讯 SOE）", font(14, True), TEXT)
    txt(draw, (56, 468), "提示：borrows 重音在前 · /ˈbɒr.əʊz/", font(12), MUTED)

    stage_transport(draw)
    draw_right_rail(draw, dh_speaking=False, cam_hint="出镜跟读中", mic_active=True, score_hint="本句 78 · 再试")
    draw.ellipse((840, 470, 900, 530), fill=CORAL)
    txt(draw, (870, 500), "●", font(22, True), "#FFFFFF", anchor="mm")
    bottom_dock(draw, "下一幕", "退出课堂", "听示范")
    return img


def frame_04_quiz() -> Image.Image:
    img, draw = base()
    top_bar(draw, "基础课 · 借还书", "4 / 5")
    stage_chrome(draw, "练习", AMBER, "课程大屏 · 图文互动题")
    progress_pills(draw, 108, KINDS, 3)

    # stem = film still from watched media
    draw_film_still(
        draw,
        (36, 144, 300, 300),
        title="Friends · S02E05",
        tc="00:12:40",
        subtitle="____ this book?",
        source="影视截图出题",
    )

    txt(draw, (320, 160), "选对用法", font(22, True), TEXT)
    txt(draw, (320, 198), "Can I ____ this book?", font(15), MUTED)
    txt(draw, (320, 228), "看左帧：角色正伸手拿书", font(12), MUTED)

    opts = [
        ("A", "borrows", "借入", True, "借"),
        ("B", "returns", "归还", False, "还"),
        ("C", "recommends", "推荐", False, "荐"),
        ("D", "lends", "借出", False, "出"),
    ]
    # 2x2 illustrated choices
    positions = [(36, 320), (358, 320), (36, 410), (358, 410)]
    for (letter, word, gloss, ok, gly), (x, y) in zip(opts, positions):
        fill = GREEN_SOFT if ok else CARD
        outline = GREEN if ok else BORDER
        rr(draw, (x, y, x + 300, y + 78), 14, fill, outline, 2)
        draw.ellipse((x + 16, y + 18, x + 60, y + 62), fill=SOFT if not ok else GREEN)
        txt(draw, (x + 38, y + 40), gly if not ok else "✓", font(16, True), TEXT if not ok else "#0A0A0A", anchor="mm")
        txt(draw, (x + 76, y + 30), f"{letter}.  {word}", font(16, True), TEXT, anchor="lm")
        txt(draw, (x + 76, y + 56), gloss, font(12), MUTED, anchor="lm")

    draw_right_rail(draw, dh_speaking=True, cam_hint="答题中")
    rr(draw, (930, 72, 994, 94), 8, AMBER)
    txt(draw, (962, 83), "候场", font(10, True), "#1A1A1A", anchor="mm")
    bottom_dock(draw, "下一幕 · 小结", "退出课堂")
    return img


def frame_05_summary() -> Image.Image:
    img, draw = base()
    top_bar(draw, "基础课 · 借还书", "5 / 5", live=False)
    stage_chrome(draw, "小结", LILAC, "课程大屏 · 图文回顾")
    progress_pills(draw, 108, KINDS, 4)

    txt(draw, (36, 144), "今天带走三张词卡", font(20, True), TEXT)
    txt(draw, (280, 148), "配图仍挂回片源截图 / 小说插图", font(11), MUTED)

    # three illustrated poster cards
    posters = [
        ("borrow", "借入", MINT, "借", "Friends 截图"),
        ("return", "归还", GREEN, "还", "同片下一帧"),
        ("recommend", "推荐", LILAC, "荐", "可换小说插图"),
    ]
    x = 36
    for word, gloss, col, gly, tip in posters:
        soft = {MINT: TEAL_SOFT, GREEN: GREEN_SOFT, LILAC: LILAC_SOFT}[col]
        rr(draw, (x, 180, x + 200, 420), 16, soft, col, 2)
        # poster art
        rr(draw, (x + 16, 196, x + 184, 300), 12, CARD)
        draw.ellipse((x + 70, 220, x + 130, 280), fill=SOFT, outline=col, width=3)
        txt(draw, (x + 100, 250), gly, font(22, True), col, anchor="mm")
        txt(draw, (x + 100, 330), word, font(18, True), TEXT, anchor="mm")
        txt(draw, (x + 100, 362), gloss, font(14, True), col, anchor="mm")
        txt(draw, (x + 100, 392), tip, font(11), MUTED, anchor="mm")
        x += 220

    rr(draw, (36, 440, 680, 490), 12, SOFT)
    txt(draw, (358, 465), "跟读 86 · 练习 1/1 · 直播 6:12 · 额度 −1（剩 1/3）", font(13, True), TEXT, anchor="mm")

    draw_right_rail(draw, dh_speaking=False, cam_hint="本课完成")
    bottom_dock(draw, "结束直播课", "再听一遍", "回到伴学")
    return img


def frame_06_phone_hint() -> Image.Image:
    pw, ph = 390, 844
    img = Image.new("RGB", (pw, ph), hex_rgb(BG))
    draw = ImageDraw.Draw(img)
    rr(draw, (16, 48, 374, 100), 12, CARD, BORDER)
    txt(draw, (28, 74), "AI 直播课", font(16, True), TEXT, anchor="lm")
    txt(draw, (358, 74), "竖屏提示", font(12), MUTED, anchor="rm")

    rr(draw, (16, 120, 374, 430), 16, STAGE, BORDER)
    draw_library_scene(draw, (40, 148, 350, 310))
    txt(draw, (195, 340), "请横屏上课", font(18, True), TEXT, anchor="mm")
    txt(draw, (195, 370), "左：图文课程大屏", font(12), MINT, anchor="mm")
    txt(draw, (195, 394), "右上数字人 · 右下你的摄像头", font(12), MUTED, anchor="mm")
    rr(draw, (70, 460, 320, 510), 14, CORAL)
    txt(draw, (195, 485), "旋转设备进入直播课", font(13, True), "#FFFFFF", anchor="mm")

    rr(draw, (16, 540, 374, 720), 14, CARD, BORDER)
    txt(draw, (28, 560), "布局预览（图文大屏）", font(12, True), MUTED)
    rr(draw, (28, 586, 250, 700), 8, STAGE)
    # tiny books decoration
    for i, col in enumerate(["#C45C4A", "#4A7C59", "#3D5A80", "#E09F3E"]):
        draw.rectangle((40 + i * 22, 610, 56 + i * 22, 650), fill=col)
    txt(draw, (139, 670), "图文课件", font(12, True), MINT, anchor="mm")
    rr(draw, (262, 586, 362, 636), 8, CORAL_SOFT)
    txt(draw, (312, 611), "数字人", font(10, True), CORAL, anchor="mm")
    rr(draw, (262, 648, 362, 700), 8, CAM)
    txt(draw, (312, 674), "摄像头", font(10, True), BLUE, anchor="mm")
    txt(draw, (195, 780), "Pad / 横屏为正式上课形态", font(12), MUTED, anchor="mm")
    return img


FRAMES = [
    ("01_lobby", "01 进房 · 配图来源说明", frame_01_lobby),
    ("02_explain_film", "02 讲解 · 影视截图大屏", frame_02_explain),
    ("02b_explain_novel", "02b 讲解 · 小说插图大屏", frame_02b_novel_explain),
    ("03_shadow_live", "03 跟读 · 截图+字幕", frame_03_shadow),
    ("04_quiz_live", "04 练习 · 截图出题", frame_04_quiz),
    ("05_summary_live", "05 小结 · 词卡带走", frame_05_summary),
    ("06_phone_rotate", "06 竖屏提示", frame_06_phone_hint),
]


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
                ],
            }
        )
        x += fw + 40
    return {"version": "2.25", "children": children}


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    meta: list[tuple[str, str, int, int]] = []
    for slug, title, fn in FRAMES:
        img = fn()
        path = EXPORT / f"{slug}.png"
        img.save(path, "PNG")
        meta.append((slug, title, img.width, img.height))
        print(f"wrote {path}")

    PEN_PATH.write_text(json.dumps(build_pen(meta), ensure_ascii=False, indent=2), encoding="utf-8")
    lines = [
        "# AI 课程 · 直播课（配图来源约定）",
        "",
        "左：课程大屏 · 右上数字人 · 右下摄像头。",
        "",
        "## 配图来源（产品约定）",
        "",
        "- **影视课**：取自用户看过/导入素材的**截图**作课堂板书；**上课中不能跳回原片**。",
        "- **小说课**：按书名/情节**检索插图**进大屏；同样只留在课堂，不外跳。",
        "- 体验对齐真正上课**：幕次前进/跟读/练习，而不是回去刷片。",
        "",
        "源：`apps/mobile/design/ai_course_liveclass.pen`",
        "",
        "| 帧 | 文件 | 说明 |",
        "|----|------|------|",
    ]
    for slug, title, _, _ in meta:
        lines.append(f"| {slug.split('_', 1)[0]} | `{slug}.png` | {title} |")
    lines += ["", "**待用户确认后再改 Flutter。**", ""]
    (EXPORT / "README.md").write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {PEN_PATH}")


if __name__ == "__main__":
    main()

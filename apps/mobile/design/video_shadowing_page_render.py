"""Design-only: video 跟读页 (录评入口) — .pen JSON + dark PNG exports.

Pencil MCP unavailable in this session; this script is the fidelity stand-in.
Tokens match AppDesignTokens dark: softWhite canvas / appWhite cards.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
EXPORT = ROOT / "exports" / "video-shadowing"
PEN_PATH = ROOT / "video_shadowing_page.pen"

W, H = 390, 844

# AppDesignTokens dark
SOFT = "#1A1C20"
CARD = "#22252E"
CARD2 = "#2A2E38"
BORDER = "#343845"
TEXT = "#F3F4F6"
MUTED = "#9AA0AE"
GREEN = "#58CC02"
GREEN_DK = "#46A302"
CORAL = "#F26D5B"
BLUE = "#1CB0F6"
ORANGE = "#FF9600"
OWN = "#FFB878"
DANGER = "#B42318"
VIDEO = "#0E1014"
STATUS = "#12141A"


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore


def font(size: int, bold: bool = False):
    candidates = [
        "C:/Windows/Fonts/msyhbd.ttc" if bold else "C:/Windows/Fonts/msyh.ttc",
        "C:/Windows/Fonts/segoeuib.ttf" if bold else "C:/Windows/Fonts/segoeui.ttf",
    ]
    for path in candidates:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def rr(draw: ImageDraw.ImageDraw, box, r, fill, outline=None, width=1):
    draw.rounded_rectangle(
        box, radius=r, fill=hex_rgb(fill) if isinstance(fill, str) else fill,
        outline=hex_rgb(outline) if outline else None, width=width,
    )


def tx(draw, xy, s, f, fill, anchor=None):
    draw.text(xy, s, font=f, fill=hex_rgb(fill), anchor=anchor)


def status_bar(draw, y0=0):
    rr(draw, (0, y0, W, y0 + 44), 0, STATUS)
    tx(draw, (20, y0 + 22), "9:41", font(14, True), TEXT, anchor="lm")
    tx(draw, (W - 20, y0 + 22), "●●●  LTE", font(11), MUTED, anchor="rm")


def phone(base_fill=SOFT) -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGB", (W, H), hex_rgb(base_fill))
    draw = ImageDraw.Draw(img)
    status_bar(draw)
    return img, draw


def caption(draw, y, lines: list[str]):
    f = font(10)
    for i, line in enumerate(lines):
        tx(draw, (W // 2, y + i * 14), line, f, MUTED, anchor="mm")


# ---------- Frame 01: clean player + 录评 ----------
def frame_01_player_clean():
    img, d = phone()
    # top bar
    tx(d, (16, 58), "‹", font(22, True), TEXT, anchor="lm")
    tx(d, (W // 2, 58), "Friends S01E01", font(14, True), TEXT, anchor="mm")
    tx(d, (W - 16, 58), "精听", font(12, True), GREEN, anchor="rm")

    # video
    rr(d, (0, 76, W, 300), 0, VIDEO)
    # faux scene
    rr(d, (40, 120, W - 40, 250), 12, "#1A2430")
    tx(d, (W // 2, 175), "▶  画面区（干净）", font(15, True), MUTED, anchor="mm")
    tx(d, (W // 2, 200), "字幕叠层仅当前句", font(12), MUTED, anchor="mm")
    # on-video subtitle (minimal)
    rr(d, (48, 258, W - 48, 288), 8, "#000000AA")
    tx(d, (W // 2, 273), "Could you be any more sarcastic?", font(12, True), TEXT, anchor="mm")

    # progress
    y = 312
    rr(d, (16, y, W - 16, y + 4), 2, BORDER)
    rr(d, (16, y, 140, y + 4), 2, CORAL)
    tx(d, (16, y + 16), "02:14", font(10), MUTED, anchor="lm")
    tx(d, (W - 16, y + 16), "21:40", font(10), MUTED, anchor="rm")

    # transport: 录评 highlighted
    y = 350
    icons = [
        ("🎙", "录评", CORAL, True),
        ("⏮", "上一句", MUTED, False),
        ("▶", "播放", GREEN, False),
        ("⏭", "下一句", MUTED, False),
        ("⚙", "设置", MUTED, False),
    ]
    gap = W // 5
    for i, (ic, label, color, hi) in enumerate(icons):
        cx = gap // 2 + i * gap
        if hi:
            rr(d, (cx - 28, y - 6, cx + 28, y + 46), 14, "#3D2A28")
        if label == "播放":
            rr(d, (cx - 26, y, cx + 26, y + 40), 12, GREEN)
            tx(d, (cx, y + 20), "▶", font(16, True), "#111111", anchor="mm")
        else:
            tx(d, (cx, y + 10), "●", font(14), color, anchor="mm")
            tx(d, (cx, y + 32), label, font(10, True if hi else False), color, anchor="mm")

    # tools row
    y = 410
    for i, lab in enumerate(["复读", "AB", "字幕", "遮", "1.0x"]):
        x0 = 16 + i * 72
        rr(d, (x0, y, x0 + 64, y + 28), 8, CARD2, BORDER)
        tx(d, (x0 + 32, y + 14), lab, font(11), MUTED, anchor="mm")

    # subtitle list (clean — no score/wave clutter)
    y = 456
    tx(d, (16, y), "字幕", font(13, True), TEXT, anchor="lm")
    tx(d, (W - 16, y), "双语 · 点词", font(11), MUTED, anchor="rm")
    y = 478
    lines = [
        (False, "02:08", "There's nothing to tell."),
        (True, "02:14", "Could you be any more sarcastic?"),
        (False, "02:18", "I don't think so."),
        (False, "02:22", "You're overreacting."),
    ]
    for active, t, en in lines:
        bg = "#1E3A28" if active else CARD
        rr(d, (12, y, W - 12, y + 58), 12, bg, GREEN if active else BORDER)
        tx(d, (24, y + 14), t, font(10), MUTED, anchor="lm")
        tx(d, (24, y + 34), en, font(13, True if active else False), TEXT, anchor="lm")
        if active:
            tx(d, (W - 24, y + 29), "当前", font(10, True), GREEN, anchor="rm")
        y += 66

    caption(d, H - 36, ["01 播放器 · 字幕区保持干净 · 录评入口高亮"])
    return img


# ---------- Frame 02: 录评 → 模式选择 ----------
def frame_02_entry_sheet():
    img, d = phone()
    # dimmed player behind
    rr(d, (0, 44, W, H), 0, "#0C0D10")
    tx(d, (W // 2, 160), "播放器（变暗）", font(13), MUTED, anchor="mm")
    rr(d, (48, 200, W - 48, 240), 8, "#00000088")
    tx(d, (W // 2, 220), "Could you be any more sarcastic?", font(12), MUTED, anchor="mm")

    # sheet
    sheet_top = 360
    rr(d, (0, sheet_top, W, H), 28, CARD)
    # handle
    rr(d, (W // 2 - 22, sheet_top + 10, W // 2 + 22, sheet_top + 16), 3, BORDER)
    tx(d, (20, sheet_top + 40), "录评", font(20, True), TEXT, anchor="lm")
    tx(d, (20, sheet_top + 68), "选一种练习方式，进入专用页；字幕列表不再堆评分。", font(12), MUTED, anchor="lm")

    # option 跟读
    y = sheet_top + 100
    rr(d, (16, y, W - 16, y + 96), 16, "#1E3A28", GREEN)
    rr(d, (28, y + 22, 72, y + 66), 12, GREEN)
    tx(d, (50, y + 44), "跟", font(16, True), "#111111", anchor="mm")
    tx(d, (88, y + 34), "跟读", font(17, True), TEXT, anchor="lm")
    tx(d, (88, y + 60), "逐句录音 · 自动评分 · 词级反馈", font(12), MUTED, anchor="lm")
    tx(d, (W - 28, y + 48), "›", font(22), GREEN, anchor="rm")

    # option 配音
    y = sheet_top + 212
    rr(d, (16, y, W - 16, y + 96), 16, CARD2, BORDER)
    rr(d, (28, y + 22, 72, y + 66), 12, "#3D2A28")
    tx(d, (50, y + 44), "配", font(16, True), CORAL, anchor="mm")
    tx(d, (88, y + 34), "配音", font(17, True), TEXT, anchor="lm")
    tx(d, (88, y + 60), "A–B 片段 · 叠录音 · 可分享", font(12), MUTED, anchor="lm")
    tx(d, (W - 28, y + 48), "›", font(22), MUTED, anchor="rm")

    tx(d, (W // 2, H - 48), "取消，返回播放器", font(13, True), MUTED, anchor="mm")
    caption(d, H - 24, ["02 录评入口 · 跟读 / 配音"])
    return img


# ---------- Frame 03: 跟读页 ready ----------
def frame_03_shadowing_ready():
    img, d = phone()
    # nav
    tx(d, (16, 58), "‹ 返回播放", font(13, True), MUTED, anchor="lm")
    tx(d, (W // 2, 58), "跟读", font(16, True), TEXT, anchor="mm")
    tx(d, (W - 16, 58), "第 12 句", font(11), MUTED, anchor="rm")

    # mode segmented
    y = 84
    rr(d, (16, y, W - 16, y + 40), 12, CARD2)
    rr(d, (20, y + 4, W // 2 - 4, y + 36), 10, GREEN)
    tx(d, ((16 + W // 2) // 2 + 2, y + 20), "跟读", font(13, True), "#111111", anchor="mm")
    tx(d, ((W // 2 + W - 16) // 2, y + 20), "配音", font(13, True), MUTED, anchor="mm")

    # mini video context (not occupying subtitle list)
    y = 140
    rr(d, (16, y, W - 16, y + 110), 14, VIDEO, BORDER)
    tx(d, (W // 2, y + 42), "原声预览条", font(12), MUTED, anchor="mm")
    tx(d, (W // 2, y + 66), "02:14 – 02:17  ·  可点听原声", font(11), MUTED, anchor="mm")
    rr(d, (W - 56, y + 16, W - 28, y + 44), 14, "#00000088")
    tx(d, (W - 42, y + 30), "🔊", font(12), TEXT, anchor="mm")

    # sentence card
    y = 268
    rr(d, (16, y, W - 16, y + 150), 16, CARD, BORDER)
    tx(d, (28, y + 18), "参考句", font(11, True), GREEN, anchor="lm")
    tx(d, (28, y + 48), "Could you be any", font(18, True), TEXT, anchor="lm")
    tx(d, (28, y + 76), "more sarcastic?", font(18, True), TEXT, anchor="lm")
    tx(d, (28, y + 112), "你还能更讽刺一点吗？", font(13), MUTED, anchor="lm")
    tx(d, (W - 28, y + 18), "影子跟读 ▾", font(11), MUTED, anchor="rm")

    # hint
    y = 432
    tx(d, (W // 2, y), "跟着原声同步说 · 停录后自动评分", font(12), MUTED, anchor="mm")

    # primary mic
    y = 470
    # ring
    d.ellipse((W // 2 - 46, y, W // 2 + 46, y + 92), fill=hex_rgb(GREEN_DK))
    d.ellipse((W // 2 - 40, y + 6, W // 2 + 40, y + 86), fill=hex_rgb(GREEN))
    tx(d, (W // 2, y + 46), "🎙", font(28), "#111111", anchor="mm")
    tx(d, (W // 2, y + 108), "按住/点击开始跟读", font(12, True), TEXT, anchor="mm")

    # side controls
    y = 610
    for cx, lab, ic in [(70, "上一句", "‹"), (195, "听原声", "♪"), (320, "下一句", "›")]:
        rr(d, (cx - 42, y, cx + 42, y + 44), 12, CARD2, BORDER)
        tx(d, (cx, y + 22), f"{ic} {lab}", font(11, True), MUTED, anchor="mm")

    # secondary row (collapsed until score)
    y = 676
    rr(d, (16, y, W - 16, y + 72), 14, CARD)
    tx(d, (28, y + 22), "评分与配音操作会留在本页", font(12, True), TEXT, anchor="lm")
    tx(d, (28, y + 46), "不回写到播放器字幕列表", font(11), MUTED, anchor="lm")

    # home indicator
    rr(d, (W // 2 - 48, H - 18, W // 2 + 48, H - 12), 3, BORDER)
    caption(d, H - 36, ["03 跟读页 · 就绪（暗色）"])
    return img


# ---------- Frame 04: scored ----------
def frame_04_shadowing_scored():
    img, d = phone()
    tx(d, (16, 58), "‹ 返回播放", font(13, True), MUTED, anchor="lm")
    tx(d, (W // 2, 58), "跟读", font(16, True), TEXT, anchor="mm")
    tx(d, (W - 16, 58), "第 12 句", font(11), MUTED, anchor="rm")

    y = 84
    rr(d, (16, y, W - 16, y + 40), 12, CARD2)
    rr(d, (20, y + 4, W // 2 - 4, y + 36), 10, GREEN)
    tx(d, ((16 + W // 2) // 2 + 2, y + 20), "跟读", font(13, True), "#111111", anchor="mm")
    tx(d, ((W // 2 + W - 16) // 2, y + 20), "配音", font(13, True), MUTED, anchor="mm")

    # score hero
    y = 140
    rr(d, (16, y, W - 16, y + 150), 16, CARD, BORDER)
    # ring
    d.ellipse((28, y + 28, 120, y + 120), outline=hex_rgb(BORDER), width=8)
    d.arc((28, y + 28, 120, y + 120), start=-90, end=210, fill=hex_rgb(GREEN), width=8)
    tx(d, (74, y + 68), "86", font(28, True), TEXT, anchor="mm")
    tx(d, (74, y + 96), "匹配分", font(10), MUTED, anchor="mm")
    tx(d, (140, y + 40), "很棒，节奏接近原声", font(14, True), TEXT, anchor="lm")
    tx(d, (140, y + 68), "准确 88 · 流利 84 · 完整 90", font(11), MUTED, anchor="lm")
    # chips
    chips = [("正确", GREEN), ("读错", CORAL), ("漏读", ORANGE), ("增读", BLUE)]
    x = 140
    for lab, c in chips:
        rr(d, (x, y + 100, x + 48, y + 124), 8, CARD2, c)
        tx(d, (x + 24, y + 112), lab, font(9, True), c, anchor="mm")
        x += 54

    # marked sentence
    y = 308
    rr(d, (16, y, W - 16, y + 100), 14, CARD)
    tx(d, (28, y + 16), "词级反馈", font(11, True), MUTED, anchor="lm")
    words = [
        ("Could", GREEN), ("you", GREEN), ("be", GREEN),
        ("any", ORANGE), ("more", GREEN), ("sarcastic?", CORAL),
    ]
    x, yy = 28, y + 48
    for w, c in words:
        tw = 10 + len(w) * 8
        rr(d, (x, yy, x + tw, yy + 28), 8, CARD2, c)
        tx(d, (x + tw // 2, yy + 14), w, font(11, True), TEXT, anchor="mm")
        x += tw + 6
        if x > W - 60:
            x = 28
            yy += 36

    # waveform compare compact
    y = 424
    rr(d, (16, y, W - 16, y + 72), 12, CARD2)
    tx(d, (28, y + 14), "波形对照", font(10, True), MUTED, anchor="lm")
    tx(d, (W - 28, y + 14), "原声 / 我的", font(10), OWN, anchor="rm")
    # fake waves
    import math
    for i in range(48):
        x = 28 + i * 7
        h1 = 8 + int(10 * abs(math.sin(i * 0.35)))
        h2 = 6 + int(12 * abs(math.sin(i * 0.42 + 0.5)))
        d.rectangle((x, y + 50 - h1, x + 3, y + 50), fill=hex_rgb(GREEN))
        d.rectangle((x + 3, y + 50, x + 6, y + 50 + h2), fill=hex_rgb(OWN))

    # actions
    y = 516
    actions = [("重录", CARD2), ("配音回放", CARD2), ("下一句", GREEN)]
    bw = (W - 40 - 16) // 3
    x = 16
    for lab, bg in actions:
        rr(d, (x, y, x + bw, y + 44), 12, bg, BORDER if bg != GREEN else None)
        fg = "#111111" if bg == GREEN else TEXT
        tx(d, (x + bw // 2, y + 22), lab, font(13, True), fg, anchor="mm")
        x += bw + 8

    y = 580
    rr(d, (16, y, W - 16, y + 52), 12, CARD)
    tx(d, (28, y + 26), "发布到社区 · 分享朋友圈 · 详细评测", font(12), MUTED, anchor="lm")

    # mic smaller for re-record affordance
    y = 660
    d.ellipse((W // 2 - 28, y, W // 2 + 28, y + 56), fill=hex_rgb(GREEN))
    tx(d, (W // 2, y + 28), "🎙", font(18), "#111111", anchor="mm")
    tx(d, (W // 2, y + 72), "再跟一遍", font(11), MUTED, anchor="mm")

    rr(d, (W // 2 - 48, H - 18, W // 2 + 48, H - 12), 3, BORDER)
    caption(d, H - 36, ["04 跟读页 · 评分反馈"])
    return img


# ---------- Frame 05: 配音 mode on same page ----------
def frame_05_dubbing_mode():
    img, d = phone()
    tx(d, (16, 58), "‹ 返回播放", font(13, True), MUTED, anchor="lm")
    tx(d, (W // 2, 58), "配音", font(16, True), TEXT, anchor="mm")
    tx(d, (W - 16, 58), "A–B", font(11), CORAL, anchor="rm")

    y = 84
    rr(d, (16, y, W - 16, y + 40), 12, CARD2)
    rr(d, (W // 2 + 4, y + 4, W - 20, y + 36), 10, CORAL)
    tx(d, ((16 + W // 2) // 2 + 2, y + 20), "跟读", font(13, True), MUTED, anchor="mm")
    tx(d, ((W // 2 + W - 16) // 2, y + 20), "配音", font(13, True), "#111111", anchor="mm")

    y = 140
    rr(d, (16, y, W - 16, y + 64), 14, "#3D2A28", CORAL)
    tx(d, (28, y + 22), "趣配音区间  02:10 – 03:05", font(13, True), TEXT, anchor="lm")
    tx(d, (28, y + 44), "区间内 8 句 · 已配 3 · 改 A–B", font(11), MUTED, anchor="lm")

    y = 220
    rr(d, (16, y, W - 16, y + 120), 16, CARD, BORDER)
    tx(d, (28, y + 18), "当前句 · 待配", font(11, True), CORAL, anchor="lm")
    tx(d, (28, y + 48), "Could you be any more sarcastic?", font(16, True), TEXT, anchor="lm")
    tx(d, (28, y + 84), "录完自动叠到环境音，可整段回放", font(12), MUTED, anchor="lm")

    y = 360
    d.ellipse((W // 2 - 46, y, W // 2 + 46, y + 92), fill=hex_rgb("#8B3A30"))
    d.ellipse((W // 2 - 40, y + 6, W // 2 + 40, y + 86), fill=hex_rgb(CORAL))
    tx(d, (W // 2, y + 46), "🎙", font(28), "#111111", anchor="mm")
    tx(d, (W // 2, y + 108), "录制本句配音", font(12, True), TEXT, anchor="mm")

    y = 500
    for i, (lab, sub) in enumerate([
        ("本句回放", "压低原声 + 我的声"),
        ("整段配音", "按 A–B 连播"),
        ("分享", "朋友圈 / 社区"),
    ]):
        x0 = 16 + i * 122
        rr(d, (x0, y, x0 + 114, y + 64), 12, CARD2, BORDER)
        tx(d, (x0 + 57, y + 22), lab, font(12, True), TEXT, anchor="mm")
        tx(d, (x0 + 57, y + 44), sub, font(9), MUTED, anchor="mm")

    y = 590
    tx(d, (W // 2, y), "配音与跟读共用本页；切换分段即可", font(11), MUTED, anchor="mm")
    tx(d, (W // 2, y + 22), "播放器字幕区始终只显示台词", font(11), MUTED, anchor="mm")

    rr(d, (W // 2 - 48, H - 18, W // 2 + 48, H - 12), 3, BORDER)
    caption(d, H - 36, ["05 同页 · 配音模式"])
    return img


def build_pen_document(exports: dict[str, str]) -> dict:
    """Minimal .pen board listing frames + notes (for future Pencil)."""
    children = []
    x = 0
    for name, title in [
        ("01_player_clean", "01 播放器干净字幕 · 录评入口"),
        ("02_record_entry", "02 录评 → 跟读/配音"),
        ("03_shadowing_ready", "03 跟读页就绪"),
        ("04_shadowing_scored", "04 跟读页评分"),
        ("05_dubbing_mode", "05 配音模式（同页）"),
    ]:
        children.append({
            "type": "frame",
            "id": name,
            "x": x,
            "y": 0,
            "name": title,
            "clip": True,
            "width": 390,
            "height": 844,
            "fill": "$bg",
            "layout": "none",
            "children": [
                {
                    "type": "text",
                    "id": f"{name}_label",
                    "x": 20,
                    "y": 20,
                    "content": title,
                    "fontFamily": "Inter",
                    "fontSize": 14,
                    "fontWeight": "700",
                    "fill": "$ink",
                },
                {
                    "type": "text",
                    "id": f"{name}_hint",
                    "x": 20,
                    "y": 48,
                    "content": f"导出: exports/video-shadowing/{name}.png",
                    "fontFamily": "Inter",
                    "fontSize": 11,
                    "fill": "$muted",
                },
            ],
        })
        x += 430

    children.append({
        "type": "note",
        "id": "design_notes",
        "x": 0,
        "y": 900,
        "name": "Design Notes",
        "width": 640,
        "height": 220,
        "content": (
            "目标：录评入口集成跟读/配音；专用跟读页承载录音·评分·波形；"
            "播放器字幕区保持干净。\n"
            "暗色 token：bg #1A1C20 · card #22252E · ink #F3F4F6 · accent #58CC02 · coral #F26D5B。\n"
            "确认后再改 Flutter：merged_learn_player_chrome / pad_portrait_player_screen / "
            "study_shadowing_tab / pronunciation_assessment_dialog。"
        ),
        "color": "#FEE484",
    })

    return {
        "version": "2.25",
        "children": children,
        "variables": {
            "bg": {"type": "color", "value": SOFT},
            "surface": {"type": "color", "value": CARD},
            "ink": {"type": "color", "value": TEXT},
            "muted": {"type": "color", "value": MUTED},
            "line": {"type": "color", "value": BORDER},
            "accent": {"type": "color", "value": GREEN},
            "coral": {"type": "color", "value": CORAL},
        },
    }


def main():
    EXPORT.mkdir(parents=True, exist_ok=True)
    frames = {
        "01_player_clean": frame_01_player_clean(),
        "02_record_entry": frame_02_entry_sheet(),
        "03_shadowing_ready": frame_03_shadowing_ready(),
        "04_shadowing_scored": frame_04_shadowing_scored(),
        "05_dubbing_mode": frame_05_dubbing_mode(),
    }
    paths = {}
    for name, img in frames.items():
        out = EXPORT / f"{name}.png"
        img.save(out, "PNG")
        paths[name] = str(out.relative_to(ROOT))
        print("wrote", out)

    pen = build_pen_document(paths)
    PEN_PATH.write_text(json.dumps(pen, ensure_ascii=False, indent=2), encoding="utf-8")
    print("wrote", PEN_PATH)

    readme = EXPORT / "README.md"
    readme.write_text(
        "\n".join([
            "# 视频播放器 · 录评 → 跟读页",
            "",
            "暗色优先确认稿（Pencil MCP 不可用时由 `video_shadowing_page_render.py` 导出）。",
            "源：`apps/mobile/design/video_shadowing_page.pen`",
            "",
            "| 帧 | 文件 | 说明 |",
            "|----|------|------|",
            "| 01 | `01_player_clean.png` | 播放器字幕干净 + 录评入口 |",
            "| 02 | `02_record_entry.png` | 录评底栏：跟读 / 配音 |",
            "| 03 | `03_shadowing_ready.png` | 专用跟读页（就绪） |",
            "| 04 | `04_shadowing_scored.png` | 跟读页评分反馈 |",
            "| 05 | `05_dubbing_mode.png` | 同页切换配音模式 |",
            "",
            "**待用户确认后再改 Flutter。**",
            "",
        ]),
        encoding="utf-8",
    )
    print("wrote", readme)


if __name__ == "__main__":
    main()

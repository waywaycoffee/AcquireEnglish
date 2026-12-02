"""Render 情景记忆 scalable Pencil frames to PNG for design confirmation."""
from __future__ import annotations

import json
import os
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
PEN_PATH = ROOT / "scene_memory_scalable.pen"
EXPORT = ROOT / "exports" / "scene-memory-scalable"

BG = "#12141A"
CARD = "#1C1F28"
TEXT = "#F3F4F6"
MUTED = "#9AA0AE"
GREEN = "#58CC02"
GREEN_SOFT = "#1E3A28"
GREEN_TEXT = "#8EE6A0"
BLUE_SOFT = "#24324A"
BLUE = "#4DBAF0"
AMBER = "#FFD58C"
DIM = "#6B7280"
SEG = "#24301C"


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


def render_list() -> Image.Image:
    img = Image.new("RGB", (390, 844), hex_rgb(BG))
    d = ImageDraw.Draw(img)
    txt(d, (24, 18), "9:41", font(14, True), TEXT)
    txt(d, (20, 52), "情景记忆", font(28, True), TEXT)
    txt(d, (20, 88), "遇见并收藏 · 可回原句 · 128 词", font(13), MUTED)
    rr(d, (20, 118, 370, 162), 14, CARD)
    txt(d, (36, 131), "⌕  搜索词 / 场景 / 词书", font(14), MUTED)
    rr(d, (20, 174, 370, 214), 12, CARD)
    rr(d, (24, 178, 194, 210), 10, GREEN)
    txt(d, (109, 194), "收藏生词 96", font(13, True), BG, anchor="mm")
    txt(d, (280, 194), "我已学会 32", font(13, True), MUTED, anchor="mm")
    chips = [("全部", True), ("视频", False), ("阅读", False), ("待复习", False), ("A–Z", False)]
    x = 20
    for label, on in chips:
        w = 52 if len(label) <= 2 else 72
        rr(d, (x, 226, x + w, 254), 14, SEG if on else CARD)
        txt(d, (x + w / 2, 240), label, font(12, True), GREEN_TEXT if on else MUTED, anchor="mm")
        x += w + 8
    txt(d, (20, 274), "A · ambition · 今日到期 3", font(12, True), GREEN)

    # card ambition
    rr(d, (20, 300, 370, 432), 16, CARD)
    txt(d, (36, 314), "ambition", font(22, True), TEXT)
    txt(d, (300, 318), "今日复习", font(11, True), AMBER)
    txt(d, (36, 344), "抱负；志向", font(13), MUTED)
    txt(d, (36, 370), "情景再遇 7/7 · 4 个场景", font(12, True), GREEN_TEXT)
    rr(d, (36, 396, 106, 418), 8, BLUE_SOFT)
    txt(d, (71, 407), "四级核心", font(11, True), BLUE, anchor="mm")
    rr(d, (114, 396, 192, 418), 8, BLUE_SOFT)
    txt(d, (153, 407), "Friends S1", font(11, True), BLUE, anchor="mm")

    rr(d, (20, 444, 370, 562), 16, CARD)
    txt(d, (36, 458), "cutlery", font(22, True), TEXT)
    txt(d, (36, 488), "餐具", font(13), MUTED)
    txt(d, (36, 514), "情景再遇 3/7 · 2 个场景", font(12, True), GREEN_TEXT)
    txt(d, (36, 538), "视频《餐厅英语》03  ·  04:12", font(11), MUTED)

    rr(d, (20, 574, 370, 674), 16, CARD)
    txt(d, (36, 588), "settle down", font(20, True), TEXT)
    txt(d, (36, 616), "安定下来", font(13), MUTED)
    txt(d, (36, 644), "短语 · 阅读《Tree House》Ch.2", font(12), MUTED)

    txt(d, (20, 690), "右侧字母索引 · 下滑加载更多 · 搜索可按词书筛选", font(11), DIM)
    for i, ch in enumerate("ABCDEFGH"):
        txt(d, (372, 300 + i * 28), ch, font(9), DIM)

    rr(d, (16, 760, 374, 816), 28, CARD)
    for label, x, on in (("学习", 54, False), ("成长", 150, True), ("复习", 236, False), ("我的", 318, False)):
        txt(d, (x, 788), label, font(11, True), GREEN if on else MUTED, anchor="mm")
    return img


def render_detail() -> Image.Image:
    img = Image.new("RGB", (390, 844), hex_rgb(BG))
    d = ImageDraw.Draw(img)
    txt(d, (20, 52), "‹", font(28, True), GREEN)
    txt(d, (52, 58), "收藏词详情", font(18, True), TEXT)
    txt(d, (20, 110), "ambition", font(34, True), TEXT)
    txt(d, (20, 152), "/æmˈbɪʃn/   抱负；志向", font(14), MUTED)
    rr(d, (20, 190, 370, 262), 16, GREEN_SOFT)
    txt(d, (38, 206), "情景再遇 7/7 · 已进入今日复习", font(15, True), GREEN_TEXT)
    txt(d, (38, 232), "见过 4 个场景 · 2 本词书", font(12), MUTED)
    txt(d, (20, 280), "相关词书", font(15, True), TEXT)
    rr(d, (20, 310, 120, 338), 10, BLUE_SOFT)
    txt(d, (70, 324), "四级核心", font(12, True), BLUE, anchor="mm")
    rr(d, (130, 310, 240, 338), 10, BLUE_SOFT)
    txt(d, (185, 324), "雅思高频", font(12, True), BLUE, anchor="mm")
    txt(d, (20, 360), "见过的场景", font(15, True), TEXT)

    scenes = [
        (392, "视频 · Friends S01E03", GREEN, "“I had this ambition to…”", "观看 12:08 · 回放片段 ›"),
        (500, "阅读 · Tree House Ch.4", BLUE, "His ambition kept him…", "段落定位 · 打开原文 ›"),
        (608, "视频 · 餐厅英语 03", GREEN, "字幕高亮该词", "观看 04:12 · 回放片段 ›"),
    ]
    for y, a, color, b, c in scenes:
        rr(d, (20, y, 370, y + 96 if y < 608 else y + 80), 14, CARD)
        txt(d, (34, y + 12), a, font(12, True), color)
        txt(d, (34, y + 36), b, font(13, True), TEXT)
        txt(d, (34, y + 64), c, font(12), MUTED)

    rr(d, (20, 720, 370, 772), 16, GREEN)
    txt(d, (195, 746), "标记为「我已学会」", font(15, True), BG, anchor="mm")
    txt(d, (20, 784), "学会后：所有场景停止高亮，卡片移入「我已学会」", font(11), DIM)
    return img


def render_learned() -> Image.Image:
    img = Image.new("RGB", (390, 844), hex_rgb(BG))
    d = ImageDraw.Draw(img)
    txt(d, (20, 52), "情景记忆", font(28, True), TEXT)
    txt(d, (20, 88), "已学会 · 不再高亮 · 仍可回看原场景", font(13), MUTED)
    rr(d, (20, 118, 370, 158), 12, CARD)
    txt(d, (100, 138), "收藏生词 96", font(13, True), MUTED, anchor="mm")
    rr(d, (196, 122, 366, 154), 10, SEG)
    txt(d, (281, 138), "我已学会 32", font(13, True), GREEN_TEXT, anchor="mm")

    for y, w, g, e in (
        (180, "settle", "解决；安顿  ·  已停止高亮", "曾见 5 个场景 · Friends / 阅读"),
        (304, "gorgeous", "极好的  ·  已停止高亮", "曾见 3 个场景 · 拍照识物"),
    ):
        rr(d, (20, y, 370, y + 110), 16, CARD)
        txt(d, (36, y + 14), w, font(22, True), "#C5C9D1")
        txt(d, (36, y + 44), g, font(13), MUTED)
        txt(d, (36, y + 74), e, font(12), DIM)
    txt(d, (20, 440), "大词表：字母索引 + 搜索 + 场景/词书筛选，避免只露出前几条", font(12), DIM)
    return img


def render_dense() -> Image.Image:
    img = Image.new("RGB", (390, 844), hex_rgb(BG))
    d = ImageDraw.Draw(img)
    txt(d, (20, 52), "情景记忆", font(28, True), TEXT)
    txt(d, (280, 60), "紧凑视图", font(12, True), GREEN)
    rr(d, (20, 100, 370, 140), 12, CARD)
    txt(d, (34, 112), "⌕  四级 · 视频 · 待复习", font(13), MUTED)
    rows = [
        (156, "B", None),
        (180, None, ("bargain", "交易  ·  5/7 · 视频×2 阅读×1", MUTED)),
        (244, None, ("betray", "背叛  ·  2/7 · 视频×1", MUTED)),
        (316, "C", None),
        (340, None, ("curious", "好奇  ·  7/7 · 今日到期", AMBER)),
        (404, None, ("cutlery", "餐具  ·  3/7 · 餐厅英语", MUTED)),
        (468, None, ("cascade", "倾泻  ·  1/7 · 四级核心", MUTED)),
    ]
    for item in rows:
        y = item[0]
        if item[1]:
            txt(d, (20, y), item[1], font(13, True), GREEN)
            continue
        assert item[2]
        w, sub, color = item[2]
        rr(d, (20, y, 370, y + 56), 12, CARD)
        txt(d, (34, y + 10), w, font(16, True), TEXT)
        txt(d, (34, y + 32), sub, font(11), color)
        txt(d, (350, y + 18), "›", font(18), DIM)
    txt(d, (20, 550), "紧凑行：一屏约 8–10 词；点行进详情看时间轴与视频", font(12), DIM)
    return img


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    # Keep .pen as source of truth; render mirrors frames for chat confirmation.
    _ = json.loads(PEN_PATH.read_text(encoding="utf-8"))
    frames = (
        ("01_list_scalable.png", render_list),
        ("02_detail_scenes.png", render_detail),
        ("03_learned_section.png", render_learned),
        ("04_dense_browse.png", render_dense),
    )
    for name, fn in frames:
        path = EXPORT / name
        fn().save(path, "PNG")
        print(path)


if __name__ == "__main__":
    main()

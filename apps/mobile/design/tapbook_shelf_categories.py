"""Generate the TapBook category-shelf Pencil source and PNG previews.

The .pen file is the design source; exports/ holds confirmation PNGs.
Run: python apps/mobile/design/tapbook_shelf_categories.py
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
ASSETS = "assets/tapbook-shelf"
PEN_PATH = ROOT / "tapbook_shelf_categories.pen"
EXPORT = ROOT / "exports" / "tapbook-shelf"

INK = "#1F2A24"
MUTED = "#7C857B"
GREEN = "#58CC02"
GREEN_DARK = "#3E8F02"
GREEN_SOFT = "#EAF6DF"
BG = "#F6F8F4"
CARD = "#FFFFFF"
LINE = "#E4E9DF"
TINT = "#F1F4ED"

CATEGORIES = [
    ("全部", 148, "#58CC02", "#EAF6DF"),
    ("自然与天气", 18, "#4C8C3A", "#EAF3E4"),
    ("植物与生长", 5, "#7C8A2E", "#F1F0DF"),
    ("人体与健康", 15, "#3E7C96", "#E8F0F4"),
    ("动物与生命", 13, "#A06A34", "#F5EBDD"),
    ("交通与日常科学", 40, "#4A5C93", "#EAEDF7"),
    ("环境与生态", 9, "#4E7A50", "#EDF1E8"),
]

COVERS = {
    "rain": "tap-science-day-001.jpg",
    "moon": "tap-science-day-006.jpg",
    "plant": "tap-science-day-002.jpg",
    "seed": "tap-science-day-011.jpg",
    "ear": "tap-science-day-003.jpg",
    "sleep": "tap-science-day-007.jpg",
    "boat": "tap-science-day-004.jpg",
    "bike": "tap-science-day-009.jpg",
    "bee": "tap-science-day-005.jpg",
    "butterfly": "tap-science-day-012.jpg",
    "worm": "tap-science-day-022.jpg",
    "soil": "tap-science-day-065.jpg",
}


def text(x, y, content, size=12, color=INK, weight="400", width=300, height=20, name=None, align="left"):
    return {
        "type": "text",
        "id": name or f"t-{x}-{y}-{abs(hash(content)) % 99999}",
        "x": x,
        "y": y,
        "width": width,
        "height": height,
        "content": content,
        "fontFamily": "Noto Sans SC",
        "fontSize": size,
        "fontWeight": weight,
        "fill": color,
        "textAlign": align,
    }


def rect(x, y, w, h, fill, radius=0, name=None, clip=False):
    return {
        "type": "frame",
        "id": name or f"r-{x}-{y}-{w}-{h}",
        "x": x,
        "y": y,
        "width": w,
        "height": h,
        "fill": fill,
        "cornerRadius": radius,
        "clip": clip,
        "children": [],
    }


def image(x, y, w, h, file, radius=0, name=None):
    return {
        "type": "image",
        "id": name or f"i-{x}-{y}",
        "x": x,
        "y": y,
        "width": w,
        "height": h,
        "cornerRadius": radius,
        "clip": True,
        "fill": {
            "type": "image",
            "enabled": True,
            "url": f"{ASSETS}/{file}",
            "mode": "cover",
        },
    }


def chip(x, y, label, count, selected=False):
    nodes = [
        rect(x, y, 92, 34, GREEN if selected else CARD, 17, clip=True),
        text(x + 12, y + 8, f"{label}", 12, "#FFFFFF" if selected else INK, "600", 44, 18),
        text(x + 56, y + 8, str(count), 10, "#FFFFFF" if selected else MUTED, "600", 32, 18, align="right"),
    ]
    return nodes


def phone_home() -> dict:
    children = [
        text(20, 15, "9:41", 13, INK, "600", 40, 18),
        text(330, 15, "5G", 11, INK, "500", 44, 18),
        rect(16, 48, 34, 34, "#FFFFFF", 17, clip=True),
        text(24, 53, "<", 19, INK, "500", 18, 24),
        text(58, 50, "互动点读", 24, INK, "700", 190, 34),
        text(334, 56, "搜索", 11, MUTED, "500", 42, 20, align="right"),
        text(58, 82, "100 天科普 · 6 个主题分类", 12, MUTED, "400", 260, 18),
        text(344, 82, "148 本", 11, GREEN_DARK, "600", 40, 18, align="right"),
    ]

    for i, (label, count, _, _) in enumerate(CATEGORIES[:5]):
        x = 16 + i * 94
        children.extend(chip(x, 112, label if i == 0 else label[:2], count if i == 0 else count, i == 0))

    children.extend([
        rect(16, 158, 358, 112, "#E9EDE4", 18),
        rect(16, 154, 358, 112, CARD, 18, clip=True),
        image(28, 166, 62, 88, COVERS["rain"], 12),
        rect(30, 168, 52, 18, GREEN, 9, clip=True),
        text(38, 171, "继续上次", 9, "#FFFFFF", "600", 42, 12),
        text(104, 168, "Day 001 · How Rain Forms", 16, INK, "700", 268, 22),
        text(104, 192, "自然与天气 · 2 页 · 47 个词级时间点", 11, MUTED, "400", 250, 16),
        rect(104, 214, 200, 6, "#E6EBE1", 3),
        rect(104, 214, 92, 6, GREEN, 3),
        text(104, 228, "上次读到第 1 页", 10, MUTED, "400", 160, 14),
        text(300, 226, "继续 >", 12, GREEN_DARK, "600", 52, 16, align="right"),
    ])

    children.extend([
        text(16, 286, "自然与天气", 20, INK, "700", 130, 28),
        text(150, 293, "18 本", 11, MUTED, "400", 50, 16),
        text(300, 290, "查看全部 >", 12, GREEN_DARK, "600", 68, 18, align="right"),
    ])

    cards = [
        (16, 320, "D001", "How Rain Forms", "Day 001 · A1", "rain"),
        (199, 320, "D006", "Why the Moon Changes Shape", "Day 006 · A1", "moon"),
        (16, 552, "D002", "How Plants Drink Water", "Day 002 · A1", "plant"),
        (199, 552, "D011", "How a Seed Grows", "Day 011 · A1", "seed"),
    ]
    for x, y, badge, title, meta, cover in cards:
        children.append(rect(x, y, 171, 218, CARD, 16, clip=True))
        children.append(image(x + 8, y + 8, 155, 138, COVERS[cover], 12))
        children.append(rect(x + 12, y + 12, 32, 18, "#FFFFFFCC", 9, clip=True))
        children.append(text(x + 17, y + 14, "A1", 9, GREEN_DARK, "700", 22, 12))
        children.append(text(x + 12, y + 156, title, 13, INK, "700", 150, 38))
        children.append(text(x + 12, y + 198, meta, 9, MUTED, "400", 147, 14))

    children.extend([
        text(16, 790, "植物与生长", 18, INK, "700", 120, 24),
        text(140, 795, "5 本", 10, MUTED, "400", 40, 14),
    ])
    return frame("01 手机 · 分类分栏", 0, 0, 390, 844, children)


def phone_categories() -> dict:
    children = [
        text(20, 15, "9:41", 13, INK, "600", 40, 18),
        text(330, 15, "5G", 11, INK, "500", 44, 18),
        text(20, 50, "按主题选书", 26, INK, "700", 250, 36),
        text(20, 86, "6 个分类 · 100 天科普 · 148 本点读绘本", 12, MUTED, "400", 320, 18),
        rect(16, 118, 358, 44, CARD, 14, clip=True),
        text(32, 130, "搜索", 11, MUTED, "400", 36, 20),
        text(76, 130, "书名 / 主题 / 关键词", 13, MUTED, "400", 260, 20),
    ]

    grid = [
        ("自然与天气", 18, "#4C8C3A", "#EAF3E4", ["rain", "moon", "worm"], "自"),
        ("植物与生长", 5, "#7C8A2E", "#F1F0DF", ["plant", "seed", "soil"], "植"),
        ("人体与健康", 15, "#3E7C96", "#E8F0F4", ["ear", "sleep", "bee"], "人"),
        ("动物与生命", 13, "#A06A34", "#F5EBDD", ["bee", "butterfly", "worm"], "动"),
        ("交通与日常科学", 40, "#4A5C93", "#EAEDF7", ["boat", "bike", "rain"], "交"),
        ("环境与生态", 9, "#4E7A50", "#EDF1E8", ["worm", "soil", "plant"], "环"),
    ]
    positions = [(16, 178), (199, 178), (16, 342), (199, 342), (16, 506), (199, 506)]
    for (title, count, color, tint, covers, mark), (x, y) in zip(grid, positions):
        children.append(rect(x, y + 3, 171, 150, "#E5E9E0", 18))
        children.append(rect(x, y, 171, 150, tint, 18, clip=True))
        children.append(rect(x + 12, y + 12, 30, 30, color, 15, clip=True))
        children.append(text(x + 14, y + 18, mark, 13, "#FFFFFF", "700", 26, 18, align="center"))
        children.append(text(x + 50, y + 14, title, 14, INK, "700", 108, 20))
        children.append(text(x + 50, y + 36, f"{count} 本 · 点读", 10, MUTED, "400", 108, 16))
        for i, cover in enumerate(covers):
            children.append(image(x + 12 + i * 26, y + 82, 46, 56, COVERS[cover], 8))
        children.append(text(x + 138, y + 132, ">", 12, color, "600", 18, 16, align="right"))

    children.extend([
        text(20, 682, "已入库 148 本 · 下拉刷新", 11, MUTED, "400", 350, 16, align="center"),
        rect(16, 716, 358, 56, CARD, 18, clip=True),
        text(32, 730, "今日推荐", 11, GREEN_DARK, "600", 80, 16),
        text(32, 748, "Day 001 · How Rain Forms", 13, INK, "600", 250, 18),
        text(292, 736, "去朗读 >", 11, GREEN_DARK, "600", 66, 16, align="right"),
    ])
    return frame("02 手机 · 六类总览", 430, 0, 390, 844, children)


def tablet_shelf() -> dict:
    children = [
        text(32, 28, "互动点读绘本", 28, INK, "700", 300, 38),
        text(32, 68, "100 天科普 · 按主题分栏 · 148 本", 13, MUTED, "400", 360, 18),
        rect(706, 30, 230, 40, CARD, 12, clip=True),
        text(722, 40, "搜索绘本 / 主题", 12, MUTED, "400", 190, 18),
        text(902, 40, "Aa", 12, GREEN_DARK, "700", 24, 20),

        rect(24, 110, 220, 610, CARD, 22, clip=True),
        text(44, 130, "主题分类", 12, MUTED, "600", 120, 18),
        rect(36, 170, 196, 38, GREEN, 12, clip=True),
        text(52, 179, "自然与天气", 14, "#FFFFFF", "600", 130, 20),
        text(200, 179, "18", 11, "#FFFFFF", "600", 24, 16, align="right"),
    ]
    rail = [("植物与生长", 5), ("人体与健康", 15), ("动物与生命", 13), ("交通与日常科学", 40), ("环境与生态", 9), ("全部绘本", 48)]
    for i, (label, count) in enumerate(rail):
        y = 220 + i * 48
        children.append(text(44, y, label, 13, INK, "500", 150, 18))
        children.append(text(200, y, str(count), 11, MUTED, "500", 24, 16, align="right"))
    children.extend([
        text(44, 650, "已入库 148 本", 10, MUTED, "400", 170, 14),
        rect(44, 674, 170, 6, "#E6EBE1", 3),
        rect(44, 674, 122, 6, GREEN, 3),
    ])

    children.extend([
        text(276, 110, "自然与天气", 22, INK, "700", 180, 30),
        text(470, 118, "18 本 · 第 1 / 3 栏", 11, MUTED, "400", 140, 16),
        text(760, 114, "查看全部 >", 12, GREEN_DARK, "600", 80, 18, align="right"),
        rect(881, 108, 32, 32, CARD, 16, clip=True),
        text(891, 114, "...", 12, MUTED, "600", 14, 18),
    ])

    cards = [
        ("D001", "How Rain Forms", "rain"), ("D006", "Why the Moon Changes Shape", "moon"),
        ("D003", "How We Hear", "ear"), ("D002", "How Plants Drink Water", "plant"),
        ("D011", "How a Seed Grows", "seed"), ("D009", "How a Bicycle Moves", "bike"),
    ]
    for i, (badge, title, cover) in enumerate(cards):
        col, row = i % 3, i // 3
        x = 276 + col * 232
        y = 158 + row * 262
        children.append(rect(x, y + 4, 208, 240, "#E6EAE1", 18))
        children.append(rect(x, y, 208, 240, CARD, 18, clip=True))
        children.append(image(x + 8, y + 8, 192, 160, COVERS[cover], 12))
        children.append(rect(x + 12, y + 12, 34, 18, "#FFFFFFDD", 9, clip=True))
        children.append(text(x + 17, y + 14, "A1", 9, GREEN_DARK, "700", 24, 12))
        children.append(text(x + 12, y + 176, title, 13, INK, "700", 184, 34))
        children.append(text(x + 12, y + 214, f"Day {badge[1:]} · 2 页", 9, MUTED, "400", 184, 14))
    return frame("03 平板 · 三栏 + 主题侧栏", 860, 0, 960, 760, children)


def frame(name, x, y, w, h, children):
    return {
        "type": "frame",
        "id": name.split(" ")[0],
        "name": name,
        "x": x,
        "y": y,
        "width": w,
        "height": h,
        "fill": BG,
        "clip": True,
        "children": children,
    }


def write_pen():
    doc = {"version": "2.22", "children": [phone_home(), phone_categories(), tablet_shelf()]}
    PEN_PATH.write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")


# ---------- preview renderer ----------

def rgb(value):
    value = value.lstrip("#")
    if len(value) == 8:
        return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4, 6))
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))


def font(size, bold=False):
    path = "/System/Library/Fonts/Hiragino Sans GB.ttc"
    try:
        return ImageFont.truetype(path, size, index=2 if bold else 0)
    except OSError:
        try:
            return ImageFont.truetype("/System/Library/Fonts/STHeiti Medium.ttc", size, index=1)
        except OSError:
            return ImageFont.load_default()


def wrap(draw, content, fnt, max_width):
    import re
    lines = []
    for paragraph in str(content).split("\n"):
        if not re.search(r"[\u4e00-\u9fff]", paragraph):
            words = paragraph.split(" ")
            line = ""
            for word in words:
                candidate = word if not line else f"{line} {word}"
                if draw.textlength(candidate, font=fnt) <= max_width:
                    line = candidate
                else:
                    if line:
                        lines.append(line)
                    line = word
            lines.append(line)
            continue
        line = ""
        for char in paragraph:
            if draw.textlength(line + char, font=fnt) <= max_width or not line:
                line += char
            else:
                lines.append(line)
                line = char
        lines.append(line)
    return lines


def render_node(draw, node, img, scale):
    kind = node.get("type")
    box = [node.get("x", 0) * scale, node.get("y", 0) * scale,
           (node.get("x", 0) + node.get("width", 0)) * scale,
           (node.get("y", 0) + node.get("height", 0)) * scale]
    if kind == "frame":
        radius = node.get("cornerRadius", 0) * scale
        fill = node.get("fill")
        if fill:
            draw.rounded_rectangle(box, radius=radius, fill=rgb(fill))
        for child in node.get("children", []):
            render_node(draw, child, img, scale)
        return
    if kind == "image":
        url = node.get("fill", {}).get("url")
        path = ROOT / url
        if not path.is_file():
            draw.rectangle(box, fill=(230, 234, 225))
            return
        source = Image.open(path).convert("RGB")
        target_w = int(box[2] - box[0])
        target_h = int(box[3] - box[1])
        ratio = max(target_w / source.width, target_h / source.height)
        resized = source.resize((int(source.width * ratio), int(source.height * ratio),), Image.LANCZOS)
        left = (resized.width - target_w) // 2
        top = (resized.height - target_h) // 2
        crop = resized.crop((left, top, left + target_w, top + target_h))
        mask = Image.new("L", crop.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            [0, 0, crop.width - 1, crop.height - 1],
            radius=node.get("cornerRadius", 0) * scale,
            fill=255,
        )
        img.paste(crop, (int(box[0]), int(box[1]),), mask)
        return
    if kind == "text":
        fnt = font(node.get("fontSize", 12) * scale, node.get("fontWeight") == "700")
        fill = rgb(node.get("fill", INK))
        if len(fill) == 4:
            fill = fill[:3]
        max_width = node.get("width", 300) * scale
        lines = wrap(draw, node.get("content", ""), fnt, max_width)
        line_height = int(node.get("fontSize", 12) * 1.35 * scale)
        for i, line in enumerate(lines):
            x = box[0]
            if node.get("textAlign") == "center":
                x = (box[0] + box[2]) / 2
            elif node.get("textAlign") == "right":
                x = box[2]
            draw.text((x, box[1] + i * line_height), line, font=fnt, fill=fill,
                      anchor="ma" if node.get("textAlign") == "center" else ("ra" if node.get("textAlign") == "right" else "la"))


def render():
    EXPORT.mkdir(parents=True, exist_ok=True)
    doc = json.loads(PEN_PATH.read_text(encoding="utf-8"))
    for i, item in enumerate(doc["children"], start=1):
        scale = 2
        canvas = Image.new("RGB", (item["width"] * scale, item["height"] * scale), rgb(item.get("fill", BG)))
        draw = ImageDraw.Draw(canvas)
        render_node(draw, item, canvas, scale)
        out = EXPORT / f"{i:02d}-{'phone-home' if i == 1 else 'phone-categories' if i == 2 else 'tablet'}.png"
        canvas.save(out, quality=95)
        print(out)


if __name__ == "__main__":
    write_pen()
    render()

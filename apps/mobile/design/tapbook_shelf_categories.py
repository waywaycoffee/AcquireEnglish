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

INK = "#F3F4F6"
MUTED = "#9AA0AE"
GREEN = "#58CC02"
GREEN_DARK = "#46A302"
SELECTED = "#1E3A28"
BG = "#1A1C20"
CARD = "#22252E"
CARD_ALT = "#2A2E38"
LINE = "#343845"

CATEGORIES = [
    ("全部", 148, "#58CC02", "#1E3A28"),
    ("自然与天气", 18, "#58CC02", "#1E3A28"),
    ("植物与生长", 5, "#9BCB58", "#24301F"),
    ("人体与健康", 15, "#4DBAF0", "#1C3038"),
    ("动物与生命", 13, "#F0A24D", "#33271F"),
    ("交通与日常科学", 40, "#8E9BF0", "#22263A"),
    ("环境与生态", 9, "#63B47A", "#1E2C22"),
]

SERIES = [
    ("全部系列", 148, "#58CC02", "#1E3A28", None),
    ("科普系列", 100, "#58CC02", "#1E3A28", None),
    ("Book Dash", 47, "#B07CE8", "#2A2438", None),
    ("RAZ 系列", None, "#4DBAF0", "#1C3038", None),
    ("牛津树系列", None, "#F0A24D", "#33271F", None),
    ("廖彩杏书单", None, "#F07C9C", "#38232B", None),
    ("海尼曼", None, "#63B47A", "#1E2C22", None),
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


def chip(x, y, label, count=None, selected=False, width=84):
    nodes = [rect(x, y, width, 32, GREEN if selected else CARD_ALT, 16, clip=True)]
    if count is None:
        nodes.append(text(x + 10, y + 8, label, 11, "#FFFFFF" if selected else MUTED, "600", width - 20, 16, align="center"))
    else:
        nodes.append(text(x + 10, y + 8, label, 11, "#FFFFFF" if selected else MUTED, "600", width - 36, 16))
        nodes.append(text(x + width - 30, y + 8, str(count), 10, "#FFFFFF" if selected else MUTED, "600", 22, 16, align="right"))
    return nodes


def spine(x, y, label, accent, width=44, height=56):
    return [
        rect(x, y, width, height, accent, 8, clip=True),
        text(x + 2, y + 17, label, 10, "#FFFFFF", "700", width - 4, 16, align="center"),
    ]


def phone_home() -> dict:
    children = [
        text(20, 15, "9:41", 13, INK, "600", 40, 18),
        text(330, 15, "5G", 11, MUTED, "500", 44, 18),
        rect(16, 48, 34, 34, CARD, 17, clip=True),
        text(24, 53, "<", 19, INK, "500", 18, 24),
        text(58, 50, "互动点读", 24, INK, "700", 190, 34),
        text(334, 56, "搜索", 11, MUTED, "500", 42, 20, align="right"),
        text(58, 82, "6 个系列 · 148 本 · 深色书架", 12, MUTED, "400", 280, 18),
        text(344, 82, "148 本", 11, GREEN, "600", 40, 18, align="right"),
    ]

    series_chips = [("全部", 148, 78), ("科普", 100, 78), ("Book Dash", 47, 104), ("RAZ", None, 78), ("牛津树", None, 78)]
    x = 16
    for label, count, width in series_chips:
        children.extend(chip(x, 110, label, count, label == "科普", width))
        x += width + 8

    children.extend([
        text(16, 154, "科普系列", 11, GREEN, "600", 70, 16),
        text(72, 154, "· 100 本 · 按主题分栏", 11, MUTED, "400", 200, 16),
    ])

    topics = [("全部", 100), ("自然", 18), ("植物", 5), ("人体", 15), ("动物", 13)]
    for i, (label, count) in enumerate(topics):
        children.extend(chip(16 + i * 72, 180, label, count, i == 0, 66))

    children.extend([
        rect(16, 230, 358, 100, CARD, 18, clip=True),
        image(28, 242, 52, 74, COVERS["rain"], 10),
        text(28, 244, "继续", 8, "#FFFFFF", "600", 40, 12),
        text(96, 240, "Day 001 · How Rain Forms", 15, INK, "700", 260, 22),
        text(96, 264, "科普系列 · 自然与天气 · 2 页", 10, MUTED, "400", 250, 16),
        rect(96, 288, 190, 5, CARD_ALT, 3),
        rect(96, 288, 86, 5, GREEN, 3),
        text(96, 300, "上次读到第 1 页", 9, MUTED, "400", 150, 14),
        text(300, 298, "继续 >", 11, GREEN, "600", 60, 15, align="right"),
        text(16, 350, "自然与天气", 20, INK, "700", 130, 28),
        text(150, 357, "18 本", 11, MUTED, "400", 50, 16),
        text(300, 354, "查看全部 >", 12, GREEN, "600", 68, 18, align="right"),
    ])

    cards = [
        (16, 384, "How Rain Forms", "rain"), (199, 384, "Why the Moon Changes Shape", "moon"),
        (16, 598, "How Plants Drink Water", "plant"), (199, 598, "How a Seed Grows", "seed"),
    ]
    for x, y, title, cover in cards:
        children.append(rect(x, y, 171, 198, CARD, 16, clip=True))
        children.append(image(x + 8, y + 8, 155, 122, COVERS[cover], 12))
        children.append(rect(x + 12, y + 12, 32, 18, "#111318CC", 9, clip=True))
        children.append(text(x + 17, y + 14, "A1", 9, GREEN, "700", 22, 12))
        children.append(text(x + 12, y + 140, title, 13, INK, "700", 150, 36))
        children.append(text(x + 12, y + 178, "科普 · 2 页", 9, MUTED, "400", 120, 14))

    children.extend([
        text(16, 812, "植物与生长", 18, INK, "700", 120, 24),
        text(150, 817, "5 本", 10, MUTED, "400", 40, 14),
    ])
    return frame("01 手机 · 深色系列 + 分类", 0, 0, 390, 844, children)


def phone_categories() -> dict:
    children = [
        text(20, 15, "9:41", 13, INK, "600", 40, 18),
        text(330, 15, "5G", 11, MUTED, "500", 44, 18),
        text(20, 50, "按系列选书", 26, INK, "700", 250, 36),
        text(20, 86, "2 个系列已接入 · 4 个系列待接入 · 148 本", 11, MUTED, "400", 340, 18),
        rect(16, 112, 358, 44, CARD, 14, clip=True),
        text(32, 124, "搜索", 11, MUTED, "400", 36, 20),
        text(76, 124, "系列 / 书名 / 主题", 12, MUTED, "400", 260, 20),
    ]

    cards = [
        ("科普系列", "100 本 · 已接入", "#58CC02", "#1E3A28", ["rain", "plant", "ear"], None),
        ("Book Dash", "47 本 · 已接入", "#B07CE8", "#2A2438", [], "BD"),
        ("RAZ 系列", "待接入", "#4DBAF0", "#1C3038", [], "RAZ"),
        ("牛津树系列", "待接入", "#F0A24D", "#33271F", [], "ORT"),
        ("廖彩杏书单", "待接入", "#F07C9C", "#38232B", [], "廖"),
        ("海尼曼", "待接入", "#63B47A", "#1E2C22", [], "HM"),
    ]
    positions = [(16, 168), (199, 168), (16, 334), (199, 334), (16, 500), (199, 500)]
    for (title, meta, accent, tint, covers, mark), (x, y) in zip(cards, positions):
        children.append(rect(x, y, 171, 152, tint, 18, clip=True))
        children.append(rect(x + 12, y + 12, 30, 30, accent, 15, clip=True))
        children.append(text(x + 18, y + 18, title[0], 12, "#1A1C20", "700", 18, 16))
        children.append(text(x + 50, y + 14, title, 13, INK, "700", 110, 20))
        children.append(text(x + 50, y + 35, meta, 9, MUTED, "400", 110, 15))
        if covers:
            for i, cover in enumerate(covers):
                children.append(image(x + 12 + i * 54, y + 84, 44, 56, COVERS[cover], 8))
        else:
            for i, label in enumerate((mark, "02", "03")):
                children.extend(spine(x + 12 + i * 54, y + 84, label, accent))
        children.append(text(x + 140, y + 128, ">", 12, accent, "600", 16, 16, align="right"))

    children.extend([
        text(20, 680, "已接入 148 本 · 下拉刷新", 10, MUTED, "400", 350, 16, align="center"),
        rect(16, 714, 358, 58, CARD, 18, clip=True),
        text(32, 726, "今日推荐", 10, GREEN, "600", 80, 15),
        text(32, 744, "Day 001 · How Rain Forms", 13, INK, "600", 240, 18),
        text(292, 732, "去朗读 >", 11, GREEN, "600", 66, 16, align="right"),
    ])
    return frame("02 手机 · 深色系列总览", 430, 0, 390, 844, children)


def tablet_shelf() -> dict:
    children = [
        text(32, 28, "互动点读绘本", 28, INK, "700", 300, 38),
        text(32, 68, "按系列选书 · 科普 100 本 · 深色书架", 13, MUTED, "400", 380, 18),
        rect(706, 30, 230, 40, CARD, 12, clip=True),
        text(722, 40, "搜索系列 / 书名", 12, MUTED, "400", 190, 18),
        rect(24, 110, 220, 610, CARD, 22, clip=True),
        text(44, 130, "系列", 11, MUTED, "600", 120, 18),
        rect(36, 166, 196, 38, GREEN, 12, clip=True),
        text(52, 175, "科普系列", 13, "#FFFFFF", "600", 120, 20),
        text(200, 175, "100", 11, "#FFFFFF", "600", 24, 16, align="right"),
    ]
    rail = [("Book Dash", 47), ("RAZ 系列", None), ("牛津树系列", None), ("廖彩杏书单", None), ("海尼曼", None), ("全部系列", 148)]
    for i, (label, count) in enumerate(rail):
        y = 216 + i * 46
        children.append(text(44, y, label, 12, INK, "500", 140, 18))
        children.append(text(200, y, "—" if count is None else str(count), 10, MUTED, "500", 24, 16, align="right"))
    children.extend([
        text(44, 650, "已接入 148 本", 10, MUTED, "400", 170, 14),
        rect(44, 674, 170, 5, CARD_ALT, 3),
        rect(44, 674, 118, 5, GREEN, 3),
    ])

    children.extend([
        text(276, 108, "科普系列", 11, GREEN, "600", 80, 16),
        text(276, 130, "自然与天气", 22, INK, "700", 180, 30),
        text(470, 136, "18 本 · 第 1 / 6 栏", 10, MUTED, "400", 150, 16),
        text(760, 132, "查看全部 >", 12, GREEN, "600", 80, 18, align="right"),
    ])

    topics = [("全部", 100), ("自然", 18), ("植物", 5), ("人体", 15), ("动物", 13)]
    for i, (label, count) in enumerate(topics):
        children.extend(chip(276 + i * 70, 172, label, count, i == 0, 64))

    cards = [
        ("How Rain Forms", "rain"), ("Why the Moon Changes Shape", "moon"), ("How We Hear", "ear"),
        ("How Plants Drink Water", "plant"), ("How a Seed Grows", "seed"), ("How a Bicycle Moves", "bike"),
    ]
    for i, (title, cover) in enumerate(cards):
        col, row = i % 3, i // 3
        x = 276 + col * 232
        y = 224 + row * 250
        children.append(rect(x, y, 208, 236, CARD, 18, clip=True))
        children.append(image(x + 8, y + 8, 192, 152, COVERS[cover], 12))
        children.append(text(x + 12, y + 170, title, 12, INK, "700", 184, 34))
        children.append(text(x + 12, y + 208, "科普 · 2 页", 9, MUTED, "400", 184, 14))
    return frame("03 平板 · 深色系列侧栏 + 三栏", 860, 0, 960, 760, children)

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

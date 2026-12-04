"""词书封面渲染：系列配色 + 矢量插画 + 中文标题排版。

素材：tools/syllabus/cover_art/*.png（12 张扁平矢量插画，单色主体 + 浅底）
输出：900x1350 JPEG，键名即 book_id，对应 OSS `misc/wordbook-covers/{book_id}.jpg`

用法：
  python3 tools/syllabus/render_wordbook_covers.py --catalog /tmp/reg_catalog.json --out /tmp/covers_v6
  python3 tools/syllabus/render_wordbook_covers.py --app --out /tmp/appcovers_v6
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
ART = HERE / "cover_art"
W, H = 900, 1350

# macOS 字体；Linux 回落到 Noto CJK
FONT_SERIF = [
    "/System/Library/Fonts/Supplemental/Songti.ttc",
    "/usr/share/fonts/opentype/noto/NotoSerifCJK-Bold.ttc",
]
FONT_SANS = [
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
]
FONT_SANS_BOLD = [
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Black.ttc",
]

SERIES = {
    "ky":        dict(bg="#1F3D34", accent="#C9A24B", label="考研英语", art=["peak", "stairs"]),
    "pep":       dict(bg="#FBF1DE", accent="#E08A2E", label="小学英语", art=["tree", "plane"]),
    "sh":        dict(bg="#2E4370", accent="#D9B36A", label="高考英语", art=["stairs", "door", "peak"]),
    "jh":        dict(bg="#245F6B", accent="#D3B57C", label="初中英语", art=["door", "tree"]),
    "college":   dict(bg="#8C3B2E", accent="#E2BE85", label="大学四六级", art=["arch", "stairs"]),
    "abroad":    dict(bg="#14424A", accent="#D8B77A", label="出国留学", art=["globe", "plane"]),
    "tem":       dict(bg="#4B2E63", accent="#D6B57C", label="英语专业", art=["compass", "peak"]),
    "grad":      dict(bg="#33363B", accent="#B0764A", label="考研考博", art=["peak", "compass"]),
    "pro":       dict(bg="#56677A", accent="#DCC79B", label="专业词汇", art=["compass", "city"]),
    "original":  dict(bg="#F5F1E8", accent="#2E7D6B", label="原创教材", art=["tree", "lamp"]),
    "biz":       dict(bg="#6B1F2A", accent="#DDB878", label="商务职场", art=["city", "bridge"]),
    "speech":    dict(bg="#3FA08C", accent="#F6F1E2", label="语音口语", art=["wave", "plane"]),
    "pattern":   dict(bg="#8A4B3A", accent="#E4C592", label="语块句型", art=["wave", "lamp"]),
    "nce":       dict(bg="#1F2A44", accent="#CFA96A", label="新概念英语", art=["lamp", "door"]),
    "cambridge": dict(bg="#2B4B6F", accent="#D9C08A", label="剑桥五级", art=["bridge", "arch"]),
    "hfreq":     dict(bg="#7A4A1F", accent="#EBD3A6", label="高频核心词", art=["stairs", "tree"]),
    "atlas":     dict(bg="#1B3A4B", accent="#CFB07A", label="情景插画", art=["globe", "arch"]),
    "memory":    dict(bg="#124A45", accent="#D8B77A", label="情景记忆", art=["globe", "lamp"]),
    "active":    dict(bg="#2A2F3A", accent="#D0A96B", label="主动词汇", art=["city", "tree"]),
    "plain":     dict(bg="#6E655C", accent="#DFCBAA", label="词书", art=["plane", "tree"]),
}

TAG_SERIES = {
    "KY": "ky",
    "GRAD": "grad",
    "PHD": "grad",
    "PEP3": "pep",
    "K12": "pep",
    "SH": "sh",
    "GK": "sh",
    "JH": "jh",
    "ZK": "jh",
    "COLLEGE": "college",
    "CET4": "college",
    "CET6": "college",
    "CET": "college",
    "IELTS": "abroad",
    "TOEFL": "abroad",
    "GRE": "abroad",
    "GMAT": "abroad",
    "TEM4": "tem",
    "TEM8": "tem",
    "TEM": "tem",
    "TOEIC": "biz",
    "BEC": "biz",
    "SPEAK": "speech",
    "CHUNK": "pattern",
    "PATTERN": "pattern",
    "IDIOM": "pattern",
    "WEEKLY": "pattern",
    "NCE": "nce",
    "NCE-YLE": "nce",
    "KET": "cambridge",
    "PET": "cambridge",
    "FCE": "cambridge",
    "CAE": "cambridge",
    "HF1K": "hfreq",
    "HF2K": "hfreq",
    "HF3K": "hfreq",
    "ATLAS": "atlas",
    "ATLAS-A1": "atlas",
    "ATLAS-A2": "atlas",
    "ATLAS-B1": "atlas",
    "ATLAS-B2": "atlas",
    "ATLAS-C1": "atlas",
    "ATLAS-C2": "atlas",
    "MEMORY": "memory",
    "ACTIVE": "active",
    "ORIGINAL": "original",
    "OTHER": "pro",
}

TITLE_HINTS = [
    ("情景记忆", "memory"),
    ("新概念", "nce"),
    ("剑桥", "cambridge"),
    ("雅思", "abroad"),
    ("托福", "abroad"),
    ("考研", "ky"),
    ("高考", "sh"),
    ("高中", "sh"),
    ("中考", "jh"),
    ("初中", "jh"),
    ("小学", "pep"),
    ("四六级", "college"),
    ("专四", "tem"),
    ("专八", "tem"),
    ("商务", "biz"),
]

TAG_CHIP = {
    "GK": "高考考纲", "SH": "高中课标", "ZK": "中考考纲", "JH": "初中课标",
    "K12": "课标适配", "PEP3": "人教 PEP",
    "KY": "考研大纲", "GRAD": "考研拓展", "PHD": "考博词汇",
    "COLLEGE": "大学英语", "CET4": "四级核心", "CET6": "六级核心", "CET": "四六级",
    "IELTS": "雅思", "TOEFL": "托福", "GRE": "GRE", "GMAT": "GMAT",
    "TEM4": "专四", "TEM8": "专八", "TEM": "专业英语",
    "TOEIC": "托业", "BEC": "商务英语",
    "SPEAK": "口语表达", "CHUNK": "口语语块", "PATTERN": "日常句型",
    "IDIOM": "短句习语", "WEEKLY": "每周十句",
    "NCE": "新概念", "NCE-YLE": "少儿新概念",
    "KET": "KET 入门", "PET": "PET 中级", "FCE": "FCE 进阶", "CAE": "CAE 高级",
    "HF1K": "基础 1000", "HF2K": "进阶 2000", "HF3K": "扩展 3000",
    "ATLAS": "分级读物", "ATLAS-A1": "A1 入门", "ATLAS-A2": "A2 基础",
    "ATLAS-B1": "B1 进阶", "ATLAS-B2": "B2 中高", "ATLAS-C1": "C1 高级", "ATLAS-C2": "C2 精通",
    "MEMORY": "情景记忆", "ACTIVE": "主动词汇", "ORIGINAL": "原创教材", "OTHER": "专业词汇",
}

TOKEN = re.compile(r"[A-Za-z0-9]+(?:['’.\-][A-Za-z0-9]+)*|·|[\u4e00-\u9fff]|\s+|.")


def hex_rgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def mix(a, b, t: float) -> tuple[int, int, int]:
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))  # type: ignore[return-value]


def lum(c) -> float:
    r, g, b = c
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def load_font(candidates: list[str], size: int) -> ImageFont.FreeTypeFont:
    for path in candidates:
        if Path(path).exists():
            try:
                return ImageFont.truetype(path, size, index=1 if path.endswith(".ttc") else 0)
            except OSError:
                try:
                    return ImageFont.truetype(path, size)
                except OSError:
                    continue
    raise SystemExit("找不到可用中文字体")


def spaced(draw, xy, text, font, fill, tracking=0.0):
    x, y = xy
    for ch in text:
        draw.text((x, y), ch, font=font, fill=fill)
        x += draw.textlength(ch, font=font) + tracking


def wrap(draw, text: str, font, limit: int) -> list[str]:
    lines, cur, width = [], "", 0.0
    for tok in TOKEN.findall(text):
        if tok.isspace():
            if cur and not cur.endswith(" "):
                cur += " "
                width += draw.textlength(" ", font=font)
            continue
        w = draw.textlength(tok, font=font)
        if width + w > limit and cur.strip():
            lines.append(cur.strip())
            cur, width = tok, w
        else:
            cur += tok
            width += w
    if cur.strip():
        lines.append(cur.strip())
    lines = lines or [text]

    # 末行过短（孤字）时按字数均分，避免「配」这种单字落单
    if (
        len(lines) > 1
        and draw.textlength(lines[-1], font=font) < limit * 0.52
        and not re.search(r"[A-Za-z0-9]", text)
    ):
        flat = "".join(lines)
        n = len(lines)
        per = -(-len(flat) // n)
        lines = [flat[i : i + per] for i in range(0, len(flat), per)]
    return lines


def duotone(path: Path, size, dark, mid, light) -> Image.Image:
    """三阶上色：深色主体 / 中间调 / 底色，保持插画的平涂质感。"""
    img = Image.open(path).convert("L")
    img = ImageOps.autocontrast(img, cutoff=1)
    img = ImageOps.fit(img, size, Image.LANCZOS)

    table = []
    for channel in range(3):
        for v in range(256):
            if v >= 238:
                table.append((dark, mid, light)[2][channel])
            elif v >= 96:
                table.append((dark, mid, light)[1][channel])
            else:
                table.append((dark, mid, light)[0][channel])
    return img.convert("RGB").point(table)


def render(book_id: str, title: str, series_key: str, tag: str = "") -> Image.Image:
    conf = SERIES[series_key]
    base_bg = hex_rgb(conf["bg"])
    accent = hex_rgb(conf["accent"])

    seed = int(hashlib.sha1(book_id.encode()).hexdigest()[:8], 16)
    bg = mix(base_bg, accent, 0.02 + (seed % 7) * 0.011)
    light_bg = lum(bg) > 150
    ink = mix(bg, (20, 18, 16), 0.86) if light_bg else mix(bg, (255, 253, 246), 0.93)
    muted = mix(ink, bg, 0.42)

    canvas = Image.new("RGB", (W, H), bg)
    draw = ImageDraw.Draw(canvas)

    # 顶部：系列眉标 + 细线
    eyebrow_font = load_font(FONT_SANS_BOLD, 26)
    spaced(draw, (84, 44), conf["label"], eyebrow_font, accent, tracking=3)
    draw.rectangle([84, 104, 816, 105], fill=mix(bg, accent, 0.45))

    # 插画板
    plate_box = (84, 136, 816, 648)
    plate_bg = mix(bg, (255, 255, 255), 0.10 if not light_bg else 0.55)
    plate = Image.new("RGB", (W, H), bg)
    pd = ImageDraw.Draw(plate)
    pd.rounded_rectangle(plate_box, radius=10, fill=plate_bg)
    art_name = conf["art"][seed % len(conf["art"])]
    art_path = ART / f"{art_name}.png"
    if art_path.exists():
        inner = (plate_box[0] + 18, plate_box[1] + 12, plate_box[2] - 18, plate_box[3] - 12)
        art = duotone(
            art_path,
            (inner[2] - inner[0], inner[3] - inner[1]),
            mix(accent, (0, 0, 0), 0.10),
            mix(bg, accent, 0.58),
            plate_bg,
        )
        canvas.paste(art, (inner[0], inner[1]))
    draw.rounded_rectangle(plate_box, radius=10, outline=mix(bg, accent, 0.42), width=2)

    # 标题 + 系列 chip
    limit = 700
    sizes = [92, 84, 76, 68, 60, 54, 48, 42, 38, 34]
    chosen = None
    for size in sizes:
        font = load_font(FONT_SERIF, size)
        lines = wrap(draw, title, font, limit)
        line_h = round(size * 1.34)
        block = len(lines) * line_h
        if len(lines) <= 4 and block <= 400:
            chosen = (font, lines, line_h, block, size)
            break
    if chosen is None:
        font = load_font(FONT_SERIF, 34)
        lines = wrap(draw, title, font, limit)
        line_h = 46
        chosen = (font, lines, line_h, len(lines) * line_h, 34)

    font, lines, line_h, block, size = chosen
    chip_h = 46 if TAG_CHIP.get((tag or "").upper()) else 0
    gap = 38 if chip_h else 4
    total = block + gap + chip_h
    top = 672 + max(0, (410 - total) // 2)

    y = top
    for line in lines:
        w = draw.textlength(line, font=font)
        draw.text(((W - w) / 2, y), line, font=font, fill=ink)
        y += line_h

    chip_text = TAG_CHIP.get((tag or "").upper(), "")
    chip_font = load_font(FONT_SANS_BOLD, 22)
    chip_w = draw.textlength(chip_text, font=chip_font) + 44
    cy = y + gap - 8
    if chip_h:
      draw.rounded_rectangle(
        [(W - chip_w) / 2, cy, (W + chip_w) / 2, cy + chip_h],
          radius=chip_h // 2,
          fill=accent,
      )
      chip_ink = (26, 22, 18) if lum(accent) > 150 else (252, 250, 244)
      draw.text(
          ((W - draw.textlength(chip_text, font=chip_font)) / 2, cy + 10),
          chip_text,
          font=chip_font,
          fill=chip_ink,
      )

    # 底部作者带
    draw.rectangle([84, 1216, 816, 1217], fill=mix(bg, accent, 0.45))
    brand_font = load_font(FONT_SANS_BOLD, 24)
    spaced(draw, (84, 1246), "ACQUIRE ENGLISH", brand_font, accent, tracking=2.2)
    tail2 = "爱快词书"
    t2 = load_font(FONT_SANS, 20)
    draw.text((816 - draw.textlength(tail2, font=t2), 1250), tail2, font=t2, fill=muted)

    return canvas


def series_for(tag: str, title: str) -> str:
    key = TAG_SERIES.get((tag or "").upper())
    if key:
        return key
    for word, skey in TITLE_HINTS:
        if word in title:
            return skey
    return "plain"


APP_BOOKS = [
    ("scene_memory_cover", "情景记忆", "memory"),
    ("current_word_book_cover", "当前词书", "atlas"),
]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", help="含 items[] 的 JSON")
    ap.add_argument("--registry", help="services/api/data/syllabus/_covers/registry.json")
    ap.add_argument("--app", action="store_true", help="只渲染 App 首页两张本地封面")
    ap.add_argument("--out", required=True)
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    jobs: list[tuple[str, str, str]] = []
    if args.app:
        jobs = [(b, t, s, "") for b, t, s in APP_BOOKS]
    else:
        raw = json.loads(Path(args.registry or args.catalog).read_text("utf-8"))
        items = raw.get("items", raw)
        if isinstance(items, dict):
            rows = [(k, v.get("title", k), v.get("examTag", "")) for k, v in items.items()]
        else:
            rows = [(v["id"], v.get("title", v["id"]), v.get("examTag", "")) for v in items]
        jobs = [(bid, title, series_for(tag, title), tag) for bid, title, tag in rows]

    if args.limit:
        jobs = jobs[: args.limit]

    for book_id, title, series_key, tag in jobs:
        img = render(book_id, title, series_key, tag)
        img.save(out / f"{book_id}.jpg", quality=88, optimize=True, progressive=True)

    print(f"{len(jobs)} covers -> {out}")


if __name__ == "__main__":
    main()

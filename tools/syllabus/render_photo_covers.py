"""写实摄影风格词书封面：全幅照片 + 底部渐变 + 中文标题排版。

素材：tools/syllabus/photo_art/*.jpg（15 张写实场景照）
输出：900x1350 JPEG，文件名 = book_id，对应 OSS `misc/wordbook-covers/{book_id}.jpg`

用法：
  python3 tools/syllabus/render_photo_covers.py --registry services/api/data/syllabus/_covers/registry.json --out /tmp/covers_photo
  python3 tools/syllabus/render_photo_covers.py --app --out /tmp/appcovers_photo
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
ART = HERE / "photo_art"
W, H = 900, 1350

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
    "ky":        dict(bg="#1F3D34", accent="#D8B472", label="考研英语", art=["mountain", "library", "drafting"]),
    "pep":       dict(bg="#E9A24A", accent="#FFF3DA", label="小学英语", art=["plant", "classroom"]),
    "sh":        dict(bg="#2E4370", accent="#E2C48A", label="高考英语", art=["classroom", "library", "autumn", "mountain"]),
    "jh":        dict(bg="#245F6B", accent="#D8BE8C", label="初中英语", art=["corridor", "classroom", "autumn"]),
    "college":   dict(bg="#8C3B2E", accent="#EBCB9A", label="大学四六级", art=["arches", "library", "autumn"]),
    "abroad":    dict(bg="#14424A", accent="#DEC08A", label="出国留学", art=["globe", "city", "mountain"]),
    "tem":       dict(bg="#4B2E63", accent="#DCC08C", label="英语专业", art=["drafting", "library", "arches"]),
    "grad":      dict(bg="#33363B", accent="#C08A5E", label="考研考博", art=["library", "mountain", "drafting"]),
    "pro":       dict(bg="#56677A", accent="#E2D0AE", label="专业词汇", art=["drafting", "camera", "library"]),
    "original":  dict(bg="#2E7D6B", accent="#F0E6CE", label="原创教材", art=["plant", "cafe", "bridge"]),
    "biz":       dict(bg="#6B1F2A", accent="#E0BE86", label="商务职场", art=["city", "cafe", "drafting"]),
    "speech":    dict(bg="#3FA08C", accent="#FFF6E4", label="语音口语", art=["mic", "cafe", "classroom"]),
    "pattern":   dict(bg="#8A4B3A", accent="#EAC9A0", label="语块句型", art=["cafe", "mic", "plant"]),
    "nce":       dict(bg="#1F2A44", accent="#D6B478", label="新概念英语", art=["lampnight", "corridor", "bridge"]),
    "cambridge": dict(bg="#2B4B6F", accent="#DFC694", label="剑桥五级", art=["arches", "bridge", "library"]),
    "hfreq":     dict(bg="#7A4A1F", accent="#F0D9AE", label="高频核心词", art=["library", "classroom", "drafting"]),
    "atlas":     dict(bg="#1B3A4B", accent="#D6B886", label="情景插画", art=["bridge", "city", "globe", "autumn"]),
    "memory":    dict(bg="#124A45", accent="#D9BC8E", label="情景记忆", art=["camera", "lampnight", "globe"]),
    "active":    dict(bg="#2A2F3A", accent="#D3AF78", label="主动词汇", art=["city", "cafe", "mic"]),
    "plain":     dict(bg="#5C554E", accent="#E3D2B6", label="词书", art=["classroom", "plant", "library"]),
}

TAG_SERIES = {
    "KY": "ky", "GRAD": "grad", "PHD": "grad",
    "PEP3": "pep", "K12": "pep",
    "SH": "sh", "GK": "sh",
    "JH": "jh", "ZK": "jh",
    "COLLEGE": "college", "CET4": "college", "CET6": "college", "CET": "college",
    "IELTS": "abroad", "TOEFL": "abroad", "GRE": "abroad", "GMAT": "abroad",
    "TEM4": "tem", "TEM8": "tem", "TEM": "tem",
    "TOEIC": "biz", "BEC": "biz",
    "SPEAK": "speech",
    "CHUNK": "pattern", "PATTERN": "pattern", "IDIOM": "pattern", "WEEKLY": "pattern",
    "NCE": "nce", "NCE-YLE": "nce",
    "KET": "cambridge", "PET": "cambridge", "FCE": "cambridge", "CAE": "cambridge",
    "HF1K": "hfreq", "HF2K": "hfreq", "HF3K": "hfreq",
    "ATLAS": "atlas", "ATLAS-A1": "atlas", "ATLAS-A2": "atlas",
    "ATLAS-B1": "atlas", "ATLAS-B2": "atlas", "ATLAS-C1": "atlas", "ATLAS-C2": "atlas",
    "MEMORY": "memory", "ACTIVE": "active", "ORIGINAL": "original", "OTHER": "pro",
}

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

TITLE_HINTS = [
    ("情景记忆", "memory"), ("新概念", "nce"), ("剑桥", "cambridge"),
    ("雅思", "abroad"), ("托福", "abroad"), ("考研", "ky"),
    ("高考", "sh"), ("高中", "sh"), ("中考", "jh"), ("初中", "jh"),
    ("小学", "pep"), ("四六级", "college"), ("专四", "tem"), ("专八", "tem"),
    ("商务", "biz"),
]

TOKEN = re.compile(r"[A-Za-z0-9]+(?:['’.\-][A-Za-z0-9]+)*|·|[\u4e00-\u9fff]|\s+|.")


def hex_rgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def mix(a, b, t: float) -> tuple[int, int, int]:
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))  # type: ignore[return-value]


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

    if (
        len(lines) > 1
        and draw.textlength(lines[-1], font=font) < limit * 0.52
        and not re.search(r"[A-Za-z0-9]", text)
    ):
        flat = "".join(lines)
        per = -(-len(flat) // len(lines))
        lines = [flat[i : i + per] for i in range(0, len(flat), per)]
    return lines


def photo_layer(name: str, seed: int, bg, mirror: bool) -> Image.Image:
    img = Image.open(ART / f"{name}.jpg").convert("RGB")
    if mirror:
        img = ImageOps.mirror(img)

    scale = H / img.height * 1.06
    img = img.resize((max(W, round(img.width * scale)), round(img.height * scale)), Image.LANCZOS)
    max_dx = max(0, img.width - W)
    dx = int(max_dx * ((seed % 11) / 10)) if max_dx else 0
    dy = int(max(0, img.height - H) * ((seed % 5) / 4))
    img = img.crop((dx, dy, dx + W, dy + H))

    img = ImageEnhance.Color(img).enhance(0.94)
    img = ImageEnhance.Contrast(img).enhance(1.06)
    # 向系列色靠拢，保证一套书有统一调性
    return Image.blend(img, Image.new("RGB", img.size, bg), 0.14)


def vignette(img: Image.Image) -> Image.Image:
    yy, xx = np.mgrid[0:H, 0:W]
    cx, cy = W / 2, H * 0.42
    r = np.sqrt(((xx - cx) / (W * 0.78)) ** 2 + ((yy - cy) / (H * 0.82)) ** 2)
    mask = np.clip((r - 0.55) / 0.75, 0, 1) ** 1.5 * 0.55
    arr = np.asarray(img).astype(np.float32)
    arr *= (1 - mask)[..., None]
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))


def scrim(img: Image.Image, color, top: int = 400, bot_alpha: float = 0.99) -> Image.Image:
    """两层压暗：整幅缓升 + 标题带额外加厚，保证标题永远压得住画面。"""
    arr = np.asarray(img).astype(np.float32)
    ys = np.arange(H, dtype=np.float32)
    base = bot_alpha * np.clip((ys - top) / (H - top), 0, 1) ** 0.5
    band = np.clip((ys - 930) / 190, 0, 1) * 0.35
    alpha = np.clip(base + band, 0, 1)[:, None, None]
    layer = np.array(color, dtype=np.float32)[None, None, :]
    arr = arr * (1 - alpha) + layer * alpha
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))


def render(book_id: str, title: str, series_key: str, tag: str = "") -> Image.Image:
    conf = SERIES[series_key]
    bg = hex_rgb(conf["bg"])
    accent = hex_rgb(conf["accent"])
    seed = int(hashlib.sha1(book_id.encode()).hexdigest()[:8], 16)

    art_name = conf["art"][seed % len(conf["art"])]
    img = photo_layer(art_name, seed, bg, mirror=(seed // 7) % 2 == 1)
    img = vignette(img)

    dark = mix(bg, (10, 9, 8), 0.74)
    img = scrim(img, dark)

    draw = ImageDraw.Draw(img)
    cream = (247, 243, 234)

    # 顶部眉标
    eb = load_font(FONT_SANS_BOLD, 25)
    spaced(draw, (84, 62), conf["label"], eb, mix(cream, dark, 0.05), tracking=3.4)
    draw.rectangle([84, 108, 190, 110], fill=mix(accent, dark, 0.1))

    # 标题：左对齐、向上堆叠、底边固定
    limit = 700
    chosen = None
    font = lines = None
    for size in [96, 88, 80, 72, 64, 58, 52, 46, 42, 38, 34]:
        f = load_font(FONT_SERIF, size)
        ls = wrap(draw, title, f, limit)
        if len(ls) <= 3 and max(draw.textlength(x, font=f) for x in ls) <= limit:
            font, lines, chosen = f, ls, size
            break
    if lines is None:
        chosen = 34
        font = load_font(FONT_SERIF, 34)
        lines = wrap(draw, title, font, limit)

    line_h = round(chosen * 1.30)
    y = 1132 - len(lines) * line_h

    chip_text = TAG_CHIP.get((tag or "").upper(), "")
    if chip_text:
        cf = load_font(FONT_SANS_BOLD, 22)
        spaced(draw, (86, y - 52), chip_text, cf, accent, tracking=2.6)

    for line in lines:
        draw.text((84, y), line, font=font, fill=cream)
        y += line_h

    # 底部品牌带
    draw.rectangle([84, 1212, 816, 1213], fill=mix(cream, dark, 0.72))
    bf = load_font(FONT_SANS_BOLD, 23)
    spaced(draw, (84, 1242), "ACQUIRE ENGLISH", bf, mix(cream, dark, 0.15), tracking=2.2)
    tf = load_font(FONT_SANS, 20)
    tail = "爱快词书"
    draw.text((816 - draw.textlength(tail, font=tf), 1246), tail, font=tf, fill=mix(cream, dark, 0.32))

    return img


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
    ap.add_argument("--registry", help="registry.json 路径（直接用它的 items）")
    ap.add_argument("--app", action="store_true")
    ap.add_argument("--out", required=True)
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    if args.app:
        jobs = [(b, t, s, "") for b, t, s in APP_BOOKS]
    else:
        raw = json.loads(Path(args.registry or args.catalog).read_text("utf-8"))
        items = raw.get("items", raw)
        if isinstance(items, dict):
            rows = [(k, v.get("title", k), v.get("examTag", "")) for k, v in items.items()]
        else:
            rows = [(v["id"], v.get("title", v["id"]), v.get("examTag", "")) for v in items]
        jobs = [(bid, t, series_for(tag, t), tag) for bid, t, tag in rows]

    if args.limit:
        jobs = jobs[: args.limit]

    for book_id, title, series_key, tag in jobs:
        render(book_id, title, series_key, tag).save(
            out / f"{book_id}.jpg", quality=80, optimize=True, progressive=True
        )
    print(f"{len(jobs)} covers -> {out}")


if __name__ == "__main__":
    main()

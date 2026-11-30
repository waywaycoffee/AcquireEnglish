"""Generate rich_word_card.pen JSON and PNG preview exports (design-only)."""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parent.parent.parent
EXPORT = ROOT / "exports" / "rich-word-card"
PEN_PATH = ROOT / "rich_word_card.pen"
ATLAS_WEBP = REPO / "tmp" / "wordcard-ui-preview" / "atlas-motivate.webp"

W, H = 390, 844
BG = "#12181A"
CARD = "#1C2428"
CARD2 = "#242C32"
GREEN = "#B8F174"
GREEN_DIM = "#7BC96F"
TEXT = "#F2F4F5"
MUTED = "#8E9AA3"
BORDER = "#2E383C"
WARN = "#E8B86D"
ILLUS = "#2A3D45"


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore


def font(size: int, bold: bool = False):
    candidates = [
        "C:/Windows/Fonts/msyhbd.ttc" if bold else "C:/Windows/Fonts/msyh.ttc",
        "C:/Windows/Fonts/segoeui.ttf",
    ]
    for path in candidates:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def text_el(draw, xy, s, f, fill, anchor=None):
    draw.text(xy, s, font=f, fill=fill, anchor=anchor)


def rounded_rect(draw, box, r, fill, outline=None):
    draw.rounded_rectangle(box, radius=r, fill=fill, outline=outline)


def progress_bar(draw, y, current=12, total=30):
    f_sm = font(11)
    text_el(draw, (24, y), f"今日背词 · 插画词书  {current}/{total}", f_sm, MUTED)
    bx = (24, y + 22, W - 24, y + 28)
    rounded_rect(draw, bx, 4, BORDER)
    pw = int((W - 48) * current / total)
    rounded_rect(draw, (24, y + 22, 24 + pw, y + 28), 4, GREEN_DIM)


def fsrs_bar(draw, y=748):
    labels = [("忘记", "#5C4545", "#E8A0A0"), ("模糊", "#4A4428", WARN),
              ("记得", "#2A3D2A", GREEN_DIM), ("掌握", "#1E3A28", GREEN)]
    gap = 8
    bw = (W - 48 - gap * 3) // 4
    x = 24
    f = font(13, True)
    for label, bg, fg in labels:
        rounded_rect(draw, (x, y, x + bw, y + 44), 12, bg)
        text_el(draw, (x + bw // 2, y + 22), label, f, fg, anchor="mm")
        x += bw + gap
    f2 = font(10)
    text_el(draw, (W // 2, y + 56), "爱快英语 · FSRS 自评", f2, MUTED, anchor="mm")


def tab_bar(draw, y, active: int, locked: bool = False):
    tabs = ["讲解", "影视", "例句", "拼读", "词根", "联想"]
    tw = (W - 32) // 6
    x = 16
    f = font(10)
    fb = font(10, True)
    for i, t in enumerate(tabs):
        is_on = i == active and not locked
        bg = "#243028" if is_on else CARD
        fg = GREEN if is_on else (MUTED if not locked else "#5A6268")
        rounded_rect(draw, (x, y, x + tw - 2, y + 32), 8, bg,
                     outline=GREEN if is_on else BORDER)
        if locked:
            t = t + ("🔒" if i > 0 else "")
        text_el(draw, (x + (tw - 2) // 2, y + 16), t, fb if is_on else f, fg, anchor="mm")
        x += tw


def _paste_atlas(img: Image.Image, box: tuple[int, int, int, int]) -> None:
    if not ATLAS_WEBP.is_file():
        return
    try:
        art = Image.open(ATLAS_WEBP).convert("RGB")
        x0, y0, x1, y1 = box
        art = art.resize((x1 - x0, y1 - y0), Image.Resampling.LANCZOS)
        img.paste(art, (x0, y0))
    except OSError:
        pass


def hero_illus(draw, box, word_hidden: bool, img: Image.Image | None = None):
    rounded_rect(draw, box, 16, ILLUS)
    if img is not None:
        _paste_atlas(img, box)
    # stylized mountain climber placeholder (fallback / overlay accents)
    x0, y0, x1, y1 = box
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    draw.ellipse((cx - 36, y0 + 28, cx + 36, y0 + 100), fill="#3D5A68")
    draw.polygon([(cx, y0 + 50), (x0 + 40, y1 - 24), (x1 - 40, y1 - 24)], fill="#4A6B78")
    draw.line([(cx, cy), (cx, y1 - 60)], fill=GREEN, width=3)
    f = font(11)
    text_el(draw, (x0 + 14, y1 - 22), "情景插画 · 爱快英语", f, MUTED)
    if word_hidden:
        f_big = font(28, True)
        text_el(draw, (W // 2, y0 + 24), "先回忆，再点揭晓", font(14), TEXT, anchor="mm")
        rounded_rect(draw, (x0 + 80, y1 - 70, x1 - 80, y1 - 30), 12, CARD2)
        text_el(draw, (W // 2, y1 - 50), "？？？", f_big, MUTED, anchor="mm")


def chrome_base(title: str):
    img = Image.new("RGB", (W, H), hex_rgb(BG))
    d = ImageDraw.Draw(img)
    f = font(12)
    text_el(d, (24, 14), "9:41", f, TEXT)
    text_el(d, (W - 24, 14), "5G ▰", f, TEXT, anchor="ra")
    text_el(d, (24, 44), title, font(14, True), GREEN)
    progress_bar(d, 72)
    return img, d


def save_frame(img: Image.Image, name: str):
    EXPORT.mkdir(parents=True, exist_ok=True)
    path = EXPORT / name
    img.save(path, "PNG", optimize=True)
    return path


def frame_01():
    img, d = chrome_base("‹  今日复习")
    box = (20, 118, W - 20, 368)
    hero_illus(d, box, word_hidden=True, img=img)
    f = font(13)
    rounded_rect(d, (20, 380, W - 20, 432), 14, CARD)
    text_el(d, (36, 398), "💡 看插画联想词义，英文已隐藏", f, MUTED)
    text_el(d, (36, 418), "揭晓后可浏览讲解、影视、例句等页签", font(11), BORDER)
    tab_bar(d, 448, active=0, locked=True)
    rounded_rect(d, (20, 492, W - 20, 620), 16, CARD)
    text_el(d, (W // 2, 530), "页签内容已锁定", font(15, True), MUTED, anchor="mm")
    text_el(d, (W // 2, 560), "点击「揭晓」解锁影视片段、例句朗读", font(12), MUTED, anchor="mm")
    text_el(d, (W // 2, 590), "拼读 · 词根 · 联想", font(12), "#5A6268", anchor="mm")
    rounded_rect(d, (20, 648, W - 20, 704), 14, GREEN_DIM)
    text_el(d, (W // 2, 676), "揭晓答案", font(16, True), BG, anchor="mm")
    fsrs_bar(d)
    return save_frame(img, "01_recognition_front.png")


def frame_02():
    img, d = chrome_base("‹  今日复习")
    box = (20, 118, W - 20, 300)
    rounded_rect(d, box, 16, ILLUS)
    _paste_atlas(img, box)
    x0, y0, x1, y1 = box
    d.rectangle((x0, y1 - 72, x1, y1), fill="#1A222680")
    text_el(d, (32, y1 - 58), "perseverance", font(22, True), TEXT)
    text_el(d, (32, y1 - 32), "/ˌpɜːsɪˈvɪərəns/  🔊", font(11), GREEN)
    text_el(d, (x1 - 120, y1 - 48), "毅力；坚持不懈", font(13), GREEN, anchor="ra")
    tab_bar(d, 316, active=0)
    rounded_rect(d, (20, 358, W - 20, 520), 16, CARD)
    text_el(d, (32, 376), "讲解", font(13, True), GREEN)
    text_el(d, (32, 402), "n. 面对困难仍持续努力；常与 through / in 搭配。", font(13), TEXT)
    text_el(d, (32, 440), "His perseverance through failure inspired the team.", font(12), MUTED)
    rounded_rect(d, (32, 472, W - 52, 508), 12, "#243028")
    text_el(d, (44, 490), "✨ 你能坚持到这里，就是在练 perseverance。", font(12), GREEN)
    fsrs_bar(d)
    return save_frame(img, "02_reveal_gloss_tab.png")


def frame_03():
    img, d = chrome_base("‹  今日复习")
    rounded_rect(d, (20, 118, W - 20, 280), 16, CARD2)
    text_el(d, (32, 134), "perseverance", font(20, True), TEXT)
    text_el(d, (32, 162), "毅力", font(13), GREEN)
    tab_bar(d, 292, active=1)
    rounded_rect(d, (20, 334, W - 20, 430), 14, "#1A1418")
    text_el(d, (W // 2, 360), "▶  情景片段预览", font(12), MUTED, anchor="mm")
    # film strip
    for i, t in enumerate(["00:12", "00:14", "00:16", "00:18"]):
        sx = 32 + i * 82
        rounded_rect(d, (sx, 378, sx + 74, 418), 6, "#3A3238")
        text_el(d, (sx + 37, 398), t, font(9), MUTED, anchor="mm")
    text_el(d, (32, 448), "《追梦少年》· 演讲桥段  约 8 秒", font(11), MUTED)
    rounded_rect(d, (20, 462, W - 20, 540), 16, CARD)
    text_el(d, (32, 480), "“Success is no accident. It is hard work, perseverance…”", font(11), TEXT)
    text_el(d, (32, 508), "爱快 · 情景词：用真实影视语境记住 perseverance", font(11), GREEN)
    rounded_rect(d, (20, 556, W - 20, 612), 14, GREEN_DIM)
    text_el(d, (W // 2, 584), "看情景片段", font(15, True), BG, anchor="mm")
    fsrs_bar(d)
    return save_frame(img, "03_tab_video_scene.png")


def frame_04():
    img, d = chrome_base("‹  今日复习")
    tab_bar(d, 118, active=2)
    rounded_rect(d, (20, 162, W - 20, 280), 16, CARD)
    text_el(d, (32, 180), "例句 1", font(11, True), GREEN)
    text_el(d, (52, 204), "Her perseverance paid off after years of practice.", font(12), TEXT)
    text_el(d, (52, 228), "多年练习后，她的坚持终见回报。", font(11), MUTED)
    text_el(d, (W - 44, 216), "🔊", font(16), GREEN, anchor="mm")
    rounded_rect(d, (20, 296, W - 20, 400), 16, CARD)
    text_el(d, (32, 314), "例句 2", font(11, True), GREEN)
    text_el(d, (52, 338), "Through perseverance, he finished the marathon.", font(12), TEXT)
    text_el(d, (52, 362), "凭着毅力，他跑完了马拉松。", font(11), MUTED)
    text_el(d, (W - 44, 350), "🔊", font(16), GREEN, anchor="mm")
    text_el(d, (32, 430), "点 🔊 跟读 · 爱快 TTS / 原声", font(11), MUTED)
    fsrs_bar(d)
    return save_frame(img, "04_tab_examples.png")


def frame_05():
    img, d = chrome_base("‹  今日复习")
    tab_bar(d, 118, active=3)
    rounded_rect(d, (20, 162, W - 20, 340), 16, CARD)
    text_el(d, (32, 180), "自然拼读 · 音节切分", font(13, True), GREEN)
    blocks = [("per", "#2A3840"), ("se", "#324650"), ("ver", "#3A5058"), ("ance", "#426068")]
    x = 32
    for syll, bg in blocks:
        rounded_rect(d, (x, 214, x + 68, 258), 10, bg, outline=GREEN_DIM)
        text_el(d, (x + 34, 236), syll, font(14, True), TEXT, anchor="mm")
        x += 76
    text_el(d, (32, 278), "重音在第 3 音节 ver：/ˌpɜː·sɪ·ˈvɪə·rəns/", font(12), TEXT)
    text_el(d, (32, 304), "🔗 per + sever + ance → 一直「承受」→ 坚持", font(11), GREEN)
    rounded_rect(d, (32, 328, 120, 362), 8, "#243028")
    text_el(d, (76, 345), "慢速读", font(11), GREEN, anchor="mm")
    fsrs_bar(d)
    return save_frame(img, "05_tab_phonics.png")


def frame_06():
    img, d = chrome_base("‹  今日复习")
    tab_bar(d, 118, active=4)
    rounded_rect(d, (20, 162, W - 20, 300), 16, CARD)
    text_el(d, (32, 180), "词根词缀", font(13, True), GREEN)
    parts = [("per-", "贯穿、彻底"), ("-sever-", "严肃、坚定"), ("-ance", "名词后缀")]
    y = 208
    for p, m in parts:
        rounded_rect(d, (32, y, 110, y + 32), 8, "#243028")
        text_el(d, (71, y + 16), p, font(12, True), GREEN, anchor="mm")
        text_el(d, (122, y + 16), m, font(12), TEXT, anchor="lm")
        y += 40
    text_el(d, (32, 292), "同根词", font(12, True), GREEN)
    chips = ["persist", "severe", "persevere"]
    x = 32
    for c in chips:
        rounded_rect(d, (x, 312, x + len(c) * 9 + 28, 342), 16, CARD2, outline=BORDER)
        text_el(d, (x + 14, 327), c, font(11), TEXT)
        x += len(c) * 9 + 36
    fsrs_bar(d)
    return save_frame(img, "06_tab_roots.png")


def frame_07():
    img, d = chrome_base("‹  今日复习")
    tab_bar(d, 118, active=5)
    sections = [
        ("同根", ["persevere", "persistence", "persistent"]),
        ("近义", ["determination", "tenacity", "grit"]),
        ("主题", ["growth mindset", "goal", "habit"]),
    ]
    y = 162
    for title, words in sections:
        text_el(d, (24, y), title, font(12, True), GREEN)
        y += 22
        x = 24
        for w in words:
            w_box = len(w) * 7 + 24
            rounded_rect(d, (x, y, x + w_box, y + 30), 14, CARD, outline=BORDER)
            text_el(d, (x + 12, y + 15), w, font(10), TEXT, anchor="lm")
            x += w_box + 8
            if x > W - 80:
                x = 24
                y += 38
        y += 44
    text_el(d, (24, y + 8), "点词可加入插画词书复习队列", font(11), MUTED)
    fsrs_bar(d)
    return save_frame(img, "07_tab_associations.png")


def frame_08():
    img, d = chrome_base("‹  今日复习")
    text_el(d, (24, 118), "页签条特写（紧凑 6 Tab）", font(14, True), TEXT)
    tab_bar(d, 156, active=0)
    tab_bar(d, 208, active=2)
    tab_bar(d, 260, active=4)
    f = font(11)
    specs = [
        "讲解：揭晓后默认落地页 · 释义 + 鼓励句",
        "影视：5–10 秒 strip +「看情景片段」",
        "例句 / 拼读 / 词根 / 联想：一屏内可扫读",
    ]
    y = 320
    for line in specs:
        text_el(d, (24, y), "· " + line, f, MUTED)
        y += 28
    fsrs_bar(d)
    return save_frame(img, "08_tab_bar_detail.png")


def pen_tabs(parent: str, y: int, active: int, locked: bool = False) -> list:
    tabs = ["讲解", "影视", "例句", "拼读", "词根", "联想"]
    tw = 56
    out = []
    x = 16
    for i, label in enumerate(tabs):
        on = i == active and not locked
        out.append({
            "type": "frame", "id": f"{parent}-tab-{i}", "x": x, "y": y,
            "width": tw, "height": 32, "fill": "#243028" if on else CARD,
            "cornerRadius": 8,
            "children": [{
                "type": "text", "id": f"{parent}-tabt-{i}",
                "fill": GREEN if on else (MUTED if not locked else "#5A6268"),
                "content": label + ("🔒" if locked and i > 0 else ""),
                "fontFamily": "Inter", "fontSize": 10,
                "fontWeight": "bold" if on else "normal",
            }],
        })
        x += tw + 2
    return out


def pen_fsrs(parent: str, y: int = 748) -> list:
    specs = [
        ("忘记", "#5C4545", "#E8A0A0"), ("模糊", "#4A4428", WARN),
        ("记得", "#2A3D2A", GREEN_DIM), ("掌握", "#1E3A28", GREEN),
    ]
    bw, gap, x0 = 78, 8, 24
    out = []
    for i, (label, bg, fg) in enumerate(specs):
        x = x0 + i * (bw + gap)
        out.append({
            "type": "frame", "id": f"{parent}-fsrs-{i}", "x": x, "y": y,
            "width": bw, "height": 44, "fill": bg, "cornerRadius": 12,
            "children": [{
                "type": "text", "id": f"{parent}-fsrst-{i}", "fill": fg,
                "content": label, "fontFamily": "Inter", "fontSize": 13, "fontWeight": "bold",
            }],
        })
    out.append({
        "type": "text", "id": f"{parent}-fsrs-foot", "x": 120, "y": y + 56,
        "content": "爱快英语 · FSRS 自评", "fontSize": 10, "fill": MUTED,
        "fontFamily": "Inter", "fontWeight": "normal",
    })
    return out


def build_pen_children() -> list:
    """Pen v2.25 frames mirroring PNG states (layout:none, x offsets)."""

    def txt(id_, x, y, content, size=13, bold=False, fill=TEXT):
        return {"type": "text", "id": id_, "x": x, "y": y, "content": content,
                "fontSize": size, "fontWeight": "bold" if bold else "normal",
                "fill": fill, "fontFamily": "Inter"}

    def frm(id_, name, x, children):
        return {"type": "frame", "id": id_, "name": name, "x": x, "y": 0,
                "width": 390, "height": 844, "fill": BG, "layout": "none", "children": children}

    def card_frame(id_, x, y, w, h, children):
        return {"type": "frame", "id": id_, "x": x, "y": y, "width": w, "height": h,
                "fill": CARD, "cornerRadius": 16, "children": children}

    chrome = lambda i: [
        txt(f"f{i}-time", 24, 14, "9:41", 12),
        txt(f"f{i}-brand", 24, 44, "‹  今日复习", 14, True, GREEN),
        txt(f"f{i}-prog", 24, 72, "今日背词 · 插画词书  12/30", 11, fill=MUTED),
        {"type": "frame", "id": f"f{i}-pbar", "x": 24, "y": 94, "width": 342, "height": 6,
         "fill": BORDER, "cornerRadius": 4, "children": [
            {"type": "frame", "id": f"f{i}-pfill", "width": 140, "height": 6,
             "fill": GREEN_DIM, "cornerRadius": 4},
        ]},
    ]

    frames_cfg = [
        ("01 认读正面", 0, 0, True, [
            card_frame("f0-hero", 20, 118, 350, 250, [
                txt("f0-illus-lbl", 14, 200, "情景插画 · 爱快英语", 11, fill=MUTED),
                txt("f0-hint", 60, 40, "先回忆，再点揭晓", 14, True),
                txt("f0-hide", 140, 180, "？？？", 28, True, MUTED),
            ]),
            card_frame("f0-tipc", 20, 380, 350, 52, [
                txt("f0-tip", 16, 16, "💡 看插画联想词义，英文已隐藏", 13, fill=MUTED),
            ]),
            card_frame("f0-lock", 20, 492, 350, 128, [
                txt("f0-lock1", 90, 28, "页签内容已锁定", 15, True, MUTED),
                txt("f0-lock2", 24, 58, "揭晓后解锁影视、例句、拼读…", 12, fill=MUTED),
            ]),
            {"type": "frame", "id": "f0-cta", "x": 20, "y": 648, "width": 350, "height": 56,
             "fill": GREEN_DIM, "cornerRadius": 14,
             "children": [txt("f0-ctat", 130, 18, "揭晓答案", 16, True, BG)]},
        ]),
        ("02 揭晓·讲解页签", 1, 0, False, [
            card_frame("f1-hero", 20, 118, 350, 182, [
                txt("f1-w", 12, 120, "perseverance", 22, True),
                txt("f1-ipa", 12, 148, "/ˌpɜːsɪˈvɪərəns/  🔊", 11, fill=GREEN),
                txt("f1-cn", 200, 132, "毅力；坚持不懈", 13, fill=GREEN),
            ]),
            card_frame("f1-body", 20, 358, 350, 162, [
                txt("f1-gt", 12, 12, "讲解", 13, True, GREEN),
                txt("f1-gloss", 12, 36, "n. 面对困难仍持续努力；常与 through / in 搭配。", 13),
                txt("f1-ex", 12, 72, "His perseverance through failure inspired the team.", 12, fill=MUTED),
                card_frame("f1-cheer", 12, 98, 326, 36, [
                    txt("f1-cheert", 8, 10, "✨ 你能坚持到这里，就是在练 perseverance。", 12, fill=GREEN),
                ]),
            ]),
        ]),
        ("03 页签·影视", 2, 1, False, [
            card_frame("f2-head", 20, 118, 350, 56, [
                txt("f2-w", 12, 10, "perseverance  ·  毅力", 15, True),
            ]),
            card_frame("f2-clip", 20, 334, 350, 96, [
                txt("f2-prev", 120, 12, "▶ 情景片段预览 strip", 12, fill=MUTED),
            ]),
            card_frame("f2-quote", 20, 462, 350, 78, [
                txt("f2-line", 12, 14, "Success is hard work, perseverance…", 11),
                txt("f2-brand", 12, 46, "爱快 · 情景词", 11, fill=GREEN),
            ]),
            {"type": "frame", "id": "f2-play", "x": 20, "y": 556, "width": 350, "height": 56,
             "fill": GREEN_DIM, "cornerRadius": 14,
             "children": [txt("f2-playt", 115, 18, "看情景片段", 15, True, BG)]},
        ]),
        ("04 页签·例句", 3, 2, False, []),
        ("05 页签·拼读", 4, 3, False, []),
        ("06 页签·词根", 5, 4, False, []),
        ("07 页签·联想", 6, 5, False, []),
        ("08 页签条特写", 7, 0, False, [
            txt("f7-title", 24, 118, "页签条特写（6 Tab 紧凑）", 14, True),
        ]),
    ]

    out = []
    for name, idx, active, locked, extra in frames_cfg:
        pid = f"rw-{idx+1:02d}"
        tab_y = 448 if idx == 0 else (316 if idx == 1 else 292 if idx == 2 else 118)
        if idx >= 3 and idx <= 6:
            tab_y = 118
        kids = chrome(idx) + pen_tabs(pid, tab_y, active, locked) + pen_fsrs(pid) + extra
        out.append(frm(pid, name, idx * 420, kids))
    return out


def main():
    pen = {"version": "2.25", "children": build_pen_children()}
    PEN_PATH.write_text(json.dumps(pen, ensure_ascii=False, indent=2), encoding="utf-8")
    paths = [
        frame_01(), frame_02(), frame_03(), frame_04(),
        frame_05(), frame_06(), frame_07(), frame_08(),
    ]
    print("\n".join(str(p) for p in paths))


if __name__ == "__main__":
    main()
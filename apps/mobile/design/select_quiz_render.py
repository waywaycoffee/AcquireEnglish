"""Generate select_quiz.pen + PNG previews for 选 · 四选一."""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parent.parent.parent
EXPORT = ROOT / "exports" / "select-quiz"
PEN_PATH = ROOT / "select_quiz.pen"
ATLAS = REPO / "tmp" / "word_atlas_a1_img" / "library.webp"
# Prefer motivate if present
for cand in (
    REPO / "tmp" / "wordcard-ui-preview" / "atlas-motivate.webp",
    REPO / "tmp" / "word_atlas_a1_img" / "motivate.webp",
    ATLAS,
):
    if cand.is_file():
        ATLAS = cand
        break

W, H = 390, 844
BG = "#1A1C20"
CARD = "#22252E"
SOFT = "#2A2E38"
GREEN = "#58CC02"
GREEN_SOFT = "#1E3A28"
TEXT = "#F3F4F6"
MUTED = "#9AA0AE"
BORDER = "#3A3F4A"
CORAL = "#F26D5B"
CORAL_SOFT = "#3A2226"
BLUE = "#4DBAF0"


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore


def font(size: int, bold: bool = False):
    for path in (
        "C:/Windows/Fonts/msyhbd.ttc" if bold else "C:/Windows/Fonts/msyh.ttc",
        "C:/Windows/Fonts/segoeui.ttf",
    ):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def rr(draw: ImageDraw.ImageDraw, box, r, fill, outline=None, width=1):
    draw.rounded_rectangle(box, radius=r, fill=fill, outline=outline, width=width)


def txt(draw, xy, s, f, fill, anchor=None):
    draw.text(xy, s, font=f, fill=fill, anchor=anchor)


def stage_route(draw: ImageDraw.ImageDraw, y: int = 52):
    labels = ["刷", "选", "拼", "句", "扩"]
    xs = [39, 117, 195, 273, 351]
    for i in range(4):
        x0, x1 = xs[i], xs[i + 1]
        col = GREEN if i < 1 else BORDER
        draw.line((x0 + 16, y + 14, x1 - 16, y + 14), fill=col, width=3)
    for i, (lab, x) in enumerate(zip(labels, xs)):
        done = i < 1
        active = i == 1
        r = 17 if active else 14
        fill = GREEN_SOFT if (done or active) else CARD
        outline = GREEN if (done or active) else MUTED
        draw.ellipse((x - r, y + 14 - r, x + r, y + 14 + r), fill=fill, outline=outline, width=2)
        if done:
            txt(draw, (x, y + 14), "✓", font(14, True), GREEN, anchor="mm")
        else:
            draw.ellipse((x - 4, y + 10, x + 4, y + 18), fill=GREEN if active else MUTED)
        txt(
            draw,
            (x, y + 40),
            lab,
            font(12, True),
            GREEN if active else (TEXT if done else MUTED),
            anchor="mm",
        )


def paste_illus(img: Image.Image, box: tuple[int, int, int, int]) -> None:
    x0, y0, x1, y1 = box
    if ATLAS.is_file():
        try:
            art = Image.open(ATLAS).convert("RGB")
            art = art.resize((x1 - x0, y1 - y0))
            img.paste(art, (x0, y0))
            return
        except OSError:
            pass
    d = ImageDraw.Draw(img)
    rr(d, box, 16, "#2A3540")
    txt(d, ((x0 + x1) // 2, (y0 + y1) // 2), "情景插画", font(14, True), MUTED, anchor="mm")


def choice_card(
    draw: ImageDraw.ImageDraw,
    x: int,
    y: int,
    w: int,
    h: int,
    letter: str,
    label: str,
    *,
    selected: bool = False,
    wrong: bool = False,
):
    if wrong:
        bg, ring, letter_bg, letter_fg = CORAL_SOFT, CORAL, "#5C3030", CORAL
    elif selected:
        bg, ring, letter_bg, letter_fg = GREEN_SOFT, GREEN, "#244A2C", GREEN
    else:
        bg, ring, letter_bg, letter_fg = CARD, BORDER, SOFT, MUTED
    rr(draw, (x, y, x + w, y + h), 16, bg, outline=ring, width=2 if (selected or wrong) else 1)
    rr(draw, (x + 12, y + (h - 28) // 2, x + 40, y + (h + 28) // 2), 10, letter_bg)
    txt(draw, (x + 26, y + h // 2), letter, font(13, True), letter_fg, anchor="mm")
    txt(draw, (x + 52, y + h // 2), label, font(15, True), TEXT, anchor="lm")


def draw_screen(*, show_illustration: bool, name: str) -> Image.Image:
    img = Image.new("RGB", (W, H), hex_rgb(BG))
    d = ImageDraw.Draw(img)

    # status / title
    txt(d, (20, 18), "‹", font(22), GREEN)
    txt(d, (44, 22), "选 · 释义四选一", font(15, True), TEXT)
    txt(d, (318, 24), "3 / 12", font(12), MUTED)
    stage_route(d, 52)

    # word hero
    hy = 108
    rr(d, (16, hy, W - 16, hy + 86), 18, CARD)
    txt(d, (32, hy + 14), "motivate", font(28, True), TEXT)
    txt(d, (32, hy + 52), "/ˈməʊtɪveɪt/", font(13), MUTED)
    rr(d, (248, hy + 46, 292, hy + 72), 8, SOFT)
    txt(d, (270, hy + 59), "英", font(11, True), BLUE, anchor="mm")
    rr(d, (300, hy + 46, 344, hy + 72), 8, SOFT)
    txt(d, (322, hy + 59), "美", font(11, True), BLUE, anchor="mm")

    # toolbar: round + illustration toggle + 斩
    ty = hy + 100
    rr(d, (16, ty, 110, ty + 34), 17, SOFT)
    txt(d, (63, ty + 17), "第 1 / 2 轮", font(11, True), MUTED, anchor="mm")

    # illustration toggle
    tx0, tx1 = 122, 262
    rr(d, (tx0, ty, tx1, ty + 34), 17, GREEN_SOFT if show_illustration else SOFT)
    txt(
        d,
        (tx0 + 14, ty + 17),
        "插画",
        font(12, True),
        GREEN if show_illustration else MUTED,
        anchor="lm",
    )
    # switch track + knob
    rr(d, (tx0 + 74, ty + 7, tx1 - 10, ty + 27), 10, GREEN if show_illustration else BORDER)
    knx = tx1 - 22 if show_illustration else tx0 + 86
    d.ellipse(
        (knx - 8, ty + 9, knx + 8, ty + 25),
        fill=TEXT if show_illustration else MUTED,
    )

    # 斩
    rr(d, (274, ty, W - 16, ty + 34), 17, CORAL_SOFT, outline=CORAL, width=1)
    txt(d, (332, ty + 17), "斩", font(13, True), CORAL, anchor="mm")

    y = ty + 48
    if show_illustration:
        paste_illus(img, (16, y, W - 16, y + 148))
        # overlay chips
        rr(d, (28, y + 12, 96, y + 34), 8, "#00000099")
        txt(d, (62, y + 23), "情景插画", font(10, True), TEXT, anchor="mm")
        y += 160
    else:
        rr(d, (16, y, W - 16, y + 44), 14, SOFT)
        txt(d, (W // 2, y + 22), "插画已关闭 · 专心做题", font(12), MUTED, anchor="mm")
        y += 56

    txt(d, (20, y), "选出最贴近的中文释义", font(13, True), MUTED)
    y += 28

    options = [
        ("A", "激励；激发积极性", True, False),
        ("B", "安排会议", False, False),
        ("C", "减少开支", False, False),
        ("D", "解释原因", False, False),
    ]
    gap = 10
    ch = 56
    for letter, label, sel, wrong in options:
        choice_card(d, 16, y, W - 32, ch, letter, label, selected=sel, wrong=wrong)
        y += ch + gap

    # hint footer
    rr(d, (16, H - 78, W - 16, H - 24), 14, SOFT)
    txt(
        d,
        (W // 2, H - 51),
        "选对进入下一词 · 「斩」= 已熟悉，跳过拼/句/扩",
        font(11),
        MUTED,
        anchor="mm",
    )
    return img


def pen_frame(frame_id: str, name: str, x: int, *, show_illustration: bool) -> dict:
    """Lightweight .pen frame mirroring the PNG layout (design token dark)."""
    children: list[dict] = [
        {
            "type": "text",
            "id": f"{frame_id}-title",
            "x": 44,
            "y": 22,
            "content": "选 · 释义四选一",
            "fontSize": 15,
            "fontWeight": "bold",
            "fill": TEXT,
            "fontFamily": "Inter",
        },
        {
            "type": "text",
            "id": f"{frame_id}-prog",
            "x": 318,
            "y": 24,
            "content": "3 / 12",
            "fontSize": 12,
            "fill": MUTED,
            "fontFamily": "Inter",
        },
        {
            "type": "frame",
            "id": f"{frame_id}-hero",
            "x": 16,
            "y": 108,
            "width": 358,
            "height": 86,
            "fill": CARD,
            "cornerRadius": 18,
            "children": [
                {
                    "type": "text",
                    "id": f"{frame_id}-word",
                    "x": 16,
                    "y": 14,
                    "content": "motivate",
                    "fontSize": 28,
                    "fontWeight": "bold",
                    "fill": TEXT,
                    "fontFamily": "Georgia",
                },
                {
                    "type": "text",
                    "id": f"{frame_id}-ipa",
                    "x": 16,
                    "y": 52,
                    "content": "/ˈməʊtɪveɪt/",
                    "fontSize": 13,
                    "fill": MUTED,
                    "fontFamily": "Inter",
                },
            ],
        },
        {
            "type": "frame",
            "id": f"{frame_id}-toggle",
            "x": 122,
            "y": 208,
            "width": 140,
            "height": 34,
            "fill": GREEN_SOFT if show_illustration else SOFT,
            "cornerRadius": 17,
            "children": [
                {
                    "type": "text",
                    "id": f"{frame_id}-toggle-t",
                    "x": 14,
                    "y": 8,
                    "content": "插画 " + ("开" if show_illustration else "关"),
                    "fontSize": 12,
                    "fontWeight": "bold",
                    "fill": GREEN if show_illustration else MUTED,
                    "fontFamily": "Inter",
                }
            ],
        },
        {
            "type": "frame",
            "id": f"{frame_id}-slash",
            "x": 274,
            "y": 208,
            "width": 100,
            "height": 34,
            "fill": CORAL_SOFT,
            "cornerRadius": 17,
            "children": [
                {
                    "type": "text",
                    "id": f"{frame_id}-slash-t",
                    "x": 36,
                    "y": 8,
                    "content": "斩",
                    "fontSize": 13,
                    "fontWeight": "bold",
                    "fill": CORAL,
                    "fontFamily": "Inter",
                }
            ],
        },
    ]
    opt_y = 420 if show_illustration else 300
    if show_illustration:
        children.append(
            {
                "type": "frame",
                "id": f"{frame_id}-illus",
                "x": 16,
                "y": 256,
                "width": 358,
                "height": 148,
                "fill": "#2A3540",
                "cornerRadius": 16,
                "children": [
                    {
                        "type": "text",
                        "id": f"{frame_id}-illus-t",
                        "x": 16,
                        "y": 64,
                        "content": "情景插画预览区",
                        "fontSize": 14,
                        "fontWeight": "bold",
                        "fill": TEXT,
                        "fontFamily": "Inter",
                    }
                ],
            }
        )
    for i, (letter, gloss) in enumerate(
        [
            ("A", "激励；激发积极性"),
            ("B", "安排会议"),
            ("C", "减少开支"),
            ("D", "解释原因"),
        ]
    ):
        children.append(
            {
                "type": "frame",
                "id": f"{frame_id}-opt-{letter}",
                "x": 16,
                "y": opt_y + i * 66,
                "width": 358,
                "height": 56,
                "fill": GREEN_SOFT if i == 0 else CARD,
                "cornerRadius": 16,
                "children": [
                    {
                        "type": "text",
                        "id": f"{frame_id}-opt-{letter}-t",
                        "x": 52,
                        "y": 18,
                        "content": f"{letter}  {gloss}",
                        "fontSize": 15,
                        "fontWeight": "bold",
                        "fill": TEXT,
                        "fontFamily": "Inter",
                    }
                ],
            }
        )
    return {
        "type": "frame",
        "id": frame_id,
        "name": name,
        "x": x,
        "y": 0,
        "width": W,
        "height": H,
        "fill": BG,
        "layout": "none",
        "children": children,
    }


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    frames = [
        ("01_select_with_illustration.png", True, "01 选 · 插画开"),
        ("02_select_illustration_off.png", False, "02 选 · 插画关"),
    ]
    pen_children = []
    for i, (fname, show, title) in enumerate(frames):
        img = draw_screen(show_illustration=show, name=title)
        out = EXPORT / fname
        img.save(out, "PNG")
        print("wrote", out)
        pen_children.append(
            pen_frame(f"sel-{i+1}", title, x=i * 430, show_illustration=show)
        )

    # wrong-state variant for polish
    img = draw_screen(show_illustration=True, name="wrong")
    d = ImageDraw.Draw(img)
    # redraw D as wrong overlay note — recreate with one wrong
    img2 = Image.new("RGB", (W, H), hex_rgb(BG))
    # simpler: annotate existing
    rr(d, (16, H - 120, W - 16, H - 86), 12, CORAL_SOFT)
    txt(d, (W // 2, H - 103), "再想一想 · 可听发音后重选", font(12, True), CORAL, anchor="mm")
    wrong_path = EXPORT / "03_select_wrong_hint.png"
    img.save(wrong_path, "PNG")
    print("wrote", wrong_path)

    pen = {"version": "2.25", "children": pen_children}
    PEN_PATH.write_text(json.dumps(pen, ensure_ascii=False, indent=2), encoding="utf-8")
    print("wrote", PEN_PATH)
    (EXPORT / "README.md").write_text(
        "# 选 · 释义四选一\n\n"
        "- `01_select_with_illustration.png` 插画开 + 四选一 + 斩\n"
        "- `02_select_illustration_off.png` 插画关\n"
        "- `03_select_wrong_hint.png` 错选提示\n\n"
        "确认后按此稿实现 Flutter。\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()

"""PNG preview: 拼 · inline blanks + illustration + video."""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parent.parent.parent
EXPORT = ROOT / "exports" / "spell-inline"
W, H = 390, 844
BG, CARD, SOFT = "#1A1C20", "#22252E", "#2A2E38"
GREEN, TEXT, MUTED, BLUE = "#58CC02", "#F3F4F6", "#9AA0AE", "#4DBAF0"
ATLAS = next(
    (
        p
        for p in (
            REPO / "tmp" / "wordcard-ui-preview" / "atlas-motivate.webp",
            REPO / "tmp" / "word_atlas_a1_img" / "motivate.webp",
            REPO / "tmp" / "word_atlas_a1_img" / "library.webp",
        )
        if p.is_file()
    ),
    None,
)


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


def rr(d, box, r, fill, outline=None, width=1):
    d.rounded_rectangle(box, radius=r, fill=fill, outline=outline, width=width)


def main() -> None:
    EXPORT.mkdir(parents=True, exist_ok=True)
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    d.text((20, 18), "‹", font=font(22), fill=GREEN)
    d.text((44, 22), "拼 · 填空拼写", font=font(15, True), fill=TEXT)
    d.text((300, 24), "5 / 12", font=font(12), fill=MUTED)

    # illustration
    box = (16, 64, W - 16, 220)
    if ATLAS:
        art = Image.open(ATLAS).convert("RGB").resize((box[2] - box[0], box[3] - box[1]))
        img.paste(art, (box[0], box[1]))
        # round mask approx via overlay corners skipped
    else:
        rr(d, box, 16, "#2A3540")
    rr(d, (28, 76, 96, 98), 8, "#00000099")
    d.text((62, 87), "情景插画", font=font(10, True), fill=TEXT, anchor="mm")

    # video strip
    rr(d, (16, 232, W - 16, 320), 16, CARD)
    rr(d, (28, 244, 118, 308), 12, SOFT)
    d.ellipse((58, 261, 88, 291), fill="#00000099", outline=GREEN, width=2)
    d.polygon([(68, 268), (68, 284), (82, 276)], fill=GREEN)
    d.text((132, 258), "影视例句", font=font(13, True), fill=TEXT)
    d.text((132, 284), "点开短片加深记忆", font=font(11), fill=MUTED)

    # meaning
    d.text((20, 340), "激励；激发积极性", font=font(18, True), fill=TEXT)
    d.text((20, 372), "把字母填进横线（无需另开输入行）", font=font(12), fill=MUTED)

    # inline blanks m o t i v a t e — typed moti____
    word = "motivate"
    typed = "moti"
    x = 24
    y = 420
    for i, ch in enumerate(word):
        filled = typed[i] if i < len(typed) else ""
        rr(d, (x, y, x + 34, y + 48), 10, CARD, outline=GREEN if filled else "#3A3F4A")
        d.text((x + 17, y + 20), filled.upper() if filled else "", font=font(18, True), fill=TEXT, anchor="mm")
        d.line((x + 6, y + 40, x + 28, y + 40), fill=GREEN if filled else MUTED, width=2)
        x += 40

    rr(d, (16, 500, W - 16, 548), 14, "#1E3A28")
    d.text((W // 2, 524), "键盘输入直接写入上方横线", font=font(12, True), fill=GREEN, anchor="mm")

    rr(d, (16, H - 120, W - 16, H - 68), 16, GREEN)
    d.text((W // 2, H - 94), "检查拼写", font=font(16, True), fill="#122016", anchor="mm")
    d.text((W // 2, H - 40), "不会拼，跳过", font=font(13), fill=MUTED, anchor="mm")

    out = EXPORT / "01_spell_inline_blanks.png"
    img.save(out, "PNG")
    print("wrote", out)


if __name__ == "__main__":
    main()

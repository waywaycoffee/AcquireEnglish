# -*- coding: utf-8 -*-
"""Build 认选拼句扩 + 锁屏 confirmation frames (word_card_rich visual language).

Run:  python build_frames.py
Output: 720x1280 PNGs next to this script. Design mocks only (no Flutter).
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
SRC = HERE.parent / "word_card_rich"
S = 2  # supersample
W, H = 720, 1280

BG = (12, 15, 20)
CARD = (24, 28, 35)
CARD2 = (31, 34, 40)
BORDER = (48, 54, 63)
GREEN = (84, 200, 112)
GREEN_D = (19, 38, 26)
GREEN_B = (42, 96, 58)
TXT = (242, 244, 247)
TXT2 = (150, 158, 169)
TXT3 = (100, 108, 118)
RED = (240, 84, 84)
RED_D = (53, 25, 24)
AMB = (238, 178, 40)
AMB_D = (48, 40, 19)
BLUE = (80, 150, 245)
BLUE_D = (17, 31, 44)
PURPLE = (104, 65, 171)
BLUE_S = (50, 93, 185)
GREEN_S = (39, 135, 64)

FD = "C:/Windows/Fonts/"


def font(size, bold=False, ipa=False):
    if ipa:
        return ImageFont.truetype(FD + "segoeui.ttf", size * S)
    return ImageFont.truetype(FD + ("msyhbd.ttc" if bold else "msyh.ttc"), size * S)


class Canvas:
    def __init__(self):
        self.im = Image.new("RGB", (W * S, H * S), BG)
        self.d = ImageDraw.Draw(self.im, "RGBA")

    # --- primitives (logical coords) ---
    def rr(self, box, r=16, fill=None, outline=None, width=1):
        x0, y0, x1, y1 = [v * S for v in box]
        self.d.rounded_rectangle((x0, y0, x1, y1), r * S, fill=fill, outline=outline, width=width * S)

    def circle(self, cx, cy, r, fill=None, outline=None, width=1):
        self.d.ellipse(((cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S), fill=fill, outline=outline, width=width * S)

    def line(self, pts, fill, width=2):
        self.d.line([(x * S, y * S) for x, y in pts], fill=fill, width=int(width * S), joint="curve")

    def text(self, xy, s, size=16, fill=TXT, bold=False, anchor="la", ipa=False):
        self.d.text((xy[0] * S, xy[1] * S), s, font=font(size, bold, ipa), fill=fill, anchor=anchor)

    def tw(self, s, size, bold=False, ipa=False):
        return self.d.textlength(s, font=font(size, bold, ipa)) / S

    def paste(self, img, box):
        x0, y0, x1, y1 = box
        im = img.resize(((x1 - x0) * S, (y1 - y0) * S), Image.LANCZOS)
        mask = Image.new("L", im.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, im.size[0] - 1, im.size[1] - 1), 14 * S, fill=255)
        self.im.paste(im, (x0 * S, y0 * S), mask)

    def save(self, name):
        out = self.im.resize((W, H), Image.LANCZOS)
        out.save(HERE / name)
        return HERE / name

    # --- icons ---
    def speaker(self, cx, cy, size=10, color=GREEN):
        s = size
        self.d.polygon([((cx - s) * S, (cy - s * .4) * S), ((cx - s * .4) * S, (cy - s * .4) * S), ((cx + s * .3) * S, (cy - s * .9) * S),
                        ((cx + s * .3) * S, (cy + s * .9) * S), ((cx - s * .4) * S, (cy + s * .4) * S), ((cx - s) * S, (cy + s * .4) * S)], fill=color)
        for k in (0.7, 1.15):
            self.d.arc(((cx - s * .1) * S, (cy - s * k) * S, (cx + s * k * 1.0) * S, (cy + s * k) * S), -50, 50, fill=color, width=int(1.8 * S))

    def chevron(self, cx, cy, s=9, color=TXT):
        self.line([(cx + s * .5, cy - s), (cx - s * .5, cy), (cx + s * .5, cy + s)], color, 3)

    def check(self, cx, cy, s=8, color=GREEN, w=3):
        self.line([(cx - s, cy), (cx - s * .3, cy + s * .7), (cx + s, cy - s * .7)], color, w)

    def cross(self, cx, cy, s=8, color=RED, w=3):
        self.line([(cx - s, cy - s), (cx + s, cy + s)], color, w)
        self.line([(cx - s, cy + s), (cx + s, cy - s)], color, w)

    def play(self, cx, cy, s=10, color=TXT):
        self.d.polygon([((cx - s * .6) * S, (cy - s) * S), ((cx - s * .6) * S, (cy + s) * S), ((cx + s) * S, cy * S)], fill=color)

    def pause(self, cx, cy, s=12, color=TXT):
        self.rr((cx - s * .7, cy - s, cx - s * .2, cy + s), 2, fill=color)
        self.rr((cx + s * .2, cy - s, cx + s * .7, cy + s), 2, fill=color)

    def mic(self, cx, cy, s=14, color=TXT):
        self.rr((cx - s * .4, cy - s, cx + s * .4, cy + s * .35), s * .4, outline=color, width=2)
        self.d.arc(((cx - s * .8) * S, (cy - s * .5) * S, (cx + s * .8) * S, (cy + s * .85) * S), 20, 160, fill=color, width=int(2 * S))
        self.line([(cx, cy + s * .85), (cx, cy + s * 1.1)], color, 2)

    def lock(self, cx, cy, s=10, color=TXT):
        self.rr((cx - s, cy - s * .2, cx + s, cy + s), 3, fill=color)
        self.d.arc(((cx - s * .6) * S, (cy - s * 1.2) * S, (cx + s * .6) * S, (cy + s * .5) * S), 180, 360, fill=color, width=int(2.2 * S))

    # --- shared chrome ---
    def status(self, light=True):
        self.text((52, 28), "9:41", 20, TXT, True, "lm")
        # signal
        for i, h in enumerate((8, 12, 16, 20)):
            self.rr((600 + i * 8, 38 - h, 605 + i * 8, 38), 1, fill=TXT)
        # wifi
        for k in (6, 11, 16):
            self.d.arc(((648 - k) * S, (30 - k) * S, (648 + k) * S, (30 + k) * S), 225, 315, fill=TXT, width=int(2.2 * S))
        self.circle(648, 31, 2, fill=TXT)
        # battery
        self.rr((672, 21, 702, 37), 5, outline=TXT2, width=2)
        self.rr((675, 24, 698, 34), 3, fill=TXT)

    def home_bar(self):
        self.rr((250, 1262, 470, 1268), 3, fill=(235, 238, 242))

    def nav(self, title, right=None, progress=None):
        self.chevron(40, 92, 10)
        self.text((360, 92), title, 26, TXT, True, "mm")
        if progress:
            a, b = progress
            self.text((520, 92), f"{a}/{b}", 20, GREEN, True, "rm")
            self.rr((530, 88, 680, 96), 4, fill=(60, 66, 74))
            self.rr((530, 88, 530 + 150 * a / b, 96), 4, fill=GREEN)

    def stages(self, active, y=142, done=()):
        labels = "认选拼句扩"
        xs = [96 + i * 132 for i in range(5)]
        for i in range(4):
            on = i < active
            self.line([(xs[i] + 18, y + 16), (xs[i + 1] - 18, y + 16)], GREEN if on else (62, 68, 76), 3)
        for i, (x, ch) in enumerate(zip(xs, labels)):
            if i < active:
                self.circle(x, y + 16, 16, fill=GREEN_D, outline=GREEN, width=2)
                self.check(x, y + 16, 6, GREEN, 3)
            elif i == active:
                self.circle(x, y + 16, 18, fill=GREEN_D, outline=GREEN, width=3)
                self.circle(x, y + 16, 6, fill=GREEN)
            else:
                self.circle(x, y + 16, 16, fill=CARD, outline=(88, 96, 106), width=2)
                self.circle(x, y + 16, 5, fill=(110, 118, 128))
            self.text((x, y + 50), ch, 19, GREEN if i == active else TXT2, i == active, "mm")

    def word_head(self, y0, y1, word="motivate", ipa="/ˈməʊtɪveɪt/", wsize=52, book=True, compact=False):
        self.rr((24, y0, 696, y1), 22, fill=CARD, outline=BORDER)
        self.text((52, y0 + 4), word, wsize, TXT, True, "la")
        self.text((54, y0 + 76), ipa, 22, TXT2, False, "la", ipa=True)
        by = y0 + 110
        self.rr((52, by, 150, by + 38), 12, fill=CARD2, outline=BORDER)
        self.speaker(72, by + 19, 8)
        self.text((86, by + 19), "英", 17, TXT, False, "lm")
        self.text((104, by + 19), "UK", 15, TXT2, False, "lm")
        self.rr((160, by, 258, by + 38), 12, fill=CARD2, outline=BORDER)
        self.speaker(180, by + 19, 8)
        self.text((194, by + 19), "美", 17, TXT, False, "lm")
        self.text((212, by + 19), "US", 15, TXT2, False, "lm")
        if book:
            self.rr((540, y0 + 16, 676, y1 - 16), 16, outline=BORDER, fill=(20, 24, 30))
            self.text((608, y0 + 38), "插画词书", 16, GREEN, True, "mm")
            self.rr((568, y0 + 56, 648, y0 + 88), 8, fill=CARD2)
            self.text((608, y0 + 72), "B2", 22, GREEN, True, "mm")

    def illus(self, box, badge=True):
        im = Image.open(SRC / "01_tab_jingjiang.png").convert("RGB").crop((44, 510, 675, 722))
        x0, y0, x1, y1 = box
        # cover-crop to target aspect
        tw, th = x1 - x0, y1 - y0
        iw, ih = im.size
        sc = max(tw / iw, th / ih)
        nw, nh = int(iw * sc), int(ih * sc)
        im = im.resize((nw, nh), Image.LANCZOS)
        l, t = (nw - tw) // 2, int((nh - th) * 0.1)  # anchor near top: keep faces
        im = im.crop((l, t, l + tw, t + th))
        self.paste(im, box)

    def fsrs_bar(self, y):
        items = [("忘记", "再次学习", RED, RED_D, (96, 40, 38)), ("模糊", "4 分钟后", AMB, AMB_D, (96, 78, 28)),
                 ("记得", "约 2 天后", GREEN, (21, 41, 30), (40, 96, 62)), ("掌握", "约 7 天后", BLUE, BLUE_D, (36, 66, 100))]
        w = 160
        for i, (t, sub, c, bg, bd) in enumerate(items):
            x = 24 + i * (w + 10.67)
            self.rr((x, y, x + w, y + 92), 16, fill=bg, outline=bd, width=2)
            if i == 0:
                self.cross(x + 40, y + 28, 9, c, 4)
            elif i == 1:
                self.circle(x + 40, y + 28, 11, outline=c, width=3)
                self.line([(x + 40, y + 22), (x + 40, y + 28), (x + 46, y + 31)], c, 2)
            elif i == 2:
                self.circle(x + 40, y + 28, 12, fill=c)
                self.check(x + 40, y + 28, 6, (12, 15, 20), 3)
            else:
                self.text((x + 40, y + 28), "★", 24, c, True, "mm")
            self.text((x + 68, y + 28), t, 24, TXT, True, "lm")
            self.text((x + w / 2, y + 66), sub, 17, TXT2, False, "mm")


def tabs(cv, y, items, active):
    n = len(items)
    cw = 672 / n
    for i, t in enumerate(items):
        cx = 24 + cw * i + cw / 2
        cv.text((cx, y + 20), t, 22, GREEN if i == active else TXT2, i == active, "mm")
        if i == active:
            tw = cv.tw(t, 22, True)
            cv.rr((cx - tw / 2, y + 42, cx + tw / 2, y + 45), 1, fill=GREEN)
    cv.line([(24, y + 46), (696, y + 46)], (36, 41, 48), 1)


def badge_row(cv, y):
    pass


# ---------------------------------------------------------------- 01 认
def f01():
    cv = Canvas()
    cv.status()
    cv.nav("背单词 · 认", progress=(8, 20))
    cv.stages(0, 128)
    cv.word_head(200, 358)
    tabs(cv, 366, ["精讲", "例句/影视", "词根联想", "拼读"], 0)
    cv.rr((24, 424, 696, 1042), 22, fill=CARD, outline=BORDER)
    cv.illus((44, 442, 676, 660))
    cv.rr((60, 624, 168, 652), 10, fill=(10, 12, 16, 230))
    cv.text((114, 638), "情景插画", 15, TXT, False, "mm")
    cv.rr((560, 624, 660, 652), 10, fill=(18, 40, 26, 235), outline=GREEN_B)
    cv.text((610, 638), "爱快英语", 15, GREEN, False, "mm")
    cv.text((46, 692), "激励；激发积极性", 30, TXT, True, "lm")
    cv.rr((44, 718, 676, 806), 14, fill=GREEN_D, outline=GREEN_B)
    cv.circle(68, 743, 8, outline=GREEN, width=2)
    cv.text((90, 743), "记忆精讲", 17, GREEN, False, "lm")
    cv.text((62, 781), "mot", 21, GREEN, True, "lm")
    x = 62 + cv.tw("mot", 21, True)
    rest = " = 动，"
    cv.text((x, 781), rest, 21, TXT, False, "lm"); x += cv.tw(rest, 21)
    cv.text((x, 781), "meta", 21, GREEN, True, "lm"); x += cv.tw("meta", 21, True)
    cv.text((x, 781), " = 超越 → 使行动起来 → 激励", 21, TXT, False, "lm")
    # example sentence row
    cv.rr((44, 822, 676, 918), 14, fill=CARD2, outline=BORDER)
    cv.text((62, 848), "Training with a friend motivates me.", 20, TXT, False, "lm")
    cv.text((62, 888), "与朋友一起训练激励着我。", 17, TXT2, False, "lm")
    cv.speaker(650, 868, 10, GREEN)
    cv.rr((44, 936, 270, 986), 12, fill=CARD2, outline=BORDER)
    cv.text((60, 961), "下次复习约", 16, TXT2, False, "lm")
    cv.text((60 + cv.tw("下次复习约", 16) + 8, 961), "2", 20, GREEN, True, "lm")
    cv.text((60 + cv.tw("下次复习约", 16) + 28, 961), "天", 16, TXT2, False, "lm")
    cv.rr((282, 936, 520, 986), 12, fill=CARD2, outline=BORDER)
    cv.text((300, 961), "跟读 1  场景 2", 16, TXT2, False, "lm")
    # bottom info (no swipe) -> small note about tap-to-continue via FSRS only
    cv.rr((24, 1056, 696, 1100), 14, fill=(18, 22, 28))
    cv.text((360, 1078), "认完点下方评级 → 自动进入下一词 · 不再上下滑动", 16, TXT3, False, "mm")
    cv.fsrs_bar(1116)
    cv.home_bar()
    return cv.save("01_recognize_jingjiang.png")


# ---------------------------------------------------------------- 02 选
def options(cv, y0, opts, sel):
    for i, (k, t) in enumerate(opts):
        y = y0 + i * 92
        on = i == sel
        cv.rr((24, y, 696, y + 78), 18, fill=GREEN_D if on else CARD, outline=GREEN if on else BORDER, width=3 if on else 1)
        cv.rr((44, y + 17, 88, y + 61), 12, fill=(30, 66, 42) if on else CARD2)
        cv.text((66, y + 39), k, 22, GREEN if on else TXT2, True, "mm")
        cv.text((108, y + 39), t, 25, TXT, True, "lm")


def f02():
    cv = Canvas()
    cv.status()
    cv.nav("选 · 释义四选一", progress=(8, 20))
    cv.stages(1, 128)
    cv.word_head(200, 358, book=False)
    cv.rr((24, 372, 200, 416), 22, fill=CARD2, outline=BORDER)
    cv.text((112, 394), "第 1 / 2 轮", 17, TXT2, False, "mm")
    cv.rr((212, 372, 470, 416), 22, fill=GREEN_D, outline=GREEN_B)
    cv.text((236, 394), "插画", 17, GREEN, True, "lm")
    cv.rr((398, 383, 446, 405), 11, fill=GREEN)
    cv.circle(435, 394, 8, fill=(240, 255, 244))
    cv.rr((486, 372, 696, 416), 22, fill=RED_D, outline=(150, 60, 56))
    cv.text((591, 394), "斩 · 已熟悉", 19, RED, True, "mm")
    cv.illus((24, 430, 696, 640))
    cv.rr((40, 604, 148, 632), 10, fill=(10, 12, 16, 230))
    cv.text((94, 618), "情景插画", 15, TXT, False, "mm")
    cv.rr((580, 604, 680, 632), 10, fill=(18, 40, 26, 235), outline=GREEN_B)
    cv.text((630, 618), "爱快英语", 15, GREEN, False, "mm")
    cv.text((28, 664), "选出最贴近的中文释义", 20, TXT2, True, "lm")
    options(cv, 688, [("A", "激励；激发积极性"), ("B", "安排会议"), ("C", "减少开支"), ("D", "解释原因")], 0)
    cv.rr((24, 1076, 696, 1156), 18, fill=CARD, outline=BORDER)
    cv.text((360, 1100), "选对进入下一词 · 「斩」= 已熟悉，跳过拼 / 句 / 扩", 16, TXT2, False, "mm")
    cv.text((360, 1130), "选错会提示释义，并回到认再看一遍", 15, TXT3, False, "mm")
    cv.home_bar()
    return cv.save("02_select_meaning.png")


# ---------------------------------------------------------------- 03 拼 (两阶段: 03a 输入 / 03b 揭晓)
SYLLABLES = [("mo", PURPLE), ("ti", BLUE_S), ("vate", GREEN_S)]
SYL_COLS = [PURPLE] * 2 + [BLUE_S] * 2 + [GREEN_S] * 4


def spell_blanks(cv, y, filled, cur=None, colored=False, ok=False):
    """8 letter slots for 'motivate'. filled = count of typed letters. colored => syllable colors."""
    letters = list("motivate")
    n, bw, g = 8, 70, 10
    x0 = 360 - (n * bw + (n - 1) * g) / 2
    for i, ch in enumerate(letters):
        x = x0 + i * (bw + g)
        is_f = i < filled
        is_cur = cur is not None and i == cur
        edge = SYL_COLS[i] if (colored and is_f) else (GREEN if (is_f or is_cur) else BORDER)
        cv.rr((x, y, x + bw, y + 80), 14, fill=(24, 40, 30) if is_f else CARD, outline=edge, width=3 if (is_cur or ok) else 2)
        if is_f:
            cv.text((x + bw / 2, y + 38), ch.upper(), 36, TXT, True, "mm")
        ul = SYL_COLS[i] if (colored and is_f) else (GREEN if (is_f or is_cur) else (80, 88, 98))
        cv.rr((x + 14, y + 70, x + bw - 14, y + 73), 1, fill=ul)
    if cur is not None:
        cx = x0 + cur * (bw + g) + bw / 2
        cv.rr((cx - 1.5, y + 18, cx + 1.5, y + 54), 1, fill=GREEN)


def f03a():
    """输入阶段: 无音节色块 / 无自然拼读提示。"""
    cv = Canvas()
    cv.status()
    cv.nav("拼 · 填空拼写", progress=(8, 20))
    cv.stages(2, 128)
    cv.illus((24, 206, 696, 400))
    cv.rr((40, 362, 148, 392), 10, fill=(10, 12, 16, 230))
    cv.text((94, 377), "情景插画", 15, TXT, False, "mm")
    # replay whole word (进页已自动读一次)
    cv.rr((540, 358, 680, 394), 18, fill=(10, 12, 16, 230), outline=GREEN_B)
    cv.speaker(562, 376, 8, GREEN)
    cv.text((616, 376), "再听整词", 16, GREEN, True, "mm")
    # gloss
    cv.text((36, 428), "激励；激发积极性", 29, TXT, True, "lm")
    cv.text((36, 464), "听发音 · 按顺序把字母填进横线", 17, TXT2, False, "lm")
    # blanks: typed M O T I , cursor on 5th
    spell_blanks(cv, 496, filled=4, cur=4)
    # subtle syllable progress (no syllable text / no colors)
    cv.text((36, 610), "已读音节", 15, TXT3, False, "lm")
    for i in range(3):
        on = i < 2
        cv.rr((112 + i * 34, 604, 136 + i * 34, 616), 6, fill=GREEN if on else (60, 66, 74))
    cv.text((226, 610), "2 / 3 · 每完成一音节自动朗读", 15, TXT3, False, "lm")
    # interaction annotation
    cv.rr((24, 640, 696, 832), 18, fill=CARD, outline=BORDER)
    cv.text((46, 666), "输入阶段规则", 17, GREEN, True, "lm")
    rules = ["进页先读整词（仅一次）",
             "每完成一个音节 → 自动读该音节",
             "写错 → 提示并重读当前音节，不算完成"]
    for i, t in enumerate(rules):
        yy = 698 + i * 34
        cv.circle(58, yy, 12, fill=GREEN_D, outline=GREEN_B, width=2)
        cv.text((58, yy), str(i + 1), 15, GREEN, True, "mm")
        cv.text((82, yy), t, 20, TXT, False, "lm")
    cv.text((46, 812), "完整拼对之前：不显示音节拼读 · 不显示自然拼读提示", 15, TXT3, False, "lm")
    # error hint example
    cv.rr((24, 838, 696, 906), 16, fill=RED_D, outline=(150, 60, 56))
    cv.cross(52, 860, 7, RED, 3)
    cv.text((74, 860), "错误示例：第 5 格输入 E → 不对，再试一次", 17, RED, True, "lm")
    cv.speaker(664, 860, 8, RED)
    cv.text((74, 888), "并重读当前音节「vate」· 仍停留在输入", 15, TXT2, False, "lm")
    # keyboard hint
    cv.rr((24, 922, 696, 974), 14, fill=GREEN_D, outline=GREEN_B)
    cv.text((360, 948), "键盘输入直接写入上方横线 · 无需另开输入行", 17, GREEN, True, "mm")
    # check (disabled until all slots filled) + skip
    cv.rr((24, 996, 696, 1076), 22, fill=(36, 44, 40), outline=(52, 62, 56))
    cv.text((360, 1036), "检查拼写", 28, TXT3, True, "mm")
    cv.text((360, 1104), "填满全部横线后可检查 · 拼对后才算完成", 15, TXT3, False, "mm")
    cv.text((360, 1150), "不会拼，跳过", 19, TXT2, False, "mm")
    cv.home_bar()
    cv.save("03_spell_phonics.png")  # 保留旧文件名 = 03a 副本
    return cv.save("03a_spell_input.png")


def f03b():
    """拼对后揭晓: 音节色块 + 自然拼读提示 + 成功态。"""
    cv = Canvas()
    cv.status()
    cv.nav("拼 · 填空拼写", progress=(8, 20))
    cv.stages(2, 128)
    cv.illus((24, 206, 696, 316))
    cv.rr((40, 282, 148, 310), 10, fill=(10, 12, 16, 230))
    cv.text((94, 296), "情景插画", 15, TXT, False, "mm")
    # success banner
    cv.rr((24, 330, 696, 386), 16, fill=GREEN_D, outline=GREEN)
    cv.circle(54, 358, 13, fill=GREEN)
    cv.check(54, 358, 6, (10, 20, 12), 3)
    cv.text((80, 358), "检查通过 · 拼写正确", 22, GREEN, True, "lm")
    cv.rr((540, 342, 680, 374), 16, fill=(30, 66, 42), outline=GREEN_B)
    cv.speaker(562, 358, 8, GREEN)
    cv.text((616, 358), "听音节拼读", 15, GREEN, True, "mm")
    # gloss + all-filled blanks (syllable colors now allowed)
    cv.text((36, 414), "激励；激发积极性", 26, TXT, True, "lm")
    spell_blanks(cv, 440, filled=8, colored=True, ok=True)
    # syllable phonics card
    cv.rr((24, 540, 696, 732), 22, fill=CARD, outline=BORDER)
    cv.text((52, 566), "音节拼读", 19, (180, 140, 240), True, "lm")
    cv.text((668, 566), "mo → ti → vate → motivate", 15, TXT3, False, "rm")
    widths = [cv.tw(t, 48, True) + 40 for t, _ in SYLLABLES]
    gap = 12
    x = 360 - (sum(widths) + gap * 2) / 2
    for (t, c), w in zip(SYLLABLES, widths):
        cv.rr((x, 590, x + w, 660), 14, fill=c)
        cv.text((x + w / 2, 625), t, 48, TXT, True, "mm")
        x += w + gap
    cv.text((360, 694), "/ˈməʊ.tɪ.veɪt/", 24, TXT, False, "mm", ipa=True)
    cv.text((360, 720), "v. 激励；激发；促进", 15, TXT2, False, "mm")
    # phonics tip (revealed only now)
    cv.rr((24, 748, 696, 948), 18, fill=CARD, outline=BORDER)
    cv.text((46, 774), "自然拼读提示", 17, GREEN, True, "lm")
    rows = [("o", "/əʊ/", "如 go, home", PURPLE),
            ("ti", "/tɪ/", "如 action", BLUE_S),
            ("vate", "/veɪt/", "magic e 使元音发长音", GREEN_S)]
    for i, (g_, p, e, c) in enumerate(rows):
        yy = 812 + i * 40
        w = 78
        cv.rr((46, yy - 16, 46 + w, yy + 16), 10, fill=c)
        cv.text((46 + w / 2, yy), g_, 19, TXT, True, "mm")
        cv.text((142, yy), p, 18, TXT2, False, "lm", ipa=True)
        cv.text((250, yy), e, 17, TXT, False, "lm")
    cv.text((46, 930), "Magic e：词尾 e 不发音，使前面的元音发长音", 15, TXT2, False, "lm")
    # auto-assembly note
    cv.rr((24, 964, 696, 1016), 14, fill=GREEN_D, outline=GREEN_B)
    cv.text((360, 990), "已按自然拼读合成：逐音节 → 整词（先听，后展示）", 17, GREEN, True, "mm")
    # continue
    cv.rr((24, 1040, 696, 1120), 22, fill=GREEN)
    cv.text((360, 1080), "继续 · 进入句", 28, (10, 20, 12), True, "mm")
    cv.text((360, 1154), "再听一遍音节拼读", 19, TXT2, False, "mm")
    cv.home_bar()
    return cv.save("03b_spell_revealed.png")


# ---------------------------------------------------------------- 04 句
def f04():
    cv = Canvas()
    cv.status()
    cv.nav("句 · 例句填空", progress=(8, 20))
    cv.stages(3, 128)
    cv.illus((24, 206, 696, 430))
    cv.rr((40, 392, 148, 422), 10, fill=(10, 12, 16, 230))
    cv.text((94, 407), "情景插画", 15, TXT, False, "mm")
    cv.rr((560, 392, 680, 422), 10, fill=(18, 40, 26, 235), outline=GREEN_B)
    cv.text((620, 407), "影视例句", 15, GREEN, False, "mm")
    # sentence card
    cv.rr((24, 446, 696, 650), 22, fill=CARD, outline=BORDER)
    cv.text((48, 476), "选词填入句子", 18, GREEN, True, "lm")
    cv.speaker(648, 476, 10, GREEN)
    s1 = "Training with a friend"
    s2 = "me."
    x = 48
    cv.text((x, 540), s1, 31, TXT, True, "lm")
    x += cv.tw(s1, 31, True) + 14
    cv.rr((x, 512, x + 150, 568), 12, fill=GREEN_D, outline=GREEN)
    cv.text((x + 75, 540), "_ _ _ _ _", 24, GREEN, True, "mm")
    x += 164
    cv.text((x, 540), s2, 31, TXT, True, "lm")
    cv.text((48, 596), "与朋友一起训练激励着我。", 22, TXT2, False, "lm")
    cv.rr((48, 614, 128, 618), 1, fill=(0, 0, 0, 0))
    # options
    opts = [("A", "motivates"), ("B", "motivated"), ("C", "motivation"), ("D", "motivating")]
    for i, (k, t) in enumerate(opts):
        col, row = i % 2, i // 2
        x0 = 24 + col * 342
        y0 = 676 + row * 96
        on = i == 0
        cv.rr((x0, y0, x0 + 330, y0 + 80), 18, fill=GREEN_D if on else CARD, outline=GREEN if on else BORDER, width=3 if on else 1)
        cv.rr((x0 + 16, y0 + 18, x0 + 60, y0 + 62), 12, fill=(30, 66, 42) if on else CARD2)
        cv.text((x0 + 38, y0 + 40), k, 22, GREEN if on else TXT2, True, "mm")
        cv.text((x0 + 80, y0 + 40), t, 25, TXT, True, "lm")
    # follow-read
    cv.rr((24, 880, 696, 1040), 22, fill=(8, 31, 25), outline=GREEN_B)
    cv.text((48, 908), "跟读整句", 19, GREEN, True, "lm")
    cv.text((48, 938), "点击麦克风朗读，AI 评分（可选）", 15, TXT2, False, "lm")
    cv.circle(360, 984, 36, fill=(14, 52, 36), outline=GREEN, width=3)
    cv.mic(360, 982, 15, TXT)
    cv.rr((470, 960, 672, 1008), 24, fill=CARD2, outline=BORDER)
    cv.text((571, 984), "慢速朗读", 19, TXT, False, "mm")
    cv.rr((48, 960, 250, 1008), 24, fill=CARD2, outline=BORDER)
    cv.text((149, 984), "上次 86 分", 19, GREEN, True, "mm")
    cv.rr((24, 1062, 696, 1138), 22, fill=GREEN)
    cv.text((360, 1100), "确认答案", 27, (10, 20, 12), True, "mm")
    cv.text((360, 1166), "跳过本句", 19, TXT2, False, "mm")
    cv.home_bar()
    return cv.save("04_sentence_cloze.png")


# ---------------------------------------------------------------- 05 扩
def f05():
    cv = Canvas()
    cv.status()
    cv.nav("扩 · 词根词缀", progress=(8, 20))
    cv.stages(4, 128)
    cv.illus((24, 206, 696, 340))
    cv.rr((40, 304, 148, 334), 10, fill=(10, 12, 16, 230))
    cv.text((94, 319), "情景插画", 15, TXT, False, "mm")
    cv.rr((24, 356, 696, 700), 22, fill=CARD, outline=BORDER)
    cv.text((48, 388), "词根树", 19, GREEN, True, "lm")
    cv.text((360, 436), "mot / mov / mob", 34, GREEN, True, "mm")
    cv.text((360, 470), "from Latin movere, “to move”", 17, TXT2, False, "mm")
    cv.line([(150, 510), (570, 510)], (90, 98, 108), 2)
    cv.line([(360, 486), (360, 510)], (90, 98, 108), 2)
    for x in (150, 360, 570):
        cv.line([(x, 510), (x, 530)], (90, 98, 108), 2)
    for x, w, g in ((150, "motion", "移动；运动"), (360, "motor", "发动机"), (570, "promote", "促进；提升")):
        cv.text((x, 552), w, 24, TXT, True, "mm")
        cv.text((x, 584), g, 17, TXT2, False, "mm")
    cv.line([(48, 620), (672, 620)], (46, 90, 60), 1)
    cv.rr((48, 640, 126, 682), 10, fill=(30, 66, 42))
    cv.text((87, 661), "后缀", 17, GREEN, True, "mm")
    cv.text((144, 661), "-ate（使…发生；做）→ 动词后缀", 20, TXT, False, "lm")
    cv.text((36, 722), "同源词族", 20, TXT, True, "lm")
    cells = [(24, 744, "motivation", "动机；动力"), (366, 744, "motivated", "有动力的"), (24, 836, "unmotivated", "无动力的")]
    for x, y, w, g in cells:
        cv.rr((x, y, x + 330, y + 80), 16, fill=CARD, outline=BORDER)
        cv.text((x + 20, y + 28), w, 23, TXT, True, "lm")
        cv.text((x + 20, y + 58), g, 17, TXT2, False, "lm")
    # honest empty slot
    x, y = 366, 836
    cv.rr((x, y, x + 330, y + 80), 16, fill=(16, 19, 25), outline=(74, 82, 92), width=2)
    cv.text((x + 165, y + 28), "暂无更多同源词", 19, TXT2, True, "mm")
    cv.text((x + 165, y + 58), "词典未收录，不编造", 16, TXT3, False, "mm")
    # mnemonic
    cv.rr((24, 934, 696, 1050), 18, fill=GREEN_D, outline=GREEN_B)
    cv.text((46, 962), "联想串记", 18, GREEN, True, "lm")
    cv.text((46, 996), "move（移动）→ motive（动机）→ motivate（激励）", 21, TXT, False, "lm")
    cv.text((46, 1028), "-ate 让它动起来 → 使行动、使有动力", 17, TXT2, False, "lm")
    cv.rr((24, 1070, 696, 1146), 22, fill=GREEN)
    cv.text((360, 1108), "完成 · 本词学完", 27, (10, 20, 12), True, "mm")
    cv.text((360, 1180), "无词根数据的单词：此步显示空态并可直接跳过", 16, TXT3, False, "mm")
    cv.home_bar()
    return cv.save("05_expand_morphology.png")


# ---------------------------------------------------------------- 06 锁屏
def f06():
    cv = Canvas()
    cv.status()
    # lock-screen header
    cv.lock(360, 84, 11, TXT2)
    cv.text((360, 160), "9:41", 92, TXT, False, "mm")
    cv.text((360, 222), "12月1日 星期二", 21, TXT2, False, "mm")
    cv.rr((234, 250, 486, 290), 20, fill=GREEN_D, outline=GREEN_B)
    cv.text((360, 270), "爱快英语 · 锁屏背单词", 16, GREEN, True, "mm")
    # card
    cv.rr((24, 314, 696, 1020), 26, fill=(20, 24, 31, 245), outline=BORDER)
    cv.text((52, 366), "hold on", 52, TXT, True, "lm")
    cv.text((54, 420), "/həʊld ɒn/", 22, TXT2, False, "lm", ipa=True)
    cv.speaker(188, 420, 9, TXT2)
    cv.text((52, 460), "坚持；等一下；稍等", 22, TXT2, False, "lm")
    cv.rr((596, 340, 676, 388), 24, fill=CARD2, outline=BORDER)
    cv.text((636, 364), "3 / 20", 17, GREEN, True, "mm")
    clip = Image.open(SRC / "05_clip_playing.png").convert("RGB").crop((62, 362, 656, 746))
    cv.paste(clip, (46, 486, 674, 892))
    # progress
    cv.rr((50, 910, 670, 916), 3, fill=(70, 76, 84))
    cv.rr((50, 910, 360, 916), 3, fill=(240, 120, 150))
    cv.circle(360, 913, 7, fill=(240, 120, 150))
    cv.text((50, 936), "12:10", 15, (240, 120, 150), False, "lm")
    cv.text((98, 936), "/ 12:14", 15, TXT2, False, "lm")
    cv.circle(360, 960, 0, fill=None)
    cv.pause(360, 954, 14, TXT)
    cv.speaker(652, 954, 12, TXT2)
    cv.text((52, 996), "来源：校园口语 · 爱快精选库", 16, TXT2, False, "lm")
    cv.rr((24, 1038, 696, 1102), 20, fill=(18, 22, 28), outline=BORDER)
    cv.text((360, 1070), "上滑解锁 · 或点评级继续学习", 16, TXT3, False, "mm")
    # FSRS ratings
    items = [("Again", "1分钟", RED, RED_D, (96, 40, 38)), ("Hard", "6分钟", AMB, AMB_D, (96, 78, 28)),
             ("Good", "1天", BLUE, BLUE_D, (36, 66, 100)), ("Easy", "3天", GREEN, (21, 41, 30), (40, 96, 62))]
    for i, (t, sub, c, bg, bd) in enumerate(items):
        x = 24 + i * 170.67
        cv.rr((x, 1118, x + 160, 1200), 16, fill=bg, outline=bd, width=2)
        cv.text((x + 80, 1146), t, 22, TXT, True, "mm")
        cv.text((x + 80, 1178), sub, 19, c, True, "mm")
    cv.text((360, 1232), "FSRS 智能复习 · 锁屏专用", 15, TXT3, False, "mm")
    cv.home_bar()
    return cv.save("06_lockscreen_clip.png")


if __name__ == "__main__":
    for f in (f01, f02, f03a, f03b, f04, f05, f06):
        print(f())

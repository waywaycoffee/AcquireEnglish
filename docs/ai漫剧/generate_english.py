#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""T-W2 纯英文词书驱动连载生成器（格式 C · 75% 配额版）。

规则（2026-12-02 定稿提示词库 v1.0 · 第三章 B）：
1. 仅对词量 >=1500 的词书开放（T-W2 适用边界）。
2. 每本符合条件的词书生成 5 种题材各一部（不是随机传入）：
   修仙 / 穿越 / 都市逆袭 / 科幻末世 / 重生。
   genre 字段沿用 API 11 题材 id：修仙/穿越/都市/末世/重生。
3. 正文 ONLY ENGLISH；唯一允许的中文：
   - 主题难词首次出现时的 `word (中文释义)` 内联注释；
   - META 元数据块。
4. 词汇配额：正文词汇只来自 基础词表(BASE) ∪ 主题难词表(LEX) ∪
   本轮目标词表(词书词条) ∪ 专有名词白名单(人名)。
   目标词不加注释；LEX 词首次出现加 (中文) 并计入 hard_word_with_cn。
5. 复现：每个新词引入章内出现 >=2 次，全书累计 >=7 次，跨章间隔分布。
6. 语法由模板保证（时态统一一般过去时、主谓一致、无中式英语槽位）。
7. 输出：english_books/*.md（格式 C）、english_books_index.json、
   english_books_seed.json（与 books_seed.json 同 schema，供入队/导入）。
"""

import glob
import json
import os
import random
import re
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SYL = os.path.join(ROOT, "services/api/data/syllabus")
OUT = os.path.join(HERE, "english_books")

MIN_REPEAT = 7
INTRO_SLOTS = 4      # 新词引入章出现次数（>=2 满足 T-W2 复现规则）
REPRO_PER_CH = 24    # 复现章每章槽位
MIN_WORDBOOK_WORDS = 1500

# ---------------------------------------------------------------- 通用清洗

POS_PAT = re.compile(r"^(n|adj|adv|v|vt|vi|prep|conj|pron|num|art|aux|int|interj|abbr|pl)\.", re.I)
LABEL_PAT = re.compile(r"\[[^\]]{0,10}\]")


def clean_gloss(g):
    g = str(g or "").replace("\\n", " ").replace("\r", " ")
    g = g.split("\n")[0]
    g = LABEL_PAT.sub("", g)
    g = re.split(r"[·;；]", g)[0]
    g = POS_PAT.sub("", g.strip()).strip(" ，,。.、")
    g = re.sub(r"的(现在式|过去式|过去分词|复数|第三人称)[^\u4e00-\u9fff]*", "", g)
    chunks = re.findall(r"[\u4e00-\u9fff]+", g)
    if not chunks:
        return ""
    core = chunks[0]
    if len(core) < 2 and len(chunks) > 1:
        core = core + "、" + chunks[1]
    return core[:8]


def detect_pos(word, gloss):
    """返回渲染桶：n/np/v/adj/adv/phr/x； None 表示拒收（虚词/屈折形式）。"""
    w = word.lower()
    m = POS_PAT.match(str(gloss or "").strip())
    if m:
        tag = m.group(1).lower()
        if tag in ("n", "pl", "abbr", "num"):
            if w.endswith("ing") and w not in ING_NOUN_OK:
                return None
            if w.endswith("ed") and not _ed_ok(w):
                return None
            return "np" if w in PERSON else "n"
        if tag in ("v", "vt", "vi", "aux"):
            if w.endswith(("ed", "ing")) and not (w.endswith(ED_OK_SUFF) or w in ED_OK):
                return None
            if w.endswith("s") and not w.endswith(("ss", "us")):
                return None
            return "v"
        if tag == "adj":
            if w.endswith("ing") and w not in ING_NOUN_OK:
                return None
            if w.endswith("ed") and not _ed_ok(w):
                return None
            return "adj"
        if tag == "adv":
            if w.endswith("ly"):
                return "adv"
            return None  # 非 -ly 副词无法安全入槽
        return None  # prep/conj/pron/art/int/aux 等虚词拒收
    # 无词性标注：仅接受后缀信号明确的词
    if len(w.split()) > 1:
        return "phr"
    if w.endswith("ing") and w not in ING_NOUN_OK:
        return None
    if w.endswith("ed") and not _ed_ok(w):
        return None
    if w in PROPERISH:
        return None
    if w.endswith("ly") and len(w) > 5 and w not in LY_NOT_ADV:
        return "adv"
    if w in ER_VERBS:
        return "v"
    if re.search(r"er$", w) and len(w) > 5 and w[:-2] in COMMON_ADJ:
        return "adj"  # 比较级（faster/closer），入形容词槽
    if re.search(r"(tion|sion|ment|ness|ity|ance|ence|ship|hood|ism|age|er|or|ist)$", w) and len(w) > 5:
        return "np" if w in PERSON else "n"
    if re.search(r"(ous|ful|able|ible|ive|less|ish|al|ic)$", w) and len(w) > 5:
        return "adj"
    if w in ADJ_Y:
        return "adj"
    if re.search(r"(ize|ise|ify|ate)$", w) and len(w) > 5:
        return "v"
    return None  # 未知且无信号：拒收，宁缺毋滥（T-W2 搭配硬约束）


LY_NOT_ADV = {"family", "ally", "rally", "belly", "jelly", "holly", "folly", "july",
              "only", "reply", "supply", "apply", "imply", "ugly", "holy", "rely"}
LY_ADJ = {"friendly", "lovely", "lonely", "likely", "deadly", "weekly", "daily",
          "monthly", "yearly", "silly", "early", "elderly"}

# 人物名词 -> 人物句式池（避免 picked up the father 类搭配）
PERSON = {"father", "mother", "brother", "sister", "friend", "police", "doctor",
          "teacher", "student", "people", "person", "man", "woman", "boy", "girl",
          "child", "neighbor", "neighbour", "boss", "guest", "enemy", "master",
          "elder", "driver", "worker", "officer", "soldier", "nurse", "classmate",
          "parent", "cousin", "uncle", "aunt", "husband", "wife", "son", "daughter",
          "king", "queen", "grandfather", "grandmother", "stranger", "customer",
          "player", "reader", "writer", "leader", "partner", "agent", "hero",
          "servant", "guard", "citizen", "villager", "waiter", "assistant"}

# 礼貌语/感叹语 -> 引语句式池
POLITE = {"thanks", "please", "hello", "goodbye", "sorry", "welcome",
          "congratulations", "goodbye", "goodbye"}

# -ing 结尾的合法名词（其余 -ing/-ed 屈折形式拒收，避免 had to called 类错误）
ING_NOUN_OK = {"building", "morning", "evening", "warning", "greeting", "meeting",
               "training", "painting", "drawing", "ending", "beginning", "opening",
               "reading", "feeling", "meaning", "suffering", "wedding", "thing",
               "nothing", "something", "everything", "ring", "king", "spring",
               "string", "wing", "ceiling", "opening", "setting", "cunning", "kidnapping"}
ED_OK_SUFF = ("eed", "ede", "ide", "ude", "ade", "ode")
ED_OK = {"bed", "red", "led", "fed", "wed", "indeed", "inside", "outside",
         "beside", "side", "decide", "made", "wicked", "sacred", "naked", "shade",
         "guide", "pride", "bride", "slide", "episode", "attitude", "include",
         "conclude", "crude", "rude", "kidney", "hundred", "worked", "landed"}

# 无标注路径下 y 结尾形容词白名单（防止 money/plenty 被塞进形容词槽）
ADJ_Y = {"happy", "angry", "easy", "busy", "pretty", "lovely", "lonely", "ugly",
         "silly", "friendly", "cloudy", "rainy", "windy", "sunny", "lucky",
         "funny", "dirty", "noisy", "hungry", "thirsty", "sleepy", "heavy",
         "muddy", "wealthy", "healthy", "early", "deadly", "likely", "kindly"}

# 常见原级形容词：用于识别 er 结尾的比较级（faster/closer），归入 adj 槽
COMMON_ADJ = {"big", "small", "large", "long", "short", "tall", "high", "low",
              "deep", "fast", "slow", "quick", "early", "late", "easy", "hard",
              "strong", "weak", "rich", "poor", "happy", "sad", "angry", "calm",
              "quiet", "loud", "clean", "dirty", "bright", "dark", "warm", "cool",
              "young", "old", "new", "cheap", "free", "safe", "simple", "heavy",
              "light", "narrow", "thick", "thin", "close", "near", "soon", "sweet",
              "cold", "hot", "soft", "great", "kind", "wide", "slow", "clever",
              "brave", "true", "strange", "polite", "cruel", "gross"}

# -er 结尾的原形动词（防止 prefer/offer 被塞进名词槽）
ER_VERBS = {"prefer", "offer", "answer", "enter", "order", "consider",
            "remember", "wonder", "gather", "deliver", "differ", "suffer",
            "transfer", "register", "cover", "discover", "recover", "shiver",
            "wander", "whisper", "trigger", "foster", "filter", "hover",
            "quiver", "simmer", "alter", "butter", "shudder", "waver"}

# 专名/星期月份等（词书真实词条，但入槽会破坏语境）拒收
PROPERISH = {"johnny", "france", "england", "america", "china", "japan", "london",
             "paris", "texas", "africa", "europe", "india", "italy", "spain",
             "russia", "germany", "canada", "australia", "hongkong",
             "sunday", "monday", "tuesday", "wednesday", "thursday", "friday",
             "saturday", "january", "february", "march", "april", "june", "july",
             "august", "september", "october", "november", "december",
             "christmas", "easter", "god", "jesus", "mister", "mister?"}


def _ed_ok(w):
    return w.endswith(ED_OK_SUFF) or w in ED_OK

STOP = set("""a an the of to in on at and or but is are was were be been being do does did
have has had i you he she it we they this that these those my your his her its our their
not no yes can could will would shall should may might must very more most some any all
one two three four five six seven eight nine ten up down out off over as so if then than
there here when where what who how why which about after before into with from by for
also just only even still such other another each every both few many much own same
will shall may might""".split())

PLURAL_ONLY = {"trousers", "scissors", "glasses", "jeans", "shorts", "pants",
               "binoculars", "pliers", "tights", "headphones"}


# ---------------------------------------------------------------- 基础词表（A1-A2 + 叙事常用，自由使用不计配额）

BASE = set("""
the a an of to in on at and or but so if then than as because while until when where
what who how why which that this these those there here now then too also just only
even still again once never always often sometimes usually soon later first last next
final yes no not nor both few many much more most some any all each every other another
same very own left right straight far near near? almost maybe really ever ago yet already
i you he she it we they me him her us them my your his its our their mine yours himself
herself itself myself themselves someone somebody anyone anybody everyone everybody
nobody nothing something anything everything one ones thing things

be am is are was were been being have has had do does did done can could will would
shall should may might must ought need needs needed want wanted hope hoped wish wished
like liked love loved hate hated fear feared care cared mind minded help helped try
tried use used keep kept leave left let find found know knew think thought see saw
look looked watch watched hear heard listen listened feel felt turn turned start
started stop stopped open opened close closed read read write wrote draw drew walk
walked run ran sit sat stand stood wait waited follow followed say said tell told ask
asked answer answered come came go went get got give gave take took make made put pay
paid buy bought sell sold send sent receive received meet met call called show showed
explain explained understand understood learn learned teach taught study studied
practice practiced play played work worked rest slept? sleep slept dream dreamed
become became grow grew begin began begun begin finish finished remain seemed? seem
seemed appear appeared stay stayed return returned arrive arrived reach reached enter
entered fall fell break broke hold held bring brought carry carried throw threw catch
caught touch pushed? push pulled? pull choose chose decide decided agree agreed refuse
refused plan planned manage managed afford continue continue? continue continued
remember forget believe trust doubt doubt? doubt lost win won beat hit hurt save saved
kill die died dead live lived lose lost speak spoke talk talked name named mean meant
smell smelled knock knocked step stepped nod nodded smile smiled end ended move moved
change changed happen happened pass passed pause paused fade faded shake shook sigh

room door window table chair bed floor wall light lamp night morning afternoon evening
day week month year hour minute time place street city town home house water food bread
rice tea coffee bag box book page pen paper letter name word words line hand eye face
head heart money work job school class teacher student friend family mother father
brother sister man woman boy girl child children baby people person world part life
story question answer truth secret plan idea way end point moment sound voice number
list note key card phone screen message call visit sleep silence breath breath? walk
dream word rain wind snow sun moon star sky cloud fire smoke glass bottle cup plate
knife key lock chain rope wire lamp candle shadow dust stone rock sand ground earth
field tree road path corner bridge gate wall fence building tower shop store market
station train bus car bike boat ship plane ticket coin price cost bill debt gold food
meal dinner lunch breakfast salt sugar oil body mouth nose finger arm leg foot back
bone skin hair blood doctor medicine hospital illness man woman neighbor boss worker
team group crowd human guest friend enemy master law order rule test exam grade score
game prize gift task duty office meeting report file deal trade business company bank
profit market customer sale class lesson desk clock watch second season spring summer
autumn winter midnight noon dusk dawn daybreak fog rain? storm siren? machine camp
map drum fuel? iron copper wooden cloth oil? shoes coat hat dress shirt clothes watch
top bottom side edge center front middle beginning distance step name? reason cause
result chance luck risk danger safety power strength skill memory past future present
history news sign mark plan? thought space form shape color red blue white black green

big small large little long short tall high low deep wide thick thin heavy soft hard
smooth rough sharp strong weak firm solid full empty shut fast slow quick early late
easy difficult simple cheap free rich poor happy sad glad angry calm quiet loud noisy
safe dangerous important serious possible impossible necessary enough ready fine sure
afraid tired hungry sick well better worse best worst different similar strange normal
special common whole half single honest kind cruel fair polite clever smart stupid
brave patient careful careless useful useless sorry proud lucky famous alive awake
alone lost gone new old young hot cold warm cool dry wet clean dirty dark bright clear
light heavy worn broken silent still? awake? empty? whole? awake

now then today tonight tomorrow yesterday inside outside upstairs downstairs everywhere
away back together alone instead else anyway nearby quickly slowly quietly loudly
suddenly finally immediately carefully badly well hardly barely gently firmly softly
widely simply exactly probably perhaps maybe certainly truly really almost nearly
twice once

why what how when where who whom whose which whether though although despite because
since after before during between among across along around behind below above under
over through against without within toward

exam ticket results? morning? planning? expected? planned method stranger proof clue
anymore breathing curtain footprints? expected expect expected waited? knocking? bells?
""".split())

BASE = {w.strip("?") for w in BASE if w.strip("?")}

# 迭代补丁：自检发现的模板用词遗漏
BASE |= set("""
about of at by for from into with on in up down out off over under again upon
pick picked count counted lift lifted problem check check? hall air neither stronger
aside three rush wrong sentence earlier seen usual dare promise promised bigger
accident footsteps good bad right true real false so than asleep asleep? seldom
somewhere somehow myself himself herself themselves itself
""".split())

BASE |= set("""
account add basket cash classroom cut direction dumbest east exit four further
garden halfway harder heavier herb jar joined kitchen lighter lit matter missed
mountain north photo radio rainy river roll slower stove sweeping tablet thanks
tool two warning writing yard one five six seven eight nine ten twelve hundred
table card boot rope net web cave valley fog plain broad steep steep? outer inner
gather gathered led leader led? suppose supposed suppose? solve solved invent
guest guest? stranger indeed gift given gave gain gained grown raised rose fallen
driven written spoken taken given gone done made said told sent kept left held
stood understood built bought brought caught taught thought found paid sold
built torn worn stolen chosen driven repeat repeated whisper whispered
""".split())


# ---------------------------------------------------------------- 五题材（T-W2 主题 -> API genre id）

THEMES = [
    {
        "tw2": "修仙", "genre": "修仙", "structure": "常规连载",
        "casts": [
            [("Yan Bei", "he"), ("Elder Qin", "she"), ("Xiao Man", "she")],
            [("Su Han", "he"), ("Master Cui", "he"), ("Ying Er", "she")],
            [("Gu Qing", "she"), ("Senior Bai", "he"), ("Little Tong", "he")],
        ],
        "places": ["herb garden", "east hall", "stone path", "back mountain",
                   "old well", "store room", "front gate", "north yard"],
        "times": ["before dawn", "at noon", "at dusk", "late at night",
                  "after the rain", "when the fog lifted"],
        "props": ["medicine basket", "jade tablet", "old manual", "iron rake",
                  "paper charm", "wooden box", "clay jar", "small stove"],
        "lex": {"jade": "玉", "manual": "功法", "charm": "符", "rake": "药锄", "clay": "陶土"},
        "title_a": ["The Seventh", "The Quiet", "The Outer", "The Broken",
                    "The Last", "The Hidden", "The Small", "The Long"],
        "title_b": ["Year", "Garden", "Gate", "Manual", "Night", "Season", "Well", "Stair"],
        "beats": ["The Seventh Year", "The Wrong Basket", "First Move",
                  "The Rule Is the Hole", "Seven Years Settled", "The Gate Opens"],
    },
    {
        "tw2": "穿越", "genre": "穿越", "structure": "全局埋底反转",
        "casts": [
            [("Cao Yan", "he"), ("Aunt Bai", "she"), ("Ah Sang", "she")],
            [("Xu Guan", "he"), ("Keeper Liu", "she"), ("Xiao Man", "she")],
            [("Shen Yan", "she"), ("Old Zhou", "he"), ("Ah Ning", "she")],
        ],
        "places": ["old house", "book room", "front street", "river dock",
                   "family shrine", "kitchen yard", "town gate", "back lane"],
        "times": ["early morning", "at noon", "at dusk", "after dark",
                  "before the rain", "when the lamps were lit"],
        "props": ["old ledger", "iron key", "worn letter", "copper coin",
                  "paper list", "wooden box", "oil lamp", "cloth bag"],
        "lex": {"ledger": "账册", "shrine": "祠堂", "dock": "渡口", "lane": "巷子"},
        "title_a": ["The Borrowed", "The Wrong", "The Second", "The Unclaimed",
                    "The Old", "The Returned", "The Quiet", "The Borrowed"],
        "title_b": ["Room", "Ledger", "Name", "Spring", "Year", "Lamp", "House", "Coin"],
        "beats": ["The Wrong Room", "Stay Alive First", "The First Mistake",
                  "Someone Knew the Name", "The Rules Turn", "Stay or Go Back"],
    },
    {
        "tw2": "都市逆袭", "genre": "都市", "structure": "常规连载",
        "casts": [
            [("Lu Chen", "he"), ("Sister Han", "she"), ("Xiao Wei", "she")],
            [("He Chuan", "he"), ("Uncle San", "he"), ("Ah Zhe", "she")],
            [("Su Wan", "she"), ("Old Nie", "he"), ("Lao Chen", "he")],
        ],
        "places": ["night market", "subway exit", "rented room", "office tower",
                   "street corner", "hospital hall", "corner shop", "city bridge"],
        "times": ["two in the morning", "at rush hour", "in the afternoon",
                  "after work", "on rainy nights", "before daybreak"],
        "props": ["cash box", "phone bill", "old account book", "work badge",
                  "paper bag", "key card", "medicine box", "street map"],
        "lex": {"badge": "工牌", "subway": "地铁", "rented": "租的"},
        "title_a": ["The Night", "The Last", "The Old", "The Quiet",
                    "The Long", "The Half", "The Slow", "The Small"],
        "title_b": ["Shift", "Train", "Win", "Street", "Bill", "Light", "Corner", "Room"],
        "beats": ["The Night Shift", "The Balance Breaks", "The First Step",
                  "They Were Ready", "Cards on the Table", "Half a Win"],
    },
    {
        "tw2": "科幻末世", "genre": "末世", "structure": "常规连载",
        "casts": [
            [("Zhou Heng", "he"), ("Old Duan", "he"), ("Xiao Man", "she")],
            [("Shen Mo", "she"), ("Captain Xu", "he"), ("Dou Zi", "he")],
            [("Lin An", "she"), ("Team Xu", "he"), ("Ah He", "he")],
        ],
        "places": ["water station", "radio room", "old shelter", "food store",
                   "watch tower", "east gate", "machine room", "night camp"],
        "times": ["at daybreak", "at noon", "by evening", "late at night",
                  "after the storm", "when the sirens stopped"],
        "props": ["water drum", "old radio", "fuel can", "gate key",
                  "hand lamp", "paper list", "tool box", "wire roll"],
        "lex": {"shelter": "避难所", "siren": "警报", "fuel": "燃料", "drum": "水桶"},
        "title_a": ["The Long", "The Last", "The Silent", "The Broken",
                    "The Cold", "The First", "The Quiet", "The Narrow"],
        "title_b": ["Night", "Signal", "Water", "Shelter", "Winter", "Dawn", "Gate", "Room"],
        "beats": ["Day Seven", "The Water Count", "First Trip Out",
                  "Someone Moved First", "Settle the Account", "One More Night"],
    },
    {
        "tw2": "重生", "genre": "重生", "structure": "全局埋底反转",
        "casts": [
            [("Shen Chi", "he"), ("Old Chen", "he"), ("Ah Nian", "she")],
            [("Jiang Ye", "he"), ("Mrs. Lin", "she"), ("Xiao Man", "she")],
            [("Gu Nan", "she"), ("Mr. Zhao", "he"), ("Ah Zhe", "he")],
        ],
        "places": ["exam hall", "old classroom", "street corner", "hospital hall",
                   "bus stop", "old street", "school gate", "night classroom"],
        "times": ["the night before the exam", "at four in the morning",
                  "on results day", "on rainy nights", "ten years earlier",
                  "before daybreak"],
        "props": ["exam ticket", "old phone", "paper diary", "train ticket",
                  "old photo", "test paper", "room key", "medicine box"],
        "lex": {"diary": "日记", "ticket": "准考证"},
        "title_a": ["Back to", "The Second", "The Night", "The Missed",
                    "The Old", "The Last", "The Quiet", "The Long"],
        "title_b": ["That Night", "Chance", "Summer", "Exam", "Page", "Street",
                    "Room", "Morning"],
        "beats": ["The Night Before", "Every Ending Known", "One Small Change",
                  "Someone Else Remembers", "The Key Night", "The Debt Paid"],
    },
]


# ---------------------------------------------------------------- 英文句式池

SCENES = {
    0: [
        "{time}, the {place} was almost empty.",
        "{s} stayed at the {place} until it was late.",
        "The day looked like every other day.",
        "Only half the lights at the {place} were on.",
        "{s} put the {prop} down, then picked it up again.",
        "Outside, nothing moved. The {place} was too quiet.",
        "Nobody said that today would be different.",
        "{s} counted the {prop} twice. The number was right.",
        "There was dust on the floor of the {place}.",
        "The day went slower than usual.",
        "{s} stood by the door and watched the {place} for a while.",
        "Everything looked normal. That was the problem.",
        "The air smelled of old paper and dust.",
        "{s} knew it was time to leave, but did not move.",
        "The {prop} sat where it always sat.",
        "Nobody came, and nobody called.",
    ],
    1: [
        "It started with one sentence.",
        "{time}, a stranger came to the {place}.",
        "{s} heard the sound first, then saw who it was.",
        "The paper was pushed to the middle of the table.",
        "Everybody stopped for a moment, then went on.",
        "The {prop} was gone.",
        "Someone asked a question that nobody wanted to answer.",
        "After that, the rules changed.",
        "When {s} came back, the door was open.",
        "There were marks on the floor, from the door to the window.",
        "{s} was the first to see that something was wrong.",
        "The words were quiet, and that made them clear.",
        "From that moment, everything was different.",
        "This was not an accident.",
        "{s} read the paper twice and put it away.",
        "The {prop} was not where it should be.",
    ],
    2: [
        "{s} decided to stop waiting.",
        "The first try used the dumbest method.",
        "The {place} was harder to enter than expected.",
        "{s} took the {prop} and went out.",
        "{s} kept thinking about that sentence on the way.",
        "Things did not go as planned.",
        "{s} asked three people and got three answers.",
        "This time, nobody stood with {s}.",
        "{s} stood outside the {place} for a long time before knocking.",
        "The door opened a little, then closed.",
        "The answer was one word: no.",
        "{s} stepped back and waited.",
        "When it was dark, the lights of the {place} came on one by one.",
        "For the first time, {s} felt that this was bigger than expected.",
        "{s} went back with empty hands.",
        "Nobody opened the gate.",
    ],
    3: [
        "The second time, {s} changed direction.",
        "In a corner of the {place}, there were things nobody wanted.",
        "{s} found something wrong with the {prop}.",
        "The other side moved one step earlier.",
        "Someone sent a message that sounded like a warning.",
        "{time}, {s} finally saw that name.",
        "The answer was right there. Nobody wanted to read it out.",
        "{s} turned the {prop} over. There was writing on the back.",
        "The line was small, as if it was afraid of being seen.",
        "The name was one {s} had seen before.",
        "At that moment, every clue joined into one line.",
        "{s} understood one thing. The question itself was wrong.",
        "{s} went back to the {place} and came in through the back door.",
        "Someone was waiting.",
        "\"You came earlier than I thought.\"",
        "{s} said nothing and put the {prop} on the table.",
        "The other side's face changed for a second, then went still.",
        "This time, {s} was the one asking.",
    ],
    4: [
        "Everybody sat down in the same room.",
        "{s} put the {prop} in the middle of the table.",
        "Nobody spoke first.",
        "Halfway through, someone cut in.",
        "The room went very quiet.",
        "{s} said everything that had to be said.",
        "Someone stood up, then sat down again.",
        "This time, the other side had to explain.",
        "\"Do you have proof?\"",
        "{s} pushed the {prop} across the table.",
        "The room was so quiet that the clock could be heard.",
        "Someone began to change the story.",
        "{s} did not push further, only wrote it down.",
        "At the end of the meeting, three people were left.",
        "\"This ends here.\"",
        "{s} shook {p_poss} head.",
        "Everything that could be said was said.",
        "Nobody tried to stop {p_obj}.",
    ],
    5: [
        "The matter cooled down, but nobody felt easy.",
        "{time}, the {place} went quiet again.",
        "{s} put the {prop} away and did not look at it again.",
        "The result was lighter than expected, and heavier too.",
        "Some people left. Some stayed.",
        "This night passed. The next night waited.",
        "{s} knew this was only half of it.",
        "When the door closed, there were still footsteps outside.",
        "{s} sat in the {place} until daybreak.",
        "There were three missed calls. {s} did not answer any of them.",
        "The work was done, and {s} felt empty.",
        "Someone came to say thanks. {s} said it was not needed.",
        "\"What happens next?\" someone asked.",
        "\"We will see.\"",
        "On the street, someone was sweeping.",
        "A new day started as usual.",
        "{s} walked out of the {place} and did not look back.",
        "{s} told only half of this story.",
        "The other half stayed in {p_poss} heart.",
    ],
}

REACTS = [
    "{s} did not explain.",
    "Neither of them spoke.",
    "A car passed outside.",
    "The words fell like stones into water.",
    "{s} looked down.",
    "Only breathing was left in the room.",
    "The clock moved once.",
    "The wind lifted one corner of the curtain.",
    "It started to rain.",
    "The glass of water on the table had gone cold.",
    "This was not an answer.",
    "Nobody moved.",
    "Footsteps went down the hall and faded.",
    "{s} moved the cup aside.",
    "The lamp went dark, then bright again.",
    "Nobody picked up the words.",
    "{s} felt a little cold.",
    "Both of them watched the door.",
    "{s} pushed the chair back a little.",
    "There was a smell of dust in the air.",
    "The shadow at the door moved a little.",
    "{s} put the coat on the chair.",
    "The clock stopped for one second, then went on.",
    "Outside, the wind got stronger.",
]

TRANS = [
    "After a while, {s} spoke.",
    "{s} did not move at once.",
    "Things stopped there.",
    "The next words came slowly.",
    "The other side did not rush {s}.",
    "Once the words were out, they could not come back.",
    "{s} paused.",
    "Everybody waited for {s} to go on.",
]

N_ANY_T = [  # 人物/事物通用的安全句式
    "{s} thought about the {w} all night.",
    "Nobody wanted to talk about the {w}.",
    "\"What about the {w}?\" {s} asked.",
    "The {w} changed everything.",
    "That {w} changed everything.",
    "By morning, the {w} meant something different.",
    "All the talk came back to the {w}.",
    "The {w} said more than anyone wanted to hear.",
    "{s} kept {p_poss} eyes on the {w}.",
    "{s} waited for the {w}.",
    "The {w} was gone.",
    "\"The {w} is the problem,\" {s} said.",
]

N_OBJ_T = [  # 仅用于事物名词
    "The {w} was still on the table.",
    "{s} looked at the {w} and said nothing.",
    "{s} picked up the {w}, then put it down.",
    "{s} picked up the {w} and went out.",
    "The {w} was heavier than it looked.",
    "{s} put the {w} in the middle of the table.",
    "{s} wrote the {w} on the paper.",
    "There was no time to check the {w}.",
    "{s} counted the {w} twice.",
    "Nobody touched the {w}.",
    "The {w} was the only thing left.",
    "{s} pushed the {w} across the table.",
]

PERSON_T = [  # 人物名词专用
    "The {w} did not answer.",
    "\"Ask the {w},\" {s} said.",
    "{s} waited for the {w} to speak.",
    "Nobody believed the {w}.",
    "The {w} was not there that morning.",
    "\"The {w} knows,\" {s} said.",
    "Nobody stopped the {w}.",
    "The {w} came in without knocking.",
]

V_T = [
    "{s} had to {w}.",
    "\"You have to {w},\" {s} said.",
    "{s} wanted to {w}, but did not.",
    "Nobody was willing to {w} first.",
    "{s} tried to {w}. It did not work.",
    "There was no way but to {w}.",
    "{s} refused to {w}.",
    "It was time to {w}.",
    "{s} learned to {w} the hard way.",
    "{p_sub} did not {w}. Not this time.",
    "\"Why did you not {w}?\" {s} asked.",
    "{s} agreed to {w}, slowly.",
    "For once, {s} chose to {w}.",
    "First, {s} would {w}. Then everything else.",
    "{s} could not {w} anymore.",
    "Somebody had to {w}. That somebody was {s}.",
    "It was too late to {w}.",
    "{s} promised to {w} and kept the word.",
    "The plan was simple: {w}, then wait.",
    "{s} did not dare to {w}.",
]

ADJ_T = [
    "It felt {w}.",
    "The room was too {w}.",
    "Everything looked {w} that morning.",
    "\"That is {w},\" {s} said.",
    "The night was {w}, and long.",
    "It was not {w}, not really.",
    "{s} sounded {w} on the phone.",
    "The silence was {w}.",
    "By the end, it was {w}.",
    "The answer was simple and {w}.",
    "It was {w} in a way {s} could not explain.",
    "Nothing about it felt {w}.",
    "The morning came, and it was still {w}.",
    "\"Too {w},\" {s} said. \"That is the whole problem.\"",
]

ADV_T = [
    "{s} closed the door {w}.",
    "{s} nodded {w}.",
    "{s} smiled {w}.",
    "It ended {w}.",
    "{s} answered {w}.",
    "The door opened {w}.",
    "Time passed {w}.",
    "{s} shook {p_poss} head {w}.",
    "The lights went out {w}.",
    "Everything moved {w} that day.",
]

PHR_T = [
    "\"{w},\" {s} said.",
    "\"{w}?\" {s} asked.",
    "{s} repeated one line: \"{w}.\"",
    "There was one word for it: {w}.",
    "\"The rule is {w},\" {s} said.",
    "On the paper, there was one line: {w}.",
    "\"{w}.\" That was the whole answer.",
    "{s} kept saying the same thing: {w}.",
    "The plan had a name: {w}.",
    "\"{w},\" {s} said, and left it there.",
]

SENT_POOLS = {"n": N_ANY_T + N_OBJ_T, "np": PERSON_T + N_ANY_T,
              "v": V_T, "adj": ADJ_T, "adv": ADV_T, "phr": PHR_T,
              "x": N_ANY_T}  # x 兜底走通用名词句式

PLURAL_SAFE_ADJ_FRAME_FOR_N = None  # 占位：复数名词走 were/复数安全句式


# ---------------------------------------------------------------- 词表选择

def usable_en(w):
    if not isinstance(w, dict):
        return None
    word = str(w.get("word") or "").strip()
    gloss = str(w.get("gloss") or w.get("meaning") or "").strip()
    if not word or not gloss:
        return None
    if not re.fullmatch(r"[a-z][a-z']{2,20}", word):
        return None
    lw = word.lower()
    if lw in STOP or len(lw) < 3:
        return None
    if "'" in lw:
        return None
    if lw in PLURAL_ONLY:
        return None
    zh = clean_gloss(gloss)
    if len(zh) < 2 or not re.search(r"[\u4e00-\u9fff]", zh):
        return None
    if lw in POLITE:
        return {"word": lw, "zh": zh, "pos": "phr"}
    pos = detect_pos(lw, gloss)
    if pos is None or pos == "phr":
        return None  # 纯英文模式只用单词，短语与虚词弃用
    return {"word": lw, "zh": zh, "pos": pos}


def pick_even(pool, k, rng):
    if len(pool) <= k:
        return pool[:]
    step = len(pool) / k
    out = []
    for i in range(k):
        lo = int(i * step)
        hi = max(lo + 1, int((i + 1) * step))
        out.append(rng.choice(pool[lo:hi]))
    return out


def select_words_en(book, total, rng):
    """选出 usable 单词，按词长居中优先排序；返回 list[dict]。"""
    seen, pool = set(), []
    for w in book.get("words") or []:
        u = usable_en(w)
        if not u or u["word"] in seen:
            continue
        seen.add(u["word"])
        pool.append(u)
    pool.sort(key=lambda x: (0 if 4 <= len(x["word"]) <= 9 else 1,
                             abs(len(x["word"]) - 6)))
    keep = max(total, int(len(pool) * 0.55))
    return pool[:keep]


def split_groups(pool, per, n_groups, rng):
    """把词池均分成 n_groups 组（每组 per 个）；不足时循环复用。"""
    groups = []
    idx = 0
    for _ in range(n_groups):
        g = []
        while len(g) < per:
            if idx >= len(pool):
                idx = 0
                if not pool:
                    break
            g.append(pool[idx])
            idx += 1
        groups.append(g)
    return groups


# ---------------------------------------------------------------- 槽位规划

def plan_slots(words, ch_num):
    n = len(words)
    weights = [ch_num - k + 1 for k in range(ch_num)]
    total = sum(weights)
    plan = [max(1, round(n * w / total)) for w in weights]
    while sum(plan) > n:
        plan[plan.index(max(plan))] -= 1
    while sum(plan) < n:
        plan[plan.index(max(plan))] += 1

    per_ch, idx = [], 0
    for k in plan:
        per_ch.append(words[idx:idx + k])
        idx += k

    first = {}
    for ch, ws in enumerate(per_ch, 1):
        for w in ws:
            first[w["word"]] = ch

    last = {w["word"]: 0 for w in words}
    by_ch = {}
    for ch in range(1, ch_num + 1):
        new = per_ch[ch - 1]
        slots = [(w["word"], w["zh"], w["pos"], first[w["word"]])
                 for w in new for _ in range(INTRO_SLOTS)]
        active = [w for w in words if first[w["word"]] < ch]
        active.sort(key=lambda w: (last[w["word"]], first[w["word"]]))
        for w in active[:REPRO_PER_CH]:
            slots.append((w["word"], w["zh"], w["pos"], first[w["word"]]))
            last[w["word"]] = ch
        for w in new:
            last[w["word"]] = ch
        by_ch[ch] = slots
    return by_ch, first


# ---------------------------------------------------------------- 渲染

def cap(text):
    """句子首字母大写；跳过以引号开头或在引号内的部分。"""
    if text.startswith("\""):
        return text
    for i, ch in enumerate(text):
        if ch.isalpha():
            return text[:i] + text[i].upper() + text[i + 1:]
        if ch not in " \t":
            break
    return text


def build_chapter_en(theme, slots, ch, rng, used_names, sent_used):
    slots = list(slots)
    rng.shuffle(slots)
    cast = used_names
    pron = dict(cast)
    scene_key = min(5, max(0, ch - 1))
    scenes = SCENES[scene_key]
    s_used, t_used = Counter(), set()
    paras, i = [], 0
    last_s = None
    while i < len(slots):
        group = slots[i:i + 2]
        i += 2
        cands = [c for c in cast if c[0] != last_s] or list(cast)
        s = rng.choices(cands, weights=[6 if c == cast[0] else 2 for c in cands])[0]
        last_s = s[0]
        name, p_sub = s
        p_poss = "his" if p_sub == "he" else "her"
        p_obj = "him" if p_sub == "he" else "her"
        ctx = {"s": name, "p_sub": p_sub, "p_poss": p_poss, "p_obj": p_obj,
               "place": rng.choice(theme["places"]),
               "time": rng.choice(theme["times"]),
               "prop": rng.choice(theme["props"])}

        si = min(range(len(scenes)), key=lambda x: (s_used[x], rng.random()))
        s_used[si] += 1
        parts = [cap(scenes[si].format(**ctx))]

        for idx, (w, zh, pos, first) in enumerate(group):
            pool = SENT_POOLS.get(pos, SENT_POOLS["x"])
            ti = min(range(len(pool)), key=lambda x: (sent_used[pos][x], rng.random()))
            sent_used[pos][ti] += 1
            if idx == 1 and rng.random() < 0.3:
                tp = [x for x in range(len(TRANS)) if x not in t_used] or list(range(len(TRANS)))
                ti2 = rng.choice(tp)
                t_used.add(ti2)
                parts.append(TRANS[ti2].format(**ctx))
            parts.append(cap(pool[ti].format(w=w, s=name, p_sub=p_sub,
                                             p_poss=p_poss, p_obj=p_obj)))

        parts.append(cap(rng.choice(REACTS).format(**ctx)))
        paras.append(" ".join(parts))
    return "\n\n".join(paras)


# ---------------------------------------------------------------- 自检

TOKEN_RE = re.compile(r"[A-Za-z]{3,}")


def check_body(body, target_words, allowed_tokens):
    bad = defaultdict(int)
    for tok in TOKEN_RE.findall(body.lower()):
        if tok in allowed_tokens or tok in target_words:
            continue
        # 词干候选：剥 ed/ing/s 及 e-恢复（believe+ed、write+ing 等）
        cands = {tok[:-1], tok[:-2], tok[:-3]}
        if tok.endswith("ing"):
            cands |= {tok[:-3] + "e", tok[:-1]}
        if tok.endswith("ies"):
            cands.add(tok[:-3] + "y")
        if any(c in allowed_tokens or c in target_words for c in cands if c):
            continue
        bad[tok] += 1
    return dict(bad)


def count_word(text, w):
    return len(re.findall(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w), text.lower()))


# ---------------------------------------------------------------- 主流程

def annotate_chapter(body, lex, done):
    """对单章正文做难词首现注释；done 跨章共享，保证全书只注一次。"""
    hard = []
    for w, zh in sorted(lex.items()):
        if w in done:
            continue
        pat = re.compile(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w))
        if pat.search(body):
            body = pat.sub("%s (%s)" % (w, zh), body, count=1)
            hard.append(w)
            done.add(w)
    return body, hard


def main():
    os.makedirs(OUT, exist_ok=True)
    for old in glob.glob(os.path.join(OUT, "*.md")):
        os.remove(old)

    books = []
    for p in sorted(glob.glob(os.path.join(SYL, "*.json"))):
        n = os.path.basename(p)
        if n.startswith("."):
            continue
        try:
            d = json.load(open(p, encoding="utf-8"))
        except Exception:
            continue
        if isinstance(d, dict) and d.get("words"):
            d["_file"] = n
            books.append(d)

    qualifying = [b for b in books if len(b.get("words") or []) >= MIN_WORDBOOK_WORDS]
    print("wordbooks: %d, qualifying(>=1500): %d, novels to build: %d"
          % (len(books), len(qualifying), len(qualifying) * len(THEMES)))

    index, seed_novels, violations = [], [], {}
    skipped = []
    seq = 0
    for bi, book in enumerate(qualifying, 1):
        bid = str(book.get("id") or os.path.splitext(book["_file"])[0])
        for ti, theme in enumerate(THEMES):
            rng = random.Random("tw2-en-%s-%s" % (bid, theme["tw2"]))
            pool = select_words_en(book, 200, rng)
            groups = split_groups(pool, 40, len(THEMES), rng)
            words = groups[ti]
            if len(words) < 8:
                skipped.append({"book_id": bid, "book_title": book.get("title"),
                                "theme": theme["tw2"], "reason": "usable single words < 8"})
                continue

            ch_num = 6
            by_ch, first_of = plan_slots(words, ch_num)
            cast = rng.choice(theme["casts"])
            allowed_tokens = set(BASE)
            allowed_tokens |= {t.lower() for n, _ in cast for t in n.split()}
            allowed_tokens |= set(theme["lex"])
            allowed_tokens |= {"mr", "mrs"}
            target_words = {w["word"] for w in words}

            sent_used = defaultdict(Counter)
            chapters = []
            for ch in range(1, ch_num + 1):
                body = build_chapter_en(theme, by_ch[ch], ch, rng, cast, sent_used)
                chapters.append({"num": ch, "title": theme["beats"][ch - 1], "body": body})

            # 复现保底：不足 MIN_REPEAT 的词在末章补句
            def prose():
                return "\n\n".join(c["body"] for c in chapters)

            word_meta = {w["word"]: (w["zh"], w["pos"]) for w in words}
            occ = {w: count_word(prose(), w) for w in word_meta}
            missing = [w for w, c in occ.items() if c < MIN_REPEAT]
            if missing:
                add = []
                for w in missing:
                    zh, pos = word_meta[w]
                    pool_t = SENT_POOLS.get(pos, SENT_POOLS["x"])
                    name = cast[0][0]
                    for _ in range(MIN_REPEAT - occ[w]):
                        add.append(pool_t[rng.randrange(len(pool_t))].format(
                            w=w, s=name, p_sub=cast[0][1],
                            p_poss="his" if cast[0][1] == "he" else "her",
                            p_obj="him" if cast[0][1] == "he" else "her"))
                chapters[-1]["body"] += "\n\n" + " ".join(add)
                occ = {w: count_word(prose(), w) for w in word_meta}

            # 引入章 >=2 校验
            intro_ch_counts = {}
            for c in chapters:
                for w in word_meta:
                    if first_of[w] == c["num"]:
                        intro_ch_counts[w] = count_word(c["body"], w)

            # 难词内联注释：逐章首现注释，写回章节正文
            hard_list, hard_done = [], set()
            for c in chapters:
                c["body"], ch_hard = annotate_chapter(c["body"], theme["lex"], hard_done)
                hard_list += ch_hard

            prose_text = prose()
            bad = check_body(prose_text, target_words, allowed_tokens)
            if bad:
                violations["%s|%s" % (bid, theme["tw2"])] = bad

            title = rng.choice(theme["title_a"]) + " " + rng.choice(theme["title_b"])
            fname = "%03d_%s_%s.md" % (bi, theme["genre"],
                                       re.sub(r"[^A-Za-z0-9]", "", title))
            path = os.path.join(OUT, fname)

            new_list = sorted(word_meta)
            L = []
            L.append("# %s · 《%s》(EN)" % (theme["tw2"], title))
            L.append("")
            L.append("> **词书**：%s（%s 词）｜**题材**：%s｜**模式**：T-W2 纯英文（格式 C）｜**结构**：%s"
                     % (book.get("title"), len(book.get("words") or []),
                        theme["tw2"], theme["structure"]))
            L.append("> **密度**：每词全书 >=%d 次｜引入章 >=%d 次｜**章数**：%d｜**核心词**：%d"
                     % (MIN_REPEAT, 2, ch_num, len(words)))
            L.append("> **人物**：%s" % "｜".join(n for n, _ in cast))
            L.append("")
            L.append("<!--META-->")
            L.append("wordbook: %s" % book.get("title"))
            L.append("theme: %s" % theme["tw2"])
            L.append("new_word_list:[%s]" % ",".join(new_list))
            L.append("review_word_list:[]")
            L.append("proper_noun_list:[%s]" % ",".join(n for n, _ in cast))
            L.append("hard_word_with_cn:[%s]" % ",".join(hard_list))
            L.append("<!--END_META-->")
            L.append("")
            for c in chapters:
                L += ["## Chapter %d %s" % (c["num"], c["title"]), "", c["body"], ""]
            L += ["---", "", "### 词表（内部校验用，App 阅读态不展示）", "",
                  "| 单词 | 释义 | 首现章 | 全书出现 |", "|---|---|---|---|"]
            for w in word_meta:
                zh, pos = word_meta[w]
                L.append("| %s | %s | 第%d章 | %d |" % (w, zh, first_of[w], occ[w]))
            L += ["", "**复现说明**：每个目标词全书出现 >=%d 次、引入章 >=2 次；"
                      "正文为 ONLY ENGLISH，目标词不加注释，主题难词首次出现带 (中文)。"
                      % MIN_REPEAT, ""]
            open(path, "w", encoding="utf-8").write("\n".join(L))

            # ---- seed JSON 章
            seed_chapters = []
            for ci, c in enumerate(chapters, 1):
                ch_text = c["body"]
                rows = [{"word": w,
                         "pos": word_meta[w][1],
                         "meaning": word_meta[w][0],
                         "chapter_count": 1,
                         "exposure_count": occ[w]}
                        for w in word_meta if first_of[w] == ci]
                tail = [x.strip() for x in re.split(r"(?<=[.!?])\s+", ch_text) if x.strip()]
                seed_chapters.append({
                    "chapter_num": ci,
                    "chapter_title": "Chapter %d %s" % (ci, c["title"]),
                    "content": ch_text,
                    "vocab_list": rows,
                    "genre": theme["genre"],
                    "book_id": bid,
                    "plot_structure": theme["structure"],
                    "density_tier": 3,
                    "gap_report": "",
                    "source_md": fname,
                    "cliffhanger": (tail[-1][:80] if tail else ""),
                    "story_synopsis": ("Chapter %d %s" % (ci + 1, chapters[ci]["title"])
                                       if ci < ch_num else ""),
                    "highlight": c["title"],
                })

            seed_novels.append({
                "file": fname,
                "genre": theme["genre"],
                "theme_tw2": theme["tw2"],
                "mode": "T-W2-EN",
                "book_id": bid,
                "book": book.get("title"),
                "novel_title": title,
                "structure": theme["structure"],
                "chapters": seed_chapters,
            })
            index.append({
                "book_id": bid, "book_title": book.get("title"),
                "exam_tag": book.get("examTag"),
                "theme": theme["tw2"], "genre": theme["genre"],
                "novel_title": title, "chapters": ch_num,
                "core_words": len(words),
                "total_occurrences": sum(occ.values()),
                "min_occurrence": min(occ.values()),
                "min_intro_occurrence": min(intro_ch_counts.values()) if intro_ch_counts else 0,
                "hard_words": hard_list,
                "file": fname,
            })
            seq += 1
            print("[%3d/%3d] %-4s %-10s 词%2d 章%d 最低%d" % (
                seq, len(qualifying) * len(THEMES), theme["genre"], title[:16],
                len(words), ch_num, min(occ.values())))

    json.dump({
        "generated": "2026-12-02",
        "rule": "T-W2 纯英文（格式 C）：词量>=1500 词书 × 5 题材全覆盖；"
                "每词全书>=7次、引入章>=2次；目标词不注释、主题难词首现带(中文)",
        "theme_tw2_to_genre": {"修仙": "修仙", "穿越": "穿越", "都市逆袭": "都市",
                               "科幻末世": "末世", "重生": "重生"},
        "total_novels": len(index),
        "source_wordbooks": len(qualifying),
        "skipped": skipped, "novels": index,
    }, open(os.path.join(HERE, "english_books_index.json"), "w", encoding="utf-8"),
        ensure_ascii=False, indent=1)

    json.dump({"novels": seed_novels},
              open(os.path.join(HERE, "english_books_seed.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)

    ch_total = sum(len(n["chapters"]) for n in seed_novels)
    print("generated novels: %d, chapters: %d, violation novels: %d"
          % (len(index), ch_total, len(violations)))
    if violations:
        sample = list(violations.items())[:5]
        for k, v in sample:
            print("VIOLATION", k, sorted(v.items(), key=lambda x: -x[1])[:10])
        all_bad = Counter()
        for v in violations.values():
            all_bad.update(v)
        print("TOP bad tokens:", all_bad.most_common(30))
        json.dump(violations, open(os.path.join(HERE, "_tw2_violations.json"), "w",
                                   encoding="utf-8"), ensure_ascii=False, indent=1)
    else:
        if os.path.exists(os.path.join(HERE, "_tw2_violations.json")):
            os.remove(os.path.join(HERE, "_tw2_violations.json"))
        print("ALL VOCAB CHECKS PASS")


if __name__ == "__main__":
    main()

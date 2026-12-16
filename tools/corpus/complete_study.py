"""Build missing bilingual usage examples and a separate self-check for every sense."""

import json
import re
import sqlite3
import sys
from pathlib import Path

from .study_reference import banned, normalized

# Replace context in both languages together. Never edit a target span.
PAIRS = """
my brother|我哥哥|my cousin|我表哥
my sister|我姐姐|my cousin|我表姐
my mother|我妈妈|my aunt|我阿姨
my father|我爸爸|my uncle|我叔叔
my friend|我朋友|my classmate|我同学
our school|我们学校|our local school|我们当地的学校
the teacher|老师|our science teacher|我们的科学老师
the students|学生们|the sixth graders|六年级的学生们
the children|孩子们|the kids in our class|我们班的孩子们
the kids|孩子们|the young campers|小营员们
the team|团队|our design team|我们的设计团队
the coach|教练|our new coach|我们的新教练
the manager|经理|the new manager|新经理
the company|公司|the local company|当地的公司
the park|公园|the riverside park|河滨公园
the bus|公交车|the school bus|校车
the meeting|会议|the planning meeting|策划会
the game|比赛|the final match|决赛
the book|这本书|the novel|这本小说
the car|汽车|the van|面包车
the dog|狗|the puppy|小狗
the cat|猫|the kitten|小猫
after school|放学后|after class|下课后
yesterday|昨天|last Friday|上周五
tomorrow|明天|next Tuesday|下周二
last week|上周|last month|上个月
this morning|今天早上|yesterday morning|昨天早上
every day|每天|every Saturday|每周六
Monday|周一|Thursday|周四
Friday|周五|Wednesday|周三
two|两个|three|三个
three|三个|four|四个
five|五个|six|六个
ten minutes|十分钟|fifteen minutes|十五分钟
""".strip().splitlines()
RULES = [
    (re.compile(r"(?<![\w’\x27])" + a + r"(?![\w’\x27])", re.IGNORECASE), b, c, d)
    for a, b, c, d in (line.split("|") for line in PAIRS)
]
BAD = re.compile(
    r"\b(fuck\w*|shit\w*|sexual\w*|porn\w*|intercourse|sex|bitch|cocaine|suicide|asshole)\b|性关系|性行为|色情|性爱|性交|性欲|自杀|吸毒|毒品|强奸|裸体|他妈的|嫖娼",
    re.IGNORECASE,
)
DETAILS = []
for line in """
project 项目 science_project 科学项目
party 派对 birthday_party 生日派对
shop 商店 gift_shop 礼品店
picture 图片 colorful_picture 彩色图片
photo 照片 family_photo 全家福
house 房子 old_house 老房子
room 房间 spare_room 备用房间
class 班级 music_class 音乐班
lesson 课 piano_lesson 钢琴课
bag 包 travel_bag 旅行包
box 盒子 wooden_box 木盒
door 门 side_door 侧门
desk 书桌 wooden_desk 木书桌
chair 椅子 blue_chair 蓝椅子
window 窗户 kitchen_window 厨房窗户
garden 花园 small_garden 小花园
street 街道 narrow_street 狭窄的街道
road 路 mountain_road 山路
team 球队 soccer_team 足球队
plan 计划 travel_plan 旅行计划
report 报告 research_report 研究报告
problem 问题 tricky_problem 棘手的问题
question 问题 tricky_question 棘手的问题
idea 主意 clever_idea 巧妙的主意
friend 朋友 close_friend 好朋友
friends 朋友们 close_friends 好朋友们
sister 姐姐 older_sister 大姐
brother 哥哥 older_brother 大哥
teacher 老师 art_teacher 美术老师
student 学生 exchange_student 交换生
boy 男孩 little_boy 小男孩
girl 女孩 little_girl 小女孩
family 家人 whole_family 全家人
letter 信 handwritten_letter 手写信
message 消息 voice_message 语音消息
call 电话 video_call 视频电话
phone 手机 new_phone 新手机
job 工作 part-time_job 兼职工作
work 工作 design_work 设计工作
office 办公室 main_office 主办公室
school 学校 local_school 当地学校
trip 旅行 camping_trip 露营旅行
train 火车 night_train 夜班火车
game 游戏 board_game 桌游
story 故事 adventure_story 冒险故事
movie 电影 animated_movie 动画电影
song 歌 folk_song 民歌
music 音乐 piano_music 钢琴曲
test 考试 math_test 数学考试
exam 考试 final_exam 期末考试
homework 作业 math_homework 数学作业
books 书 books_about_animals 关于动物的书
book 书 science_book 科学书
meeting 会议 team_meeting 团队会议
library 图书馆 school_library 学校图书馆
city 城市 coastal_city 沿海城市
town 小镇 seaside_town 海滨小镇
store 商店 toy_store 玩具店
market 市场 farmers’_market 农贸市场
table 桌子 round_table 圆桌
cake 蛋糕 lemon_cake 柠檬蛋糕
lunch 午餐 picnic_lunch 野餐午饭
game 比赛 basketball_game 篮球比赛
car 车 red_car 红色轿车
competition 比赛 singing_competition 歌唱比赛
""".strip().splitlines():
    a, b, c, d = line.split()
    DETAILS.append(
        (
            re.compile(
                r"\b(?:[Tt]he|[Mm]y|[Oo]ur|[Yy]our|[Hh]is|[Hh]er|[Tt]heir|[Tt]his|[Tt]hat) ("
                + a
                + r")(?=[.,!?;:]|$)"
            ),
            b,
            c.replace("_", " "),
            d,
        )
    )


def compose(en, zh, spans, tokens):
    if not en or not zh or banned(en + zh) or BAD.search(en + zh) or not spans:
        return
    if any(not 0 <= s["start"] < s["end"] <= len(en) for s in spans):
        return
    edits = []

    def add(a, b, text):
        if any(a < s["end"] and b > s["start"] for s in spans) or any(
            a < y and b > x for x, y, _ in edits
        ):
            return False
        edits.append((a, b, text))
        return True

    for pattern, old, new, translation in RULES:
        if zh.count(old) != 1:
            continue
        matches = list(pattern.finditer(en))
        if len(matches) != 1:
            continue
        m = matches[0]
        if m.start() == 0:
            new = new[:1].upper() + new[1:]
        if add(*m.span(), new):
            zh = zh.replace(old, translation, 1)
    for pron, cn, name, local in [
        ("She", "她", "Nora", "诺拉"),
        ("He", "他", "Owen", "欧文"),
        ("They", "他们", "Maya and Ben", "玛雅和本"),
    ]:
        if (
            en.startswith(pron + " ")
            and cn in zh
            and cn + "们" not in zh
            and ("其" + cn) not in zh
            and name not in en
            and add(0, len(pron), name)
        ):
            zh = zh.replace(cn, local, 1)
    # Change the participants or a concrete setting, coordinated across languages.
    for src, cn, new, local in [
        ("We", "我们", "My classmates and I", "我和同学们"),
        ("Our", "我们的", "Our class’s", "我们班的"),
        ("My", "我的", "My cousin’s", "我表姐的"),
    ]:
        if (
            en.startswith(src + " ")
            and zh.startswith(cn)
            and src != "My"
            and add(0, len(src), new)
        ):
            zh = local + zh[len(cn) :]
    if not edits:
        # Add a new detail to a count noun. Avoid altering identifiers and targets.
        for rule, cn, alt, translation in DETAILS:
            match = rule.search(en)
            if not match or zh.count(cn) != 1:
                continue
            if add(match.start(1), match.end(1), alt):
                zh = zh.replace(cn, translation, 1)
                break
    # Change viewpoint or speech act using the finite verb and its subject.
    if (
        not edits
        and tokens
        and not any(t[3] in ("neg", "conj", "ccomp", "advcl") for t in tokens)
    ):
        root = next((i for i, t in enumerate(tokens) if t[3] == "ROOT"), None)
        subjects = [
            t for t in tokens if t[4] == root and t[3] in ("nsubj", "nsubjpass")
        ]
        verbs = [
            t for t in tokens if t[4] == root and t[3] in ("aux", "auxpass", "ROOT")
        ]
        if (
            len(subjects) == 1
            and verbs
            and en.endswith(".")
            and zh.endswith("。")
            and not re.search(r'[,;:“”"]', en)
        ):
            at, verb, pos, _, _, lemma = verbs[0]
            if (
                subjects[0][0] < at
                and verb.isalpha()
                and at > 0
                and en[at - 1] == " "
                and not re.search(
                    "已经|也许|可能|总是|经常|偶尔|从未|没有|正在|一定|必须|从来|终于",
                    zh,
                )
            ):
                if (
                    en.startswith("I ")
                    and zh.startswith("我")
                    and pos in ("VBD", "VBP")
                    and lemma != "be"
                    and not re.search(r"\b(my|me|myself|mine)\b", en, re.IGNORECASE)
                    and zh.count("我") == 1
                ):
                    if add(0, 1, "Leo and I"):
                        zh = "利奥和" + zh
                elif (
                    pos in ("VBD", "VBP", "VBZ")
                    and len(verbs) == 1
                    and lemma != "be"
                    and re.fullmatch("[a-z]+", lemma)
                    and not re.search(
                        r"\b(always|never|often|sometimes|already|still|usually|once|really|just)\b",
                        en,
                        re.IGNORECASE,
                    )
                ):
                    # Turn a statement into a request for confirmation, retaining tense.
                    subj = en[:at].rstrip()
                    if (
                        tokens[0][2]
                        in ("NNP", "NNPS", "DT", "PRP", "PRP$", "NNS", "NN")
                        and tokens[0][3] not in ("mark", "prep", "advmod", "npadvmod")
                        and not any(s["start"] < at + len(verb) for s in spans)
                    ):
                        front = {"VBD": "Did", "VBZ": "Does", "VBP": "Do"}[pos]
                        if tokens[0][2] not in ("NNP", "NNPS") and tokens[0][1] != "I":
                            subj = subj[:1].lower() + subj[1:]
                        add(0, at + len(verb), front + " " + subj + " really " + lemma)
                        add(len(en) - 1, len(en), "?")
                        zh = "真的是" + zh[:-1] + "吗？"
    if not edits:
        for before, after, zh_before, zh_after in [
            ("Can you ", "Could you please ", "你能", "能请你"),
            ("Could you ", "Would you mind helping me to ", "你能", "你愿意帮我"),
            ("Do you ", "Do you ever ", "你会", "你有没有过这样的经历，你会"),
            ("Did you ", "Do you remember whether you did ", "你", "你还记不记得你"),
            ("Is it ", "Could it be ", "是不是", "会不会是"),
            ("Should we ", "Would it be better to ", "我们应该", "是不是最好"),
            ("What if ", "What would happen if ", "如果", "要是"),
            ("Please ", "Could you please ", "请", "能不能请"),
            ("I think ", "In my view, ", "我觉得", "在我看来，"),
            ("I want to ", "I would love to ", "我想", "我很想"),
            ("I need to ", "I have to ", "我需要", "我得"),
            ("I can ", "I know how to ", "我会", "我知道怎么"),
            ("I will ", "I plan to ", "我会", "我打算"),
            ("I have to ", "I need to ", "我得", "我需要"),
        ]:
            if before in ("Do you ", "Did you ", "Could you ", "Please "):
                continue
            if en.startswith(before) and zh_before in zh and add(0, len(before), after):
                zh = zh.replace(zh_before, zh_after, 1)
                break
    if not edits and tokens:
        root = next((i for i, t in enumerate(tokens) if t[3] == "ROOT"), None)
        subjects = [
            t for t in tokens if t[4] == root and t[3] in ("nsubj", "nsubjpass", "expl")
        ]
        verbs = [
            t for t in tokens if t[4] == root and t[3] in ("aux", "auxpass", "ROOT")
        ]
        if subjects and verbs and en.endswith(".") and not re.search('[“”";:]', en):
            at, verb, pos, _, _, lemma = verbs[0]
            # Shift to a tentative conclusion. Preserve the inflected target as-is.
            if (
                subjects[0][0] < at
                and pos in ("VBD", "VBP", "VBZ", "MD")
                and verb.isalpha()
                and not re.search(
                    r"\b(perhaps|maybe|probably|possibly|apparently|evidently|seems?|might|may)\b",
                    en,
                    re.IGNORECASE,
                )
            ):
                where = at + len(verb) if lemma == "be" or len(verbs) > 1 else at - 1
                if en[where : where + 1] == " " and add(where, where, " apparently"):
                    zh = "听起来，" + zh
        if not edits and en.endswith("?") and subjects and verbs:
            at, verb, pos, _, _, lemma = verbs[0]
            if (
                at == 0
                and verb.lower()
                in (
                    "can",
                    "could",
                    "did",
                    "does",
                    "do",
                    "is",
                    "has",
                    "have",
                    "are",
                    "will",
                    "would",
                    "was",
                    "were",
                )
                and subjects[0][2] == "PRP"
                and subjects[0][0] == len(verb) + 1
                and len(tokens) > 3
                and tokens[2][1].isalpha()
            ):
                where = subjects[0][0] + len(subjects[0][1])
                if "really" not in en and add(where, where, " really"):
                    zh = "你觉得，" + zh
        if (
            not edits
            and not subjects
            and root == 0
            and tokens[0][2] == "VB"
            and en.endswith((".", "!"))
            and not any(t[3] == "conj" for t in tokens)
        ):
            if add(0, 1, "Could you " + en[0].lower()):
                add(len(en) - 1, len(en), "?")
                zh = "可以请你" + zh.rstrip("。！") + "吗？"
    if not edits:
        return
    old = en
    for a, b, text in sorted(edits, reverse=True):
        en = en[:a] + text + en[b:]
    new_spans = []
    for s in spans:
        delta = sum(len(t) - (b - a) for a, b, t in edits if b <= s["start"])
        x, y = s["start"] + delta, s["end"] + delta
        if old[s["start"] : s["end"]] != en[x:y]:
            return
        new_spans.append({"start": x, "end": y})
    return len(edits), en, zh, new_spans


def complete(folder):
    db = sqlite3.connect(
        (folder / "study-reference.sqlite").as_uri() + "?mode=rw", uri=True
    )
    raw = sqlite3.connect(
        (folder / "phrases-v1.sqlite").as_uri() + "?mode=ro", uri=True
    )
    missing = {
        r[0]
        for r in db.execute(
            "select id from cards except select card_id from examples where method not in ('recall','indirect')"
        )
    }
    used = {
        normalized(e)
        for conn in (raw, db)
        for (e,) in conn.execute("select english from examples")
    }
    choices = {}
    syntax = dict(json.loads(line) for line in (folder / "syntax.jsonl").open())
    for exid, key, en, zh, spans, topic in raw.execute(
        "select e.example_id,c.sense_id,e.english,e.chinese,e.cloze_ranges,e.topic from examples e join cards c on c.id=e.card_id order by e.example_id"
    ):
        if key not in missing or banned(topic or ""):
            continue
        result = compose(en, zh, json.loads(spans), syntax[exid])
        if not result:
            continue
        score, en, zh, ranges = result
        if normalized(en) in used or banned(en + zh):
            continue
        choices.setdefault(key, []).append(
            (score, -len(en), en, zh, json.dumps(ranges), topic)
        )
    for key, options in choices.items():
        for _, _, en, zh, ranges, topic in sorted(
            options, key=lambda x: x[:2], reverse=True
        ):
            if normalized(en) in used:
                continue
            db.execute(
                "insert into examples values(?,-2,?,?,?,?,'context')",
                (key, en, zh, topic, ranges),
            )
            used.add(normalized(en))
            missing.remove(key)
            break
    print(len(choices), len(missing))
    lessons = folder / "originals.jsonl"
    if lessons.exists():
        for line in lessons.read_text(encoding="utf8").splitlines():
            key, marked, zh = json.loads(line)
            if key not in missing:
                continue
            matches = list(re.finditer(r"\[([^\]]+)\]", marked))
            en = marked.replace("[", "").replace("]", "")
            if normalized(en) in used or banned(en + zh) or not matches:
                raise ValueError(key)
            ranges = [
                {"start": m.start() - 2 * i, "end": m.end() - 2 * i - 2}
                for i, m in enumerate(matches)
            ]
            db.execute(
                "insert into examples values(?,-3,?,?,'daily',?,'original_lesson')",
                (key, en, zh, json.dumps(ranges)),
            )
            used.add(normalized(en))
            missing.remove(key)
    if missing:
        raise ValueError(f"{len(missing)} senses require authored examples")
    db.execute(
        "create table if not exists practice(card_id text primary key, prompt text not null, answers text not null, hint text not null)"
    )
    db.execute("delete from practice")
    for key, en, zh, spans in db.execute(
        "select card_id,english,chinese,cloze_ranges from examples where method not in ('recall','indirect') order by position,length(english),english"
    ):
        prompt, answers = exercise(en, json.loads(spans))
        db.execute(
            "insert or ignore into practice values(?,?,?,?)",
            (key, prompt, json.dumps(answers, ensure_ascii=False), zh),
        )
    n = db.execute("select count(*) from practice").fetchone()[0]
    if n != db.execute("select count(*) from cards").fetchone()[0]:
        raise ValueError("practice coverage")
    print("Practice:", n)
    db.commit()
    db.close()
    raw.close()


def exercise(en, ranges):
    blanks = []
    answers = []
    end = 0
    for span in ranges:
        start, stop = span["start"], span["end"]
        if not end <= start < stop <= len(en) or not en[start:stop].strip():
            raise ValueError("invalid span")
        blanks.extend([en[end:start], "____"])
        answers.append(en[start:stop])
        end = stop
    if not answers or "____" in en:
        raise ValueError("missing or ambiguous blanks")
    return "".join(blanks) + en[end:], answers


if __name__ == "__main__":
    complete(Path(sys.argv[1]))

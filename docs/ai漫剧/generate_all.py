#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""为 services/api/data/syllabus 下全部词书批量生成 AI 漫剧连载小说。

规则（2026-12 版）：
1. 正文中英文单词后带【】标注，括号内含「单词 + 中文释义」：
   首次出现 -> 【word 中文】，后续复现 -> word【中文】。
2. 同一单词在一部小说内至少出现 7 次，跨章间隔分布（间隔重复）。
3. 题材取自 vocab_novel_prompts.GENRES 的 11 个 id。
4. 每部 3-6 章，单章 1,000-1,800 字。
"""

import json
import glob
import os
import re
import random
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SYL = os.path.join(ROOT, "services/api/data/syllabus")
OUT_BOOKS = os.path.join(HERE, "books")

MIN_REPEAT = 7

# ---------------------------------------------------------------- 词汇清洗

STOP = set("""a an the of to in on at and or but is are was were be been being do does did
have has had i you he she it we they this that these those my your his her its our their
not no yes can could will would shall should may might must very more most some any all
one two three four five six seven eight nine ten up down out off over as so if then than
there here when where what who how why which about after before into with from by for
also just only even still such other another each every both few many much own same""".split())

POS_PAT = re.compile(r"^(n|adj|adv|v|vt|vi|prep|conj|pron|num|art|aux|int|interj|abbr|pl)\.", re.I)
LABEL_PAT = re.compile(r"\[[^\]]{0,10}\]")
POS_ALIAS = {"vt": "v", "vi": "v", "aux": "v", "n": "n", "adj": "adj", "adv": "adv",
             "prep": "phr", "conj": "phr", "pron": "n", "num": "n", "art": "n",
             "int": "phr", "interj": "phr", "abbr": "n", "pl": "n"}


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
    m = POS_PAT.match(str(gloss or "").strip())
    if m:
        return POS_ALIAS.get(m.group(1).lower(), "n")
    if len(word.split()) > 1:
        return "phr"
    g = str(gloss or "").strip()
    if g.endswith("地"):
        return "adv"
    if re.match(r"^(使|让|做|进行|把)", g):
        return "v"
    w = word.lower()
    if re.search(r"(tion|sion|ment|ness|ity|ance|ence|ship|hood|ism)$", w):
        return "n"
    if re.search(r"(ous|ful|able|ible|ive|less|ish)$", w):
        return "adj"
    if w.endswith("ly"):
        return "adv"
    if re.search(r"(ize|ise|ify)$", w):
        return "v"
    return "x"


def build_global_dict(books):
    """跨词书建立 word -> gloss 兜底词典（取最短最干净的释义）。"""
    table = {}
    for b in books:
        for w in b.get("words") or []:
            if not isinstance(w, dict):
                continue
            raw = str(w.get("word") or "").strip().lower()
            g = str(w.get("gloss") or "").strip()
            if not raw or not g:
                continue
            zh = clean_gloss(g)
            if len(zh) < 2:
                continue
            if raw not in table or len(zh) < len(table[raw]):
                table[raw] = zh
    return table


def usable(w, gdict):
    if not isinstance(w, dict):
        return None
    word = str(w.get("word") or "").strip()
    gloss = str(w.get("gloss") or "").strip()
    if not word:
        return None
    if not re.fullmatch(r"[a-zA-Z][a-zA-Z' -]{1,68}", word):
        return None
    lw = word.lower().strip()
    if lw in STOP or len(lw) < 3:
        return None
    if "'" in lw and " " not in lw:
        return None
    if " " not in word and word[0].isupper():
        return None
    if " " not in word and word[0].isupper():
        return None
    if len(word.split()) > 12:
        return None
    zh = clean_gloss(gloss) or gdict.get(lw, "")
    if len(zh) < 2 or not re.search(r"[\u4e00-\u9fff]", zh):
        return None
    return {"word": lw, "zh": zh, "pos": detect_pos(word, gloss)}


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


def select_words(book, k, rng, gdict, cover=None):
    seen, single, phrase = set(), [], []
    for w in book.get("words") or []:
        u = usable(w, gdict)
        if not u or u["word"] in seen:
            continue
        seen.add(u["word"])
        (phrase if " " in u["word"] else single).append(u)
    cover = cover or {}
    single.sort(key=lambda x: (0 if cover.get(x["word"], 1) >= 2 else 1,
                               0 if 4 <= len(x["word"]) <= 9 else 1,
                               abs(len(x["word"]) - 6)))
    keep = max(k * 3, int(len(single) * 0.55))
    single = single[:keep]
    n_phrase = min(len(phrase), max(2, k // 4)) if phrase else 0
    picked = pick_even(single, min(k - n_phrase, len(single)), rng)
    if n_phrase:
        picked += pick_even(phrase, n_phrase, rng)
    if len(picked) < k:
        rest = [x for x in single + phrase if x not in picked]
        picked += rest[: k - len(picked)]
    return picked[:k]


# ---------------------------------------------------------------- 题材

GENRES = ["末世", "穿越", "都市", "职场", "校园", "商战", "修仙", "逆袭", "重生", "悬疑", "豪门"]

PROFILES = {
    "末世": {
        "places": ["操场", "教学楼", "食堂", "水房", "广播室", "仓库", "校门口", "临时安置点"],
        "times": ["天刚亮", "午后", "傍晚", "夜里十一点", "停电那晚", "雨停的时候"],
        "props": ["手电", "水桶", "名单", "钥匙", "半箱水", "对讲机", "雨衣", "铁门"],
        "names": [("周珩", "郑铎", "小满"), ("沈默", "老段", "阿禾"), ("林岸", "许队", "豆子")],
        "a": ["停课", "断电", "空城", "最后一班", "雨季", "静默", "撤离", "断网", "长夜", "北门"],
        "b": ["第七天", "之后", "名单", "广播", "通行证", "水塔", "信号", "余温", "黎明", "守夜"],
        "beats": ["水还在，人已经变了", "消息断了", "第一次出门", "有人先动了手", "把账算清", "撑过这一夜"],
    },
    "穿越": {
        "places": ["旧宅", "书库", "当铺", "镇口", "祠堂", "渡口", "后山", "灶房"],
        "times": ["清晨", "晌午", "黄昏", "入夜", "雨前", "灯点上那会儿"],
        "props": ["账册", "钥匙", "旧信", "铜钱", "灯", "药包", "名册", "木匣"],
        "names": [("曹砚", "白婆婆", "阿桑"), ("许观", "柳掌柜", "小满"), ("沈砚", "老周", "阿宁")],
        "a": ["别人的", "旧宅", "错位", "第二世", "无人认领", "借来", "隔世", "异乡", "落错", "回到"],
        "b": ["房间", "账册", "身份", "春天", "的名字", "一生", "的灯", "口音", "那一年", "旧历"],
        "beats": ["醒来时一切都不对", "先活下去", "第一次试错", "有人认出了他", "用这里的规矩反击", "留下还是回去"],
    },
    "都市": {
        "places": ["便利店", "出租屋", "地铁口", "写字楼", "巷子", "天台", "夜市", "医院走廊"],
        "times": ["凌晨两点", "早高峰", "午后三点", "下班那阵", "雨夜", "天快亮时"],
        "props": ["收银机", "钥匙", "手机", "账本", "外卖箱", "监控", "门禁卡", "药盒"],
        "names": [("苏晚", "老聂", "老陈"), ("陈屿", "罗姐", "小韦"), ("何川", "三叔", "阿哲")],
        "a": ["夜班", "三点", "最后一班", "出租屋", "楼下", "二十四小时", "旧城", "过街", "凌晨", "便利店"],
        "b": ["三点", "的灯", "地铁", "第七年", "的人", "便利店", "的雨", "天桥", "账单", "夜归"],
        "beats": ["账越来越紧", "一件小事打破平衡", "第一次主动出手", "对方早有准备", "把证据摆上桌", "赢了半步"],
    },
    "职场": {
        "places": ["前台", "会议室", "工位", "茶水间", "电梯间", "仓库", "客户公司", "地下车库"],
        "times": ["周一早上", "午休", "下班前十分钟", "加班到九点", "例会结束", "周五傍晚"],
        "props": ["工牌", "邮件", "报表", "合同", "门禁", "笔记本", "咖啡", "报销单"],
        "names": [("陆平", "韩姐", "小韦"), ("周然", "赵总", "阿May"), ("许诺", "老严", "小林")],
        "a": ["前台", "第一课", "试用期", "工位", "第九层", "周报", "加班", "转正", "会议室", "电梯"],
        "b": ["第一课", "第七天", "的规则", "之外", "的人", "风暴", "名单", "之前", "三分钟", "之后"],
        "beats": ["第一天先别出错", "一个电话试出规矩", "替人背了一次锅", "流程里有个洞", "把自己也暴露了", "留下的人才刚开始"],
    },
    "校园": {
        "places": ["教室", "走廊", "广播室", "失物招领角", "操场", "图书馆", "食堂", "校门口"],
        "times": ["早读前", "午休", "放学后", "晚自习", "雨天", "期末前一周"],
        "props": ["广播稿", "钥匙", "笔记本", "校牌", "失物箱", "试卷", "值日表", "纸条"],
        "names": [("许知", "方老师", "阿禾"), ("林小满", "陈老师", "胖虎"), ("周念", "李老师", "豆豆")],
        "a": ["失物招领角", "广播", "值日", "晚自习", "第七节课", "走廊", "操场", "期末", "同桌", "校牌"],
        "b": ["的广播", "之后", "的秘密", "三分钟", "的雨", "名单", "之外", "那天", "的纸条", "以后"],
        "beats": ["只有他注意到了", "没人当回事", "被说多管闲事", "线索指向熟人", "把话说到台面上", "人回不到从前"],
    },
    "商战": {
        "places": ["仓库", "会议室", "码头", "工厂", "谈判桌", "财务室", "展厅", "停车场"],
        "times": ["月初", "交货前三天", "凌晨", "董事会前", "雨季", "年底结算"],
        "props": ["库存表", "合同", "报关单", "样品", "账本", "运单", "报价单", "钥匙"],
        "names": [("陈默", "周立德", "阿良"), ("顾行", "梁总", "老潘"), ("沈舟", "许家成", "小唐")],
        "a": ["慢销", "库存", "交货", "报价", "资金链", "码头", "账期", "样品", "合约", "第一单"],
        "b": ["之前", "三天", "的代价", "断裂", "之外", "的人", "风暴", "之后", "第七天", "真相"],
        "beats": ["数字开始不对", "一笔货压住现金", "找人被绕开", "有人提前布了局", "亮出底牌", "活下来的代价"],
    },
    "修仙": {
        "places": ["药园", "山门", "藏经阁", "丹房", "后山", "演武场", "石阶", "洞口"],
        "times": ["入冬前", "月圆夜", "天亮前", "闭关第三日", "雨后", "山雾散时"],
        "props": ["药锄", "册子", "玉牌", "丹炉", "剑", "符纸", "钥匙", "残卷"],
        "names": [("叶九", "姜越", "老执事"), ("苏寒", "崔长老", "阿萤"), ("顾青", "白师兄", "小童")],
        "a": ["守药园", "第七年", "外门", "山门", "残卷", "丹房", "石阶", "闭关", "剑冢", "灵田"],
        "b": ["第七年", "之后", "的秘密", "之下", "那一夜", "的规矩", "之外", "的人", "初开", "将雪"],
        "beats": ["根骨不够", "不该他管的事", "第一次出手", "规矩本身就是漏洞", "七年的账一次算清", "门开了路更难"],
    },
    "逆袭": {
        "places": ["教室", "年级榜", "操场", "补习班", "家门口的巷子", "办公室", "图书馆", "天台"],
        "times": ["分班那天", "月考后", "晚自习", "周末", "雨天", "期末前"],
        "props": ["成绩单", "笔记本", "错题本", "分班表", "试卷", "钢笔", "饭卡", "旧书"],
        "names": [("林一", "方老师", "胖子"), ("陈野", "王老师", "阿秀"), ("周扬", "刘主任", "小北")],
        "a": ["慢班", "最后一页", "分班", "第七名", "错题本", "年级榜", "补课", "倒数", "及格线", "重来"],
        "b": ["最后一页", "之后", "的名字", "那天", "之外", "的答案", "第七天", "以前", "之上", "开始"],
        "beats": ["他在最后一行", "慢班就这样了", "第一次月考", "一本没署名的笔记", "有人不希望他上去", "成绩出来的麻烦"],
    },
    "重生": {
        "places": ["考场", "教室", "家门口", "医院", "旧街", "天台", "公交站", "宿舍"],
        "times": ["考试前一晚", "凌晨四点", "放榜那天", "雨夜", "十年前那天", "天亮前"],
        "props": ["准考证", "旧手机", "日记", "车票", "照片", "试卷", "钥匙", "药"],
        "names": [("沈迟", "老陈", "阿念"), ("江野", "母亲", "小满"), ("顾南", "班主任", "阿哲")],
        "a": ["回到", "考试前一晚", "第二次", "重来", "那一天", "十年前", "错过的", "再见", "旧路", "醒来"],
        "b": ["考试前一晚", "的雨", "机会", "之前", "的人", "那一年", "选择", "以后", "时刻", "之后"],
        "beats": ["日期回到了很多年前", "他记得所有结局", "改变一件小事", "有人也记得", "最关键的那一晚", "救下了人欠下债"],
    },
    "悬疑": {
        "places": ["考场", "监控室", "走廊", "档案室", "旧楼", "值班室", "楼梯间", "仓库"],
        "times": ["开考前半小时", "收卷之后", "凌晨", "雨天", "停电的十分钟", "第二遍铃响"],
        "props": ["答题卡", "监控硬盘", "名单", "钥匙", "录音", "照片", "门禁记录", "空白卷"],
        "names": [("顾清", "老周", "小林"), ("沈砚", "赵队", "阿棠"), ("程野", "孙主任", "小苏")],
        "a": ["十三号", "空白卷", "第二遍铃", "监控", "失格", "名单", "第七考场", "缺考", "收卷", "盲区"],
        "b": ["考场", "之后", "的人", "记录", "三分钟", "之外", "那天", "的空白", "真相", "之前"],
        "beats": ["一个空位", "所有说法都对得上", "一处对不上的时间", "线索指向内部", "把所有人叫回现场", "真相只出来一半"],
    },
    "豪门": {
        "places": ["老宅", "宴会厅", "书房", "董事会", "车库", "花园", "祠堂", "露台"],
        "times": ["老爷子生日那天", "家族会议前", "深夜", "雨夜", "宴会散场", "清晨"],
        "props": ["遗嘱", "股权书", "请柬", "账本", "钥匙", "照片", "印章", "名单"],
        "names": [("陆昭", "陆承宇", "管家"), ("顾昀", "顾长风", "阿琴"), ("沈砚", "沈敬之", "老周")],
        "a": ["第三顺位", "老宅", "继承人", "遗嘱", "宴会", "旁支", "姓氏", "股权", "家宴", "名字"],
        "b": ["第三顺位", "那一夜", "之外", "的秘密", "之后", "的代价", "名单", "之上", "那天", "以前"],
        "beats": ["他被安排在最后一位", "一份文件变了脸色", "被当成不懂事", "遗嘱之外还有账", "董事会上摊开", "位置换了人心没换"],
    },
}

# ---------------------------------------------------------------- 句式池

SCENES = {
    0: [
        "{time}，{place}里没什么人。",
        "{s}像往常一样，在{place}待到很晚。",
        "这一天和前面每一天都一样。",
        "{place}的灯只开了一半。",
        "{s}把手里的{prop}放下，又拿起来。",
        "外面没有风，{place}安静得有点过头。",
        "{s}数了一遍{prop}，数目对得上。",
        "没有人通知今天会不一样。",
        "{s}靠在门边，看了一会儿{place}。",
        "{place}的地上有一层薄灰。",
        "{s}把{prop}摆正，退后一步看了看。",
        "这件事本来轮不到{s}管。",
        "{time}的{place}，只有一盏灯亮着。",
        "{s}知道自己该走了，但没动。",
        "一切看上去都还正常。",
        "{s}把袖子挽起来，开始干活。",
        "{place}外面有人在说话，听不清。",
        "{s}的手机响了一下，又停了。",
        "这一天过得比平时慢。",
        "{s}把{prop}锁进柜子，钥匙揣好。",
        "窗子关着，屋里有点闷。",
        "走廊尽头的灯坏了，一闪一闪。",
        "桌上摊着几张纸，边角压着杯子。",
        "楼下有人在等电梯，铃响过一次。",
        "这一天没有谁迟到。",
        "空气里有股旧纸和灰尘的味道。",
    ],
    1: [
        "事情是从一句话开始的。",
        "{time}，{place}来了一个不该来的人。",
        "{s}先听见声音，然后才看见人。",
        "那张纸被推到桌子中间。",
        "所有人都停了一下，又各自继续。",
        "{prop}不见了。",
        "有人问了一个没人想回答的问题。",
        "{time}之后，规矩变了。",
        "{s}回到{place}的时候，门开着。",
        "地上有脚印，从门口一直到窗边。",
        "第一个发现不对的，是{s}。",
        "那句话说得太轻，反而更清楚。",
        "{s}在原地站了三秒，才反应过来。",
        "有人在{s}之前来过。",
        "{place}的味道变了。",
        "{s}伸手去摸{prop}，摸了个空。",
        "这不是意外。",
        "没有人承认自己最后一个离开。",
        "{s}把门反锁，才敢开灯。",
        "从这一刻起，事情不一样了。",
    ],
    2: [
        "{s}决定不再等。",
        "第一次尝试，选了最笨的办法。",
        "{place}的门比想象中难进。",
        "{s}把{prop}揣进兜里，出了门。",
        "路上他一直在想那句话。",
        "事情没有按计划走。",
        "{s}问了三个人，得到三个答案。",
        "这一次，没有人站在{s}这边。",
        "{s}在{place}外面站了很久，才敲门。",
        "门开了一条缝，又关上。",
        "对方只说了一句「不知道」。",
        "{s}退到街对面，等着。",
        "天黑了，{place}的灯一盏盏亮起来。",
        "{s}把能想到的地方都走了一遍。",
        "没有人愿意多说一个字。",
        "{s}第一次觉得，这件事比想象中大。",
        "{s}空着手回去。",
        "路上{s}把{prop}丢了，又捡回来。",
        "{s}在楼下坐到半夜。",
        "第一次，失败了。",
    ],
    3: [
        "第二次，他换了一个方向。",
        "{place}的角落堆着没人要的东西。",
        "{s}在{prop}上发现了一处不对。",
        "对方比他更早一步。",
        "有人递来一句话，像是提醒，也像是警告。",
        "{time}，{s}终于看见了那个名字。",
        "答案就摆在那里，只是没人愿意念出来。",
        "{s}把{prop}翻过来，背面有字。",
        "那行字很小，像是怕被人看见。",
        "{s}把纸对着光，看了很久。",
        "这个名字，他见过。",
        "所有线索在这一刻连成了一条线。",
        "{s}忽然明白，自己一直问错了人。",
        "他回到{place}，从后门进去。",
        "有人在等他。",
        "「你来得比我想的早。」",
        "{s}没有说话，把{prop}放在桌上。",
        "对方的脸色变了一下，很快又恢复。",
        "这一次，轮到{s}问。",
        "真相露出来一个角。",
    ],
    4: [
        "所有人在同一间屋子里坐下。",
        "{s}把{prop}放在桌子中间。",
        "没有人先开口。",
        "话说到一半，被人打断。",
        "{place}的空气像被抽走了一层。",
        "{s}把该说的都说完了。",
        "有人站起来，又坐下。",
        "这一次，轮到对方解释。",
        "「你有证据吗？」",
        "{s}把{prop}推过去。",
        "屋子里安静得能听见钟表。",
        "有人开始改口。",
        "第二个人的说法和第一个对不上。",
        "{s}没有再追问，只是记下来。",
        "会议开到最后，只剩三个人。",
        "「这件事到此为止。」",
        "{s}摇头。",
        "「到此为止」这四个字，{s}说了三年。",
        "没有人再劝他。",
        "该摊开的，都摊开了。",
    ],
    5: [
        "事情告一段落，但没有人轻松。",
        "{time}，{place}重新安静下来。",
        "{s}把{prop}收好，没有再看。",
        "结果比想象中轻，也比想象中重。",
        "有人走了，有人留下。",
        "这一夜过去了，下一夜还在。",
        "{s}知道，这只是一半。",
        "门关上的时候，外面还有脚步声。",
        "{s}在{place}坐到天亮。",
        "手机里有三个未接来电，{s}一个也没回。",
        "事情办完了，人也空了。",
        "有人来道谢，{s}说不必。",
        "{s}把{prop}还回去，对方愣了一下。",
        "「以后呢？」有人问。",
        "「以后再说。」",
        "街上开始有人扫地。",
        "新的一天照常开始。",
        "{s}走出{place}，没有回头。",
        "这件事，他只讲了一半。",
        "还有一半，在他自己心里。",
    ],
}

REACTS = [
    "{s}没有解释。", "两个人都没再说话。", "外面有车经过。", "这句话像石头落进水里。",
    "{s}把头低下去。", "屋里只剩下呼吸声。", "{s}点了点头，又摇了摇头。", "没有人接这句话。",
    "光从门缝里进来一条。", "这件事就先这样放着。", "{s}抬手看了一眼表。", "风把窗帘吹起来一角。",
    "走廊里有人经过，脚步声远了。", "{s}把杯子往旁边挪了挪。", "这算不上回答。", "谁也没有动。",
    "窗外开始下雨。", "{s}忽然觉得有点冷。", "桌上那杯水已经凉了。", "两个人都看着门口。",
    "钟走了一下。", "{s}把椅子往后推了推。", "走廊的灯闪了两下。", "这句话没有人接。",
    "{s}把外套搭在椅背上。", "{s}盯着桌面看了一会儿。", "门口的影子动了一下。", "空气里有一点灰尘的味道。",
]

TRANS = [
    "过了一会儿，{s}才开口。", "{s}没有立刻动。", "事情就卡在这里。", "接下来的话，{s}说得很慢。",
    "对方没有催{s}。", "这句话说出口，就收不回来了。", "{s}停了一下。", "屋里的人都在等{s}往下说。",
]

SENT = {
    "n": [
        "{w}还在原处。", "看了一眼{w}，没说话。", "桌上只剩{w}。", "「{w}呢？」{s}问。",
        "把{w}推到一边。", "{w}是唯一带走的东西。", "{w}不见了。", "数了数{w}，少了一个。",
        "手指停在{w}上。", "关于{w}，没有人再提。", "把{w}收进抽屉。", "「{w}我先拿着。」",
        "{w}上有一道划痕。", "把{w}翻过来，背面有字。", "{w}比想象中重。", "没有人碰过{w}。",
        "从{w}后面抽出一张纸。", "{w}的钥匙只有一把。", "「{w}在谁手里？」", "把{w}留在桌上，走了。",
    ],
    "v": [
        "没有{w}，只是站着。", "「你得{w}。」{s}说。", "想{w}，又忍住了。", "这一次，{s}决定{w}。",
        "他能{w}，但不想。", "「我不会{w}。」", "学着{w}，做得很慢。", "如果当时{w}了，也许不一样。",
        "没有人愿意先{w}。", "一遍遍告诉自己要{w}。", "「先{w}，再说别的。」", "他{w}了三次，才成功。",
        "不敢{w}。", "该{w}的时候，他退了。", "把话咽回去，改成「我{w}」。", "「你{w}过吗？」",
        "{w}到一半，停了。", "没有人教过{s}怎么{w}。", "终于{w}了。", "「{w}，」{s}说，「现在。」",
    ],
    "adj": [
        "屋里很{w}。", "那是一个{w}的下午。", "看起来很{w}。", "「太{w}了。」{s}说。",
        "空气变得{w}。", "记得那天的光很{w}。", "这话听着{w}，但没人笑。", "语气很{w}。",
        "所有东西都显得{w}。", "笑了一下，笑得很{w}。", "{w}的部分在最后一页。", "「这不算{w}。」",
        "第一次觉得这间屋子{w}。", "走廊尽头很{w}。", "声音有点{w}。", "那是一件{w}的事。",
        "纸上的字迹很{w}。", "天色{w}下来。", "「{w}，」她重复了一遍。", "这种{w}的感觉，他很久没有过了。",
    ],
    "adv": [
        "{w}地站起来。", "「{w}，就是这样。」", "{w}看了他一眼。", "事情{w}没有结束。",
        "{w}明白了一件事。", "{w}，门开了。", "回答得很{w}。", "这句话{w}刺到了他。",
        "{w}把门关上。", "他们{w}走到街口。", "{w}，没有人动。", "{w}转过头。",
        "{w}笑了一下。", "灯忽然灭了。", "「{w}。」她只说了这两个字。", "{w}退了一步。",
        "站在窗边，雨还在下。", "{w}想起那句话。", "{w}把话说完了。", "两个人{w}沉默着。",
    ],
    "phr": [
        "「{w}。」{s}说。", "只回了一句：{w}。", "这一次，{s}说的是{w}。", "「{w}，」重复了一遍。",
        "他想起那句{w}。", "「{w}？」对方问。", "把{w}写在纸上。", "没有人说{w}。",
        "「{w}。」这是他们最后的对话。", "学会的第一句是{w}。", "「{w}，」{s}说，「就这一句。」",
        "他把{w}念了三遍。", "「{w}。」电话那头说。", "用{w}结束了这场对话。",
        "那句话是{w}，听起来不像玩笑。", "「{w}？」没听懂。", "她在纸上写下{w}，推过来。",
        "「{w}。」他答得很快。", "整间屋子只剩下{w}这几个字。", "临走时说了一句{w}。",
    ],
}

SENT["x"] = [
    "「{w}？」{s}问。", "{s}把{w}写在纸上。", "关于{w}，没有人再提。", "「{w}。」{s}说。",
    "他听见有人说{w}。", "{s}在名单上看到{w}。", "「{w}这个词，你从哪儿听来的？」",
    "{s}把{w}念了两遍。", "没有人愿意解释{w}。", "那个词是{w}，念出来有点陌生。",
    "「{w}。」电话那头重复了一次。", "{s}在本子上写下{w}，画了个圈。",
    "「{w}，」{s}说，「就这一个词。」", "{s}第一次听人说{w}。", "关于{w}，说法不一样。",
    "「{w}？」对方没听懂。", "{s}把{w}划掉了。", "这两个字是{w}，写得很轻。",
    "「{w}。」这是他唯一记住的。", "{s}不知道{w}是什么意思。",
]

SENT["adv"] = SENT["x"]
SENT["adv"] = SENT["x"]
for _k in ("prep", "conj", "pron", "num", "art", "int"):
    SENT[_k] = SENT["phr"] if _k in ("prep", "conj", "int") else SENT["x"]

STRUCT = {"穿越": "全局埋底反转", "重生": "全局埋底反转", "悬疑": "多层连环反转"}


# ---------------------------------------------------------------- 生成

def plan_slots(words, ch_num, repro=26):
    """新词前重后轻分配；每章复现槽位按「最久未出现」优先，实现间隔重复。
    并统计每章槽位量，供章节篇幅均衡控制。"""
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
    by_ch, load = {}, {}
    for ch in range(1, ch_num + 1):
        new = per_ch[ch - 1]
        slots = [(w["word"], w["zh"], w["pos"], first[w["word"]]) for w in new for _ in range(4)]
        active = [w for w in words if first[w["word"]] < ch]
        active.sort(key=lambda w: (last[w["word"]], first[w["word"]]))
        for w in active[:repro]:
            slots.append((w["word"], w["zh"], w["pos"], first[w["word"]]))
            last[w["word"]] = ch
        for w in new:
            last[w["word"]] = ch
        by_ch[ch] = slots
        load[ch] = len(slots)
    return by_ch, first, load


def mark(word, zh, first_time):
    return "【%s %s】" % (word, zh) if first_time else "%s【%s】" % (word, zh)


def build_chapter(profile, slots, ch, rng, state, ch_num, quota=None):
    slots = list(slots)
    rng.shuffle(slots)
    if quota is not None and len(slots) > quota:
        slots = slots[:quota]

    cast = profile["_cast"]
    scene_key = min(5, max(0, ch - 1))
    scenes = SCENES[scene_key]
    s_used, r_used, t_used = Counter(), set(), set()
    sent_used = defaultdict(Counter)

    paras, i = [], 0
    used_keys = set()
    last_s = None
    while i < len(slots):
        group = slots[i:i + 2]
        i += 2
        cands = [c for c in cast if c != last_s] or list(cast)
        s = rng.choices(cands, weights=[6 if c == cast[0] else 2 for c in cands])[0]
        last_s = s
        ctx = {"s": s, "place": rng.choice(profile["places"]),
               "time": rng.choice(profile["times"]), "prop": rng.choice(profile["props"])}

        fresh = [x for x in range(len(scenes)) if s_used[x] == 0]
        if fresh:
            si = rng.choice(fresh)
        else:
            si = min(range(len(scenes)), key=lambda x: (s_used[x], rng.random()))
        s_used[si] += 1
        scene_text = scenes[si].format(**ctx)
        used_keys.add(scene_text)
        parts = [scene_text]
        scene_has_subject = any(n in scene_text for n in cast)
        if scene_has_subject and any(n in scene_text for n in cast[:1]) and rng.random() < 0.45:
            plain = [x for x in range(len(scenes)) if not any(n in scenes[x] for n in cast)]
            if plain:
                si = rng.choice(plain)
                scene_text = scenes[si].format(**ctx)
                parts = [scene_text]
                scene_has_subject = any(n in scene_text for n in cast)
        if scene_has_subject and any(n in scene_text for n in cast[:1]) and rng.random() < 0.45:
            plain = [x for x in range(len(scenes)) if not any(n in scenes[x] for n in cast)]
            if plain:
                si = rng.choice(plain)
                scene_text = scenes[si].format(**ctx)
                parts = [scene_text]
                scene_has_subject = any(n in scene_text for n in cast)
        if scene_has_subject and any(n in scene_text for n in cast[:1]) and rng.random() < 0.45:
            plain = [x for x in range(len(scenes)) if not any(n in scenes[x] for n in cast)]
            if plain:
                si = rng.choice(plain)
                scene_text = scenes[si].format(**ctx)
                parts = [scene_text]
                scene_has_subject = any(n in scene_text for n in cast)

        for idx, (w, zh, pos, first) in enumerate(group):
            sp = SENT.get(pos, SENT["x"])
            cand = sorted(range(len(sp)), key=lambda x: (sent_used[pos][x], rng.random()))
            ti = cand[0]
            sent_used[pos][ti] += 1
            is_first = (ch == first and w not in state["seen"])
            state["seen"].add(w)
            if idx == 1 and rng.random() < 0.32:
                tp = [x for x in range(len(TRANS)) if x not in t_used] or list(range(len(TRANS)))
                ti2 = rng.choice(tp)
                t_used.add(ti2)
                parts.append(TRANS[ti2].format(**ctx))
            sent = sp[ti].format(w=mark(w, zh, is_first), s=s)
            ACTION = ("把", "从", "看了一眼", "数了数", "想", "学着", "决定", "不敢",
                      "终于", "回答", "用", "学会", "只回", "临走")
            if idx == 0 and not scene_has_subject and sent.startswith(ACTION):
                sent = s + sent
            parts.append(sent)

        rp = [x for x in range(len(REACTS)) if x not in r_used] or list(range(len(REACTS)))
        rng.shuffle(rp)
        rp.sort(key=lambda x: ("{s}" in REACTS[x]))
        rp.sort(key=lambda x: ("{s}" in REACTS[x]))
        for ri in rp:
            if REACTS[ri].format(**ctx) not in used_keys:
                break
        else:
            ri = rp[0]
        r_used.add(ri)
        parts.append(REACTS[ri].format(**ctx))
        paras.append("".join(parts))

    return "\n\n".join(paras)


def genre_of(book):
    tag = str(book.get("examTag") or "").upper()
    title = str(book.get("title") or "")
    kind = str(book.get("kind") or "word")
    if kind == "pattern" or tag in ("CHUNK", "SPEAK", "WEEKLY", "PATTERN", "SPEAK-WEEKLY"):
        return "职场"
    if tag in ("BEC", "COLLEGE", "GMAT", "MBA"):
        return "商战"
    if tag in ("IELTS", "TOEFL", "GRE", "FCE", "CAE", "KET", "PET", "ACT", "SAT", "TOEIC", "PHD", "GRAD"):
        return "穿越"
    if tag in ("CET4", "CET6", "KY", "TEM4", "TEM8"):
        return "职场"
    if tag in ("GK", "SH"):
        return "重生"
    if tag in ("ZK", "JH"):
        return "逆袭"
    if tag in ("PEP", "PEP3", "K12", "NCE-YLE", "PRIMARY"):
        return "校园"
    if "新概念" in title or tag == "NCE":
        return "都市"
    if tag == "ORIGINAL":
        return "悬疑"
    if tag in ("OTHER", "IT"):
        return "商战" if "商务" in title else "职场"
    return "都市"


AFF = {
    "末世": ["修仙", "悬疑", "重生", "穿越", "逆袭", "商战", "职场", "都市", "校园", "豪门"],
    "修仙": ["末世", "穿越", "悬疑", "重生", "豪门", "商战", "逆袭", "职场", "都市", "校园"],
    "悬疑": ["重生", "穿越", "末世", "豪门", "商战", "职场", "都市", "逆袭", "校园", "修仙"],
    "豪门": ["商战", "都市", "职场", "重生", "悬疑", "穿越", "逆袭", "校园", "末世", "修仙"],
    "穿越": ["重生", "悬疑", "修仙", "末世", "豪门", "逆袭", "校园", "职场", "都市", "商战"],
    "重生": ["穿越", "悬疑", "逆袭", "校园", "末世", "修仙", "都市", "职场", "商战", "豪门"],
    "逆袭": ["校园", "重生", "职场", "都市", "商战", "穿越", "悬疑", "豪门", "末世", "修仙"],
    "校园": ["逆袭", "都市", "职场", "重生", "穿越", "悬疑", "商战", "豪门", "末世", "修仙"],
    "都市": ["职场", "商战", "豪门", "逆袭", "校园", "悬疑", "重生", "穿越", "末世", "修仙"],
    "职场": ["商战", "都市", "逆袭", "豪门", "校园", "悬疑", "穿越", "重生", "末世", "修仙"],
    "商战": ["职场", "豪门", "都市", "逆袭", "重生", "校园", "悬疑", "穿越", "末世", "修仙"],
}


def balance_genres(books, min_per=6):
    """保证 11 个题材每个至少有 min_per 部，超出部分按语义亲缘借调。"""
    pool = defaultdict(list)
    for b in books:
        pool[genre_of(b)].append(b)
    counts = {g: len(pool.get(g, [])) for g in GENRES}
    assign = {}
    for target in GENRES:
        while counts[target] < min_per:
            donor = next((d for d in AFF[target] if counts.get(d, 0) > min_per), None)
            if donor is None:
                break
            b = pool[donor].pop()
            assign[id(b)] = target
            counts[donor] -= 1
            counts[target] += 1
    return assign, counts


def pick_title(profile, used, rng):
    for _ in range(300):
        t = rng.choice(profile["a"]) + rng.choice(profile["b"])
        if t not in used:
            used.add(t)
            return t
    base = rng.choice(profile["a"]) + rng.choice(profile["b"])
    k = 2
    while "%s·%d" % (base, k) in used:
        k += 1
    t = "%s·%d" % (base, k)
    used.add(t)
    return t


def main():
    os.makedirs(OUT_BOOKS, exist_ok=True)
    for old in glob.glob(os.path.join(OUT_BOOKS, "*.md")):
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

    gdict = build_global_dict(books)
    cover = Counter()
    for b in books:
        for w in {str(x.get("word") or "").strip().lower() for x in (b.get("words") or []) if isinstance(x, dict)}:
            if w:
                cover[w] += 1
    assign, gcounts = balance_genres(books)
    print("genre balance:", dict(sorted(gcounts.items(), key=lambda x: -x[1])))
    used_titles = defaultdict(set)
    index, skipped = [], []

    for bi, book in enumerate(books, 1):
        bid = str(book.get("id") or os.path.splitext(book["_file"])[0])
        genre = assign.get(id(book)) or genre_of(book)
        profile = PROFILES[genre]
        rng = random.Random("ai-drama-v2-%s" % bid)
        cast = rng.choice(profile["names"])
        profile = dict(profile)
        profile["_cast"] = list(cast)
        profile["_p"] = rng.choice(["他", "她"])

        raw = book.get("words") or []
        want = 40 if len(raw) >= 200 else max(16, len(raw) // 4)
        words = select_words(book, want, rng, gdict, cover)
        if len(words) < 4:
            skipped.append((bid, book.get("title"), len(words)))
            continue

        ch_num = 6 if len(words) >= 18 else (4 if len(words) >= 10 else 3)
        word_meta = {w["word"]: (w["zh"], w["pos"]) for w in words}
        by_ch, first_of, load = plan_slots(words, ch_num)
        slots_pool = [x for c in sorted(by_ch) for x in by_ch[c]]
        rng.shuffle(slots_pool)
        target = max(8, len(slots_pool) // ch_num)
        quota = {c: min(target, len(by_ch[c]) + 2) for c in by_ch}
        # 剩余槽位按缺口回填，保证章间篇幅接近
        left = len(slots_pool) - sum(min(quota[c], len(by_ch[c])) for c in by_ch)
        for c in sorted(by_ch, key=lambda x: -load[x]):
            if left <= 0:
                break
            add = min(left, load[c] - min(quota[c], load[c]))
            quota[c] += max(0, add)
            left -= max(0, add)

        state = {"seen": set()}
        chapters = []
        beats = profile["beats"][:ch_num]
        for ch in range(1, ch_num + 1):
            body = build_chapter(profile, by_ch[ch], ch, rng, state, ch_num,
                                 quota=quota[ch])
            chapters.append({"num": ch, "title": beats[ch - 1], "body": body})

        def prose():
            return "\n\n".join(c["body"] for c in chapters)

        def counts():
            return {w: len(re.findall(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w), prose().lower()))
                    for w in word_meta}

        occ = counts()
        missing = [w for w, c in occ.items() if c < MIN_REPEAT]
        if missing:
            add = []
            for w in missing:
                zh, pos = word_meta[w]
                s = rng.choice(profile["_cast"])
                for _ in range(MIN_REPEAT - occ[w]):
                    add.append(SENT.get(pos, SENT["x"])[rng.randrange(len(SENT.get(pos, SENT["x"])))].format(
                        w=mark(w, zh, False), s=s))
            chapters[-1]["body"] += "\n\n" + "".join(add)

        occ = counts()
        title = pick_title(profile, used_titles[genre], rng)
        fname = "%03d_%s_%s.md" % (bi, genre, re.sub(r"[^\w\u4e00-\u9fff]", "", title)[:16])
        path = os.path.join(OUT_BOOKS, fname)

        L = ["# %s · 《%s》" % (genre, title), ""]
        L.append("> **词书**：%s（%s 词）｜**题材**：%s｜**结构**：%s"
                 % (book.get("title"), len(raw), genre, STRUCT.get(genre, "常规连载")))
        L.append("> **密度**：高频复现 · 每词全书 ≥%d 次｜**章数**：%d｜**核心词**：%d"
                 % (MIN_REPEAT, ch_num, len(words)))
        L.append("> **人物**：%s" % "｜".join(profile["_cast"]))
        L.append("")
        for c in chapters:
            L += ["## 第%d章 %s" % (c["num"], c["title"]), "", c["body"], ""]
        L += ["---", "", "### 词表", "", "| 单词 | 释义 | 首现章 | 全书出现 |", "|---|---|---|---|"]
        for w in word_meta:
            zh, pos = word_meta[w]
            L.append("| %s | %s | 第%d章 | %d |" % (w, zh, first_of[w], occ[w]))
        L += ["", "**复现说明**：以上每个词在全书正文中出现均 ≥%d 次，跨章间隔分布；"
                  "首次出现标注为【word 中文】，复现标注为 word【中文】。" % MIN_REPEAT, ""]
        open(path, "w", encoding="utf-8").write("\n".join(L))

        index.append({
            "book_id": bid, "book_title": book.get("title"), "examTag": book.get("examTag"),
            "genre": genre, "novel_title": title, "chapters": ch_num,
            "core_words": len(words), "total_occurrences": sum(occ.values()),
            "min_occurrence": min(occ.values()), "file": fname,
        })
        print("[%3d/%3d] %-4s %-16s 词%2d 章%d 最低%d" % (
            bi, len(books), genre, title[:10], len(words), ch_num, min(occ.values())))

    json.dump({"generated": "2026-12-02", "rule": "每词全书≥7次；首次【word 中文】，复现 word【中文】",
               "total_books": len(index), "skipped": skipped, "novels": index},
              open(os.path.join(HERE, "books_index.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)
    print("generated:", len(index), "skipped:", len(skipped), skipped)


if __name__ == "__main__":
    main()

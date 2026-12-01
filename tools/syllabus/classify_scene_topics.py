#!/usr/bin/env python3
"""Backfill VocabScene `topic` on first-party syllabus books.

Scene UI used sparse keyword heuristics → ~90% of 高考核心 fell into「其他常用」.
This script:

1. Maps Word Atlas topics → VocabScene ids when lemma overlaps.
2. Applies lemma seeds + CN/EN gloss cues for the rest.
3. Writes `topic` onto each word (idempotent).

Usage:
  python3 tools/syllabus/classify_scene_topics.py
  python3 tools/syllabus/classify_scene_topics.py --books gaokao_core,cet4_core
"""

from __future__ import annotations

import argparse
import json
import re
from collections import Counter
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SYLLABUS = REPO / "services" / "api" / "data" / "syllabus"
ATLAS_PATH = SYLLABUS / "word_atlas.json"

SCENE_ORDER = (
    "school",
    "travel",
    "food",
    "home",
    "social",
    "emotion",
    "work",
    "health",
    "nature",
    "tech",
    "money",
    "time",
    "request",
    "opinion",
    "other",
)

ATLAS_TO_SCENE = {
    "education": "school",
    "travel": "travel",
    "work": "work",
    "health": "health",
    "nature": "nature",
    "environment": "nature",
    "emotion": "emotion",
    "society": "social",
    "thinking": "opinion",
    "technology": "tech",
    "science": "tech",
    "media": "tech",
    "economy": "money",
    "government": "work",
    "city": "travel",
    "arts": "social",
    "history": "school",
    "sport": "health",
    # "daily" re-classified via rules / seeds
}

DEFAULT_BOOKS = (
    "gaokao_core",
    "cet4_core",
    "cet6_core",
    "junior_high_core",
    "senior_high_core",
    "kaoyan_core",
    "ielts_core",
    "toefl_core",
    "ket_core",
    "pet_core",
    "fce_core",
    "highfreq_1000",
    "highfreq_2000",
    "highfreq_3000",
    "curriculum_k12",
)

# High-confidence lemma → scene (checked before atlas / gloss rules).
SEEDS: dict[str, str] = {
    # food
    "eat": "food",
    "food": "food",
    "drink": "food",
    "hungry": "food",
    "thirsty": "food",
    "cook": "food",
    "meal": "food",
    "breakfast": "food",
    "lunch": "food",
    "dinner": "food",
    "restaurant": "food",
    "coffee": "food",
    "tea": "food",
    "milk": "food",
    "bread": "food",
    "fruit": "food",
    "vegetable": "food",
    "meat": "food",
    "rice": "food",
    "sugar": "food",
    "salt": "food",
    "taste": "food",
    "delicious": "food",
    "menu": "food",
    "apple": "food",
    "banana": "food",
    "chicken": "food",
    "soup": "food",
    "cake": "food",
    "wine": "food",
    "beer": "food",
    "juice": "food",
    "kitchen": "food",
    # home
    "home": "home",
    "house": "home",
    "room": "home",
    "door": "home",
    "window": "home",
    "bed": "home",
    "sleep": "home",
    "family": "home",
    "father": "home",
    "mother": "home",
    "dad": "home",
    "daddy": "home",
    "mom": "home",
    "mum": "home",
    "brother": "home",
    "sister": "home",
    "son": "home",
    "daughter": "home",
    "parent": "home",
    "parents": "home",
    "baby": "home",
    "bathroom": "home",
    "garden": "home",
    "clean": "home",
    "wash": "home",
    "clothes": "home",
    "shirt": "home",
    "dress": "home",
    "shoe": "home",
    "furniture": "home",
    "floor": "home",
    "wear": "home",
    "birthday": "home",
    # school
    "school": "school",
    "student": "school",
    "teacher": "school",
    "class": "school",
    "classroom": "school",
    "homework": "school",
    "exam": "school",
    "test": "school",
    "study": "school",
    "learn": "school",
    "book": "school",
    "read": "school",
    "write": "school",
    "pen": "school",
    "pencil": "school",
    "paper": "school",
    "lesson": "school",
    "grade": "school",
    "university": "school",
    "college": "school",
    "library": "school",
    "knowledge": "school",
    "education": "school",
    "dictionary": "school",
    "math": "school",
    "history": "school",
    "language": "school",
    "english": "school",
    "word": "school",
    "sentence": "school",
    # travel
    "travel": "travel",
    "trip": "travel",
    "train": "travel",
    "bus": "travel",
    "car": "travel",
    "drive": "travel",
    "road": "travel",
    "street": "travel",
    "map": "travel",
    "airport": "travel",
    "flight": "travel",
    "plane": "travel",
    "ship": "travel",
    "boat": "travel",
    "taxi": "travel",
    "hotel": "travel",
    "ticket": "travel",
    "passport": "travel",
    "station": "travel",
    "bridge": "travel",
    "city": "travel",
    "town": "travel",
    "country": "travel",
    "abroad": "travel",
    "visit": "travel",
    "journey": "travel",
    "traffic": "travel",
    "bike": "travel",
    "bicycle": "travel",
    "walk": "travel",
    "return": "travel",
    "somewhere": "travel",
    "anywhere": "travel",
    # social
    "friend": "social",
    "party": "social",
    "meet": "social",
    "hello": "social",
    "goodbye": "social",
    "introduce": "social",
    "invite": "social",
    "guest": "social",
    "neighbor": "social",
    "neighbour": "social",
    "chat": "social",
    "talk": "social",
    "speak": "social",
    "speaking": "social",
    "conversation": "social",
    "letter": "social",
    "message": "social",
    "call": "social",
    "calling": "social",
    "dance": "social",
    "song": "social",
    "music": "social",
    "movie": "social",
    "film": "social",
    "game": "social",
    "play": "social",
    "hobby": "social",
    "club": "social",
    "kiss": "social",
    "darling": "social",
    "others": "social",
    # emotion
    "happy": "emotion",
    "sad": "emotion",
    "angry": "emotion",
    "afraid": "emotion",
    "fear": "emotion",
    "worry": "emotion",
    "love": "emotion",
    "loved": "emotion",
    "hate": "emotion",
    "like": "emotion",
    "feel": "emotion",
    "feeling": "emotion",
    "sorry": "emotion",
    "glad": "emotion",
    "excited": "emotion",
    "nervous": "emotion",
    "lonely": "emotion",
    "proud": "emotion",
    "shame": "emotion",
    "hope": "emotion",
    "wish": "emotion",
    "dream": "emotion",
    "surprise": "emotion",
    "amazing": "emotion",
    "wonderful": "emotion",
    "terrible": "emotion",
    "awful": "emotion",
    "mad": "emotion",
    "calm": "emotion",
    "quiet": "emotion",
    "cry": "emotion",
    "laugh": "emotion",
    "laughing": "emotion",
    "smile": "emotion",
    "brave": "emotion",
    "courage": "emotion",
    "kind": "emotion",
    "cruel": "emotion",
    "care": "emotion",
    "careful": "emotion",
    "luck": "emotion",
    "lucky": "emotion",
    "weird": "emotion",
    "strange": "emotion",
    "seriously": "emotion",
    "moving": "emotion",
    "miss": "emotion",
    "missing": "emotion",
    # work
    "work": "work",
    "worked": "work",
    "works": "work",
    "job": "work",
    "office": "work",
    "meeting": "work",
    "boss": "work",
    "company": "work",
    "business": "work",
    "career": "work",
    "employee": "work",
    "manager": "work",
    "factory": "work",
    "worker": "work",
    "profession": "work",
    "interview": "work",
    "project": "work",
    "task": "work",
    "duty": "work",
    "president": "work",
    "government": "work",
    "police": "work",
    "soldier": "work",
    "army": "work",
    "law": "work",
    "court": "work",
    "judge": "work",
    "master": "work",
    "situation": "work",
    # health
    "doctor": "health",
    "hospital": "health",
    "sick": "health",
    "ill": "health",
    "medicine": "health",
    "health": "health",
    "pain": "health",
    "hurt": "health",
    "disease": "health",
    "fever": "health",
    "cold": "health",
    "cough": "health",
    "headache": "health",
    "dentist": "health",
    "nurse": "health",
    "patient": "health",
    "exercise": "health",
    "sport": "health",
    "run": "health",
    "swim": "health",
    "football": "health",
    "ball": "health",
    "strong": "health",
    "weak": "health",
    "tired": "health",
    "energy": "health",
    "body": "health",
    "eye": "health",
    "ear": "health",
    "nose": "health",
    "mouth": "health",
    "hand": "health",
    "foot": "health",
    "leg": "health",
    "arm": "health",
    "hair": "health",
    "blood": "health",
    "heart": "health",
    # nature
    "weather": "nature",
    "rain": "nature",
    "sunny": "nature",
    "sun": "nature",
    "wind": "nature",
    "snow": "nature",
    "cloud": "nature",
    "sky": "nature",
    "star": "nature",
    "moon": "nature",
    "tree": "nature",
    "flower": "nature",
    "grass": "nature",
    "river": "nature",
    "lake": "nature",
    "sea": "nature",
    "ocean": "nature",
    "mountain": "nature",
    "forest": "nature",
    "animal": "nature",
    "dog": "nature",
    "cat": "nature",
    "bird": "nature",
    "horse": "nature",
    "farm": "nature",
    "earth": "nature",
    "world": "nature",
    "nature": "nature",
    "environment": "nature",
    "pollution": "nature",
    "air": "nature",
    "land": "nature",
    "field": "nature",
    "plant": "nature",
    "season": "nature",
    "spring": "nature",
    "summer": "nature",
    "autumn": "nature",
    "winter": "nature",
    "fall": "nature",
    "blue": "nature",
    # tech
    "phone": "tech",
    "computer": "tech",
    "internet": "tech",
    "email": "tech",
    "website": "tech",
    "online": "tech",
    "digital": "tech",
    "software": "tech",
    "app": "tech",
    "video": "tech",
    "camera": "tech",
    "photo": "tech",
    "picture": "tech",
    "television": "tech",
    "tv": "tech",
    "radio": "tech",
    "machine": "tech",
    "engine": "tech",
    "electric": "tech",
    "electricity": "tech",
    "science": "tech",
    "technology": "tech",
    "robot": "tech",
    "data": "tech",
    "screen": "tech",
    "keyboard": "tech",
    "jack": "tech",
    "sign": "tech",
    # money
    "money": "money",
    "buy": "money",
    "sell": "money",
    "pay": "money",
    "price": "money",
    "cheap": "money",
    "expensive": "money",
    "cost": "money",
    "shop": "money",
    "store": "money",
    "market": "money",
    "bank": "money",
    "cash": "money",
    "coin": "money",
    "dollar": "money",
    "yuan": "money",
    "rich": "money",
    "poor": "money",
    "wealth": "money",
    "bill": "money",
    "credit": "money",
    "debt": "money",
    "tax": "money",
    "trade": "money",
    "economy": "money",
    "salary": "money",
    "worth": "money",
    "bet": "money",
    "million": "money",
    # time
    "time": "time",
    "today": "time",
    "tomorrow": "time",
    "yesterday": "time",
    "week": "time",
    "weeks": "time",
    "month": "time",
    "year": "time",
    "hour": "time",
    "minute": "time",
    "second": "time",
    "morning": "time",
    "afternoon": "time",
    "evening": "time",
    "night": "time",
    "day": "time",
    "clock": "time",
    "watch": "time",
    "early": "time",
    "late": "time",
    "soon": "time",
    "always": "time",
    "never": "time",
    "often": "time",
    "sometimes": "time",
    "plan": "time",
    "schedule": "time",
    "future": "time",
    "past": "time",
    "present": "time",
    "age": "time",
    "old": "time",
    "young": "time",
    "new": "time",
    "finally": "time",
    "forever": "time",
    "during": "time",
    "longer": "time",
    "fast": "time",
    "quick": "time",
    "date": "time",
    # request
    "please": "request",
    "thank": "request",
    "thanks": "request",
    "welcome": "request",
    "excuse": "request",
    "pardon": "request",
    "help": "request",
    "allow": "request",
    "permit": "request",
    "needed": "request",
    # opinion
    "think": "opinion",
    "believe": "opinion",
    "agree": "opinion",
    "disagree": "opinion",
    "opinion": "opinion",
    "idea": "opinion",
    "view": "opinion",
    "suggest": "opinion",
    "advice": "opinion",
    "decide": "opinion",
    "choice": "opinion",
    "prefer": "opinion",
    "rather": "opinion",
    "maybe": "opinion",
    "perhaps": "opinion",
    "probably": "opinion",
    "sure": "opinion",
    "certain": "opinion",
    "true": "opinion",
    "false": "opinion",
    "right": "opinion",
    "wrong": "opinion",
    "reason": "opinion",
    "because": "opinion",
    "why": "opinion",
    "how": "opinion",
    "what": "opinion",
    "which": "opinion",
    "whether": "opinion",
    "if": "opinion",
    "seem": "opinion",
    "appear": "opinion",
    "mean": "opinion",
    "understand": "opinion",
    "know": "opinion",
    "known": "opinion",
    "guess": "opinion",
    "imagine": "opinion",
    "consider": "opinion",
    "explain": "opinion",
    "prove": "opinion",
    "fact": "opinion",
    "truth": "opinion",
    "secret": "opinion",
    "sense": "opinion",
    "fault": "opinion",
    "absolutely": "opinion",
    "completely": "opinion",
    "totally": "opinion",
    "instead": "opinion",
    "unless": "opinion",
    "except": "opinion",
    "entire": "opinion",
    "less": "opinion",
    "follow": "opinion",
    "lie": "opinion",
    "lying": "opinion",
    "finish": "opinion",
    "changed": "opinion",
    "straight": "opinion",
    "near": "opinion",
    "middle": "opinion",
    "pull": "opinion",
    "drop": "opinion",
    "step": "opinion",
    "hang": "opinion",
    "throw": "opinion",
    "catch": "opinion",
    "give": "opinion",
    "given": "opinion",
    "giving": "opinion",
    "seeing": "opinion",
}

RULES: list[tuple[str, str]] = [
    (
        "school",
        r"school|class|homework|teacher|student|exam|study|learn|university|college|"
        r"lesson|education|knowledge|dictionary|grammar|vocabulary|textbook|campus|"
        r"教授|学校|作业|老师|考试|学习|教育|知识|课本|大学|词典|语法|词汇|课堂|成绩|分数|作文|阅读|写作|听写",
    ),
    (
        "travel",
        r"train|bus|flight|airport|travel|hotel|taxi|ticket|passport|journey|traffic|"
        r"vehicle|highway|railway|subway|metro|station|voyage|cruise|"
        r"火车|飞机|机场|旅行|酒店|交通|车票|护照|地铁|车站|公路|街道|驾驶|开车|旅游|出行|路途",
    ),
    (
        "food",
        r"eat|food|drink|coffee|restaurant|hungry|thirsty|meal|breakfast|lunch|dinner|"
        r"kitchen|cook|taste|menu|fruit|vegetable|meat|bread|rice|soup|wine|beer|juice|snack|"
        r"餐厅|吃饭|喝|咖啡|饿|食物|早餐|午餐|晚餐|厨房|烹饪|味道|水果|蔬菜|肉|面包|米饭|汤|饮料|菜单|美食|零食",
    ),
    (
        "home",
        r"home|house|room|sleep|family|father|mother|parent|brother|sister|daughter|son|"
        r"baby|door|window|bed|furniture|clothes|wash|clean|apartment|"
        r"邻居|家|房间|睡觉|家庭|父亲|母亲|父母|兄弟|姐妹|儿子|女儿|婴儿|门|窗|床|家具|衣服|洗涤|打扫|住宅|地板",
    ),
    (
        "social",
        r"friend|party|meet|hello|goodbye|invite|guest|chat|talk|speak|conversation|"
        r"dance|song|music|movie|film|hobby|club|neighbor|neighbour|introduce|"
        r"礼貌|朋友|见面|聚会|你好|再见|邀请|客人|聊天|谈话|演讲|舞蹈|歌曲|音乐|电影|爱好|俱乐部|邻居|介绍|社交|交际",
    ),
    (
        "emotion",
        r"happy|sad|worry|afraid|love|feel|sorry|angry|fear|hate|glad|excited|nervous|"
        r"lonely|proud|shame|hope|wish|dream|surprise|amazing|wonderful|terrible|mad|"
        r"calm|cry|laugh|smile|brave|kind|cruel|emotion|mood|"
        r"高兴|难过|担心|喜欢|抱歉|害怕|生气|爱|恨|感觉|兴奋|紧张|孤独|骄傲|希望|愿望|梦想|惊讶|"
        r"精彩|可怕|平静|哭|笑|勇敢|善良|情绪|心情|快乐|悲伤|焦虑|失望|满意|幸运|运气",
    ),
    (
        "work",
        r"work|job|office|meeting|boss|company|business|career|employee|manager|factory|"
        r"worker|profession|interview|project|duty|police|soldier|army|law|court|judge|"
        r"president|government|"
        r"工作|办公室|会议|老板|公司|职业|员工|经理|工厂|工人|面试|项目|职责|警察|士兵|军队|"
        r"法律|法院|法官|总统|政府|职场|事业",
    ),
    (
        "health",
        r"doctor|hospital|sick|ill|medicine|health|pain|hurt|disease|fever|cough|"
        r"headache|dentist|nurse|patient|exercise|sport|swim|football|strong|weak|tired|body|blood|"
        r"健身|医生|医院|生病|药|健康|疼痛|疾病|发烧|咳嗽|头痛|牙医|护士|病人|运动|体育|游泳|"
        r"足球|强壮|虚弱|疲劳|身体|血液|医疗|治疗|康复",
    ),
    (
        "nature",
        r"weather|rain|sun|wind|snow|cloud|sky|star|moon|tree|flower|grass|river|lake|"
        r"sea|ocean|mountain|forest|animal|dog|cat|bird|horse|farm|earth|nature|"
        r"environment|pollution|season|spring|summer|autumn|winter|plant|"
        r"天气|下雨|太阳|风|雪|云|天空|星星|月亮|树|花|草|河|湖|海|山|森林|动物|狗|猫|鸟|"
        r"马|农场|地球|自然|环境|污染|季节|春天|夏天|秋天|冬天|植物|公园",
    ),
    (
        "tech",
        r"phone|computer|internet|email|website|online|digital|software|app|video|camera|"
        r"photo|television|radio|machine|engine|electric|science|technology|robot|data|screen|network|"
        r"手机|电脑|网络|视频|相机|照片|电视|广播|机器|引擎|电|科学|技术|机器人|数据|屏幕|互联网|软件|媒体|信息",
    ),
    (
        "money",
        r"money|buy|sell|pay|price|cheap|expensive|cost|shop|store|market|bank|cash|coin|"
        r"dollar|rich|poor|wealth|bill|credit|debt|tax|trade|economy|salary|"
        r"工资|钱|买|卖|付|价格|便宜|贵|花费|商店|市场|银行|现金|硬币|美元|富|穷|财富|账单|"
        r"信用|债务|税|贸易|经济|消费|购物",
    ),
    (
        "time",
        r"time|today|tomorrow|yesterday|week|month|year|hour|minute|second|morning|"
        r"afternoon|evening|night|clock|watch|early|late|soon|always|never|often|"
        r"sometimes|plan|schedule|future|past|present|age|"
        r"时间|今天|明天|昨天|周|月|年|小时|分钟|秒|早上|下午|晚上|夜|钟|表|早|晚|计划|日程|"
        r"未来|过去|现在|年龄|时刻|终于|永远",
    ),
    (
        "request",
        r"please|thank|thanks|welcome|excuse|pardon|help|allow|permit|could you|would you|can you|"
        r"请|谢谢|欢迎|原谅|帮忙|允许|能不能|可以吗|麻烦|拜托|请求|礼貌",
    ),
    (
        "opinion",
        r"think|believe|agree|disagree|opinion|idea|view|suggest|advice|decide|choice|"
        r"prefer|maybe|perhaps|probably|sure|certain|true|false|reason|seem|appear|mean|"
        r"understand|know|guess|imagine|consider|explain|prove|fact|truth|"
        r"觉得|认为|同意|不同意|观点|想法|看法|建议|决定|选择|更喜欢|也许|可能|确定|真实|"
        r"错误|理由|似乎|意味|理解|知道|猜测|想象|考虑|解释|证明|事实|真理|意见",
    ),
]

_COMPILED = [(sid, re.compile(pat, re.I)) for sid, pat in RULES]


def load_atlas_topics() -> dict[str, str]:
    if not ATLAS_PATH.exists():
        return {}
    data = json.loads(ATLAS_PATH.read_text(encoding="utf-8"))
    out: dict[str, str] = {}
    for row in data.get("words") or []:
        if not isinstance(row, dict):
            continue
        word = str(row.get("word") or "").strip().lower()
        topic = str(row.get("topic") or "").strip().lower()
        if word and topic:
            out[word] = topic
    return out


def classify(word: str, gloss: str, atlas_topic: str | None) -> str:
    lemma = (word or "").strip().lower()
    if lemma in SEEDS:
        return SEEDS[lemma]
    if atlas_topic and atlas_topic in ATLAS_TO_SCENE:
        return ATLAS_TO_SCENE[atlas_topic]
    hay = f"{lemma} {gloss or ''}".lower()
    for sid, rx in _COMPILED:
        if rx.search(hay):
            return sid
    if atlas_topic == "daily":
        # Soft daily leftovers → home (日常起居) rather than dumping to other.
        return "home"
    return "other"


def classify_book(path: Path, atlas: dict[str, str], *, dry_run: bool) -> Counter[str]:
    data = json.loads(path.read_text(encoding="utf-8"))
    words = data.get("words")
    if not isinstance(words, list):
        raise SystemExit(f"{path.name}: missing words[]")
    counts: Counter[str] = Counter()
    changed = 0
    for row in words:
        if not isinstance(row, dict):
            continue
        word = str(row.get("word") or "").strip()
        gloss = str(row.get("gloss") or "")
        atlas_topic = atlas.get(word.lower())
        scene = classify(word, gloss, atlas_topic)
        counts[scene] += 1
        prev = str(row.get("topic") or "").strip()
        if prev != scene:
            row["topic"] = scene
            changed += 1
    if not dry_run:
        path.write_text(
            json.dumps(data, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    total = sum(counts.values()) or 1
    other_pct = counts.get("other", 0) / total * 100
    print(
        f"{path.stem}: n={total} changed={changed} other={counts.get('other', 0)} "
        f"({other_pct:.1f}%)"
    )
    for sid in SCENE_ORDER:
        if counts.get(sid):
            print(f"  {sid:10} {counts[sid]:5}")
    return counts


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--books",
        default=",".join(DEFAULT_BOOKS),
        help="Comma-separated book ids under services/api/data/syllabus",
    )
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    atlas = load_atlas_topics()
    print(f"atlas lemmas with topic: {len(atlas)}")
    for book_id in [b.strip() for b in args.books.split(",") if b.strip()]:
        path = SYLLABUS / f"{book_id}.json"
        if not path.exists():
            print(f"skip missing {book_id}")
            continue
        classify_book(path, atlas, dry_run=args.dry_run)


if __name__ == "__main__":
    main()

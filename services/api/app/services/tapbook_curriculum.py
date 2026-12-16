"""Compile teaching material from book text only. No model or external I/O."""

from __future__ import annotations

import re
from collections import Counter
from dataclasses import dataclass

_WORD = re.compile(r"[A-Za-z]+(?:['’\-][A-Za-z]+)*")
_META = re.compile(
    r"©|®|https?://|www\.|\.com\b|\b(?:written by|illustrat(?:ed|ions) by|"
    r"(?:adapted|retold|translated|photographed|photos?|[il1]{1,3}ustrat(?:ed|ions?))\s*by|"
    r"word count|a leveled book|photographs? by|photo credits?|copyright|all rights reserved|reading recovery|"
    r"fountas|pinnell|correlation|DRA|lexile|isbn|reading a[ -]z|a[ -]z readers?|"
    r"level(?:ed book)?\s+[a-z0-9]{1,2}|table of contents|glossary|index|"
    r"learning objectives?|words to know|focus question|connections|discussion questions?|"
    r"comprehension quiz|worksheet|vocabulary practice|answer key|"
    r"circle the|choose the|fill in the|write about|draw a picture of|"
    r"talk (?:about|with) a partner)\b", re.I,
)
_NOISE = re.compile(r"\b[A-Z]{3,}\b|[a-z][A-Z]{2,}|[A-Za-z]\d|\d[A-Za-z]{3,}|[|=_<>@{}~¢]")
_CAPTION = re.compile(r"^([A-Z][a-z]+)\s+[a-z]+ing(?:\s+[a-z]+){1,8}\s+(?=\1\s+[a-z]+\b)")
_SKIP = set("""
a an the this that those these it its his her him their them she he we us you your
my our me i they in at of to from for with on and as by or but so some than then
now what who how when where is am are was were been be have has had did do does
will would should must may can could only there here very into out up down just
too all more one first next last finally before after because not no if also
""".split())
_ACTION = (
    r"put|puts|draws?|adds?|paints?|makes?|made|cuts?|takes?|took|mix(?:es)?|"
    r"uses?|used|gets?|got|picks?|drops?|dropped|found|finds?|saw|sees?|"
    r"brings?|brought|builds?|built|opens?|wears?|wore|gives?|gave|ate|eats?"
)
_STEP = re.compile(r"^(?:(?:first|next|then|finally)[, ]+)?(?:(?:i|you|we) )?"
                   r"(?:put|draw|add|paint|make|cut|mix|take|fold|use|glue|stick|place|color|turn|wash|pour)\b", re.I)
_ORDER = re.compile(r"^(first|next|then|finally|last|at last)[, ]+", re.I)
_PERSON_STEP = re.compile(
    r"^(?:(first|next|then|finally|after [^,]+)[, ]+)?(she|he) "
    r"(puts on|puts|paints|draws|adds|cuts|makes|wears|uses|mixes|folds|glues) ([^.!?]+)[.!]$", re.I)
_READER = re.compile(r"^([A-Z][a-z]+) (sees|has|finds|likes|wants) (?:a|an) ([a-z]+)[.!]$")
_COLORS = re.compile(r"\b(red|pink|white|black|brown|blue|green|purple|orange|yellow)\b")
_NOUN_CLUES = {
    "hat": ("can wear it on your head", "能戴在头上"),
    "bed": ("can sleep in it", "能睡在里面"),
    "cat": ("might hear it meow", "能听到它喵喵叫"),
    "dog": ("might hear it bark", "能听到它汪汪叫"),
    "book": ("can turn its pages", "能一页页翻着看"),
    "toy": ("can play with it", "可以拿它玩"),
    "lamp": ("can switch it on for light", "打开它就能照明"),
    "picture": ("can hang it in a frame", "可以把它装进画框"),
}
_YEAR = re.compile(r"\b(?:in|by|until|since|during|around|from)\s+((?:1[0-9]|20)\d\d)\b", re.I)
_FEELING = re.compile(
    r"\b(?:felt|feels?|was|is|were|are|looked|seemed)\s+(?:very |so |a little )?"
    r"(happy|sad|angry|scared|afraid|excited|proud|nervous|worried|tired|hungry|thirsty|lonely|surprised)\b", re.I,
)
_PAST = dict(zip("went took made saw ate gave found felt got came ran brought flew grew rose built".split(),
                 "go take make see eat give find feel get come run bring fly grow rise build".split()))
_PAST_VERB = re.compile(r"\b(" + "|".join(_PAST) + r")\b", re.I)
_STEP_MEANINGS = {
    "add": ("put something more in or on", "加上"),
    "mix": ("combine things", "混合"),
    "fold": ("bend one part over another", "折叠"),
    "draw": ("make lines or a picture", "画"),
    "paint": ("put color on a surface", "涂上颜色"),
    "cut": ("separate something into pieces", "剪开或切开"),
    "glue": ("join things with glue", "用胶粘上"),
    "wash": ("clean with water", "清洗"),
    "pour": ("let something flow out", "倒出"),
}


def _past_verb(text: str):
    for match in _PAST_VERB.finditer(text):
        before = text[:match.start()]
        if before and not re.search(r"\b(?:a|an|the|my|his|her|their|your|our|red|pink|white)\s+$", before, re.I):
            return match
    return None


@dataclass(frozen=True)
class _Line:
    page: int
    text: str
    words: tuple[str, ...]


def _lines(title: str, pages: list[str]):
    seen = {" ".join(title.split()).casefold().rstrip(".!?")}
    for page, raw in enumerate(pages):
        if not raw:
            continue
        # Exclude exercise/credit pages before sentence splitting. Their questions
        # and answer choices may each look like a perfectly good story sentence.
        text = " ".join(raw.split())
        if _META.search(text):
            continue
        # A photo caption or sign can run straight into the first sentence.
        # Only resume at a plausible boundary, never rewrite the source text.
        for part in re.split(r'(?<=[.!?])\s+(?=[“"‘A-Z])|(?<=[.!?][”"’])\s+', text):
            part = part.strip()
            bad = list(_NOISE.finditer(part))
            if bad:
                tail = part[bad[-1].end():]
                boundary = re.search(r'(?:[,;:]\s+|\s+)(?=[A-Z][a-z]+\s+[a-z])', tail)
                if not boundary:
                    continue
                part = tail[boundary.end():]
            part = _CAPTION.sub("", part)
            key = part.casefold().rstrip(".!?")
            words = tuple(_WORD.findall(part))
            if (key in seen or len(part) > 180 or not 2 <= len(words) <= 32
                    or not re.match(r'^[“"‘]?[A-Z]', part)
                    or not re.search(r'[.!][”"’]?$', part)
                    or not any(w.islower() for w in words) or any(len(w) > 24 for w in words)
                    or len(re.findall(r"[.!?]", part)) > 1
                    or part.count("“") != part.count("”") or part.count('"') % 2
                    or not any(w.lower() not in _SKIP and len(w) > 1 for w in words)
                    or re.search(r"\b(?:Mr|Mrs|Ms|Dr|St|Inc)\.$", part)
                    or _NOISE.search(part)):
                continue
            seen.add(key)
            yield _Line(page, part, words)


def _genre(lines: list[_Line]) -> str:
    dates = sum(bool(_YEAR.search(x.text)) for x in lines)
    person = any(re.search(r"\b(?:he|she|his|her|born)\b", x.text, re.I) for x in lines)
    if (dates >= 2 and person) or (dates and any(" born " in x.text.lower() for x in lines)):
        return "biography"
    steps = sum(bool(_STEP.search(x.text) or _PERSON_STEP.match(x.text)) for x in lines)
    order = sum(bool(_ORDER.search(x.text)) for x in lines)
    if steps >= 2 and (steps * 3 >= len(lines) or order >= 2):
        return "sequence"
    if any(_FEELING.search(x.text) or _READER.match(x.text) or re.search(
            r'\b(?:said|asked|wanted|tried|laughed|shouted|replied|cried|he|she|his|her)\b', x.text, re.I)
           or _past_verb(x.text) for x in lines):
        return "story"
    return "information"


def _subject(name: str) -> tuple[str, str]:
    return {"He": ("he", "他"), "She": ("she", "她")}.get(name, (name, name))


def _focus(line: _Line, genre: str, simple: bool, previous: str, first: bool, last: bool) -> dict:
    """Tie each question, scaffold and mini-lesson to a visible textual cue."""
    text = line.text

    def cue(kind, word, question, zh, hint, hint_zh, explain, explain_zh, answer=None,
            *, quiz=None, follow=None, priority=0):
        result = dict(page=line.page, sentence=text, model=text, kind=kind, word=word,
                      question=question, question_zh=zh, hint=hint, hint_zh=hint_zh,
                      explain=explain, explain_zh=explain_zh, _quiz=quiz, _follow=follow, _priority=priority)
        if answer:
            result["answer"] = answer
        return result

    if reader := _READER.fullmatch(text):
        who, verb, obj = reader.groups()
        base = "have" if verb == "has" else verb[:-1]
        clue = _NOUN_CLUES.get(obj)
        q, z = f"What does {who} {base} here?", f"{who} 这次 {verb} 的是什么？"
        if first or last:
            q = f"What does {who} {base} {'first' if first else 'at the end'}?"
            z = f"{'开头' if first else '结尾'}这一句里，{who} {verb} 的是什么？"
        elif clue:
            q, z = f"You {clue[0]}. What is it?", f"猜猜看，什么东西{clue[1]}？"
        return cue("action", obj, q, z,
                   f"Start with “{who} {verb} a…”", f"试着从 {who} {verb} 开始说。",
                   f"With {who}, we say “{verb}”. With “I”, we say “{base}”.",
                   f"说 {who} 的时候用 {verb}，换成“我”就要用 {base}。", obj,
                   quiz=(f"Which word fits the clue? You {clue[0]}.",
                         f"哪个词对应这条线索？你{clue[1]}。") if clue and (first or last) else None,
                   priority=5 if first or last else 0)

    if genre == "sequence":
        if end := re.match(r"^(?:At last|Finally),? (.+?) leaves (the [a-z ]+)[.!]$", text):
            place = "room" if line.words[-1] == "room" else "place"
            return cue("sequence", line.words[-1], f"Which {place} does {end[1]} leave?",
                       "最后，主人公离开了哪里？", "Look after “leaves”.", "找找 leaves 后面的地点。",
                       "Here “leaves” means goes away from a place.", "这里 leaves 是“离开某个地方”的意思。",
                       follow=("Tell the steps from first to last.", "把从开始到结束的步骤串起来讲一遍。"), priority=8)
        if step := _PERSON_STEP.match(text):
            position, who, verb, obj = step.groups()
            who = who.lower()
            action = {"puts on": "put on", "mixes": "mix"}.get(verb, verb[:-1])
            noun = line.words[-1]
            q, z = f"What does {who} {action} here?", f"这一步，{verb} 后面接的是什么？"
            hint, hint_zh = f"Look after “{verb}”.", f"从 {verb} 后面找线索。"
            follow = None
            priority = 2
            answer = None
            if (position or "").lower() == "first":
                q, z = f"What does {who} {action} first?", "第一步，主人公做了什么？"
                follow = ("Which word tells you this is the beginning?", "哪个词告诉你这是第一步？")
                priority = 8
            elif (position or "").lower().startswith("after "):
                q, z = f"What does {who} {action} {position.lower()}?", f"{position} 之后，主人公接着做了什么？"
                follow = ("Say both actions in order. Start with “First”.", "用 First 开头，按顺序说出这两个动作。")
                priority = 7
            elif place := re.match(r"(.+?) (around|on|under|over|near|behind) (?:his|her|the) (.+)$", obj):
                q, z = f"Where does {who} {action} {place[1]}?", f"这一步，{place[1]} 在哪里？"
                hint, hint_zh = f"Find “{place[2]}”.", f"从表示位置的 {place[2]} 开始读。"
                follow = ("Point to that spot and say the whole phrase.", "指一指那个位置，说出完整的短语。")
                priority = 4
            elif color := _COLORS.search(obj):
                q, z = f"What color {'are' if noun.endswith('s') else 'is'} the {noun}?", f"书里的 {noun} 是什么颜色？"
                noun = answer = color[0]
                follow = ("Can you name something else that color?", "你身边还有什么是这个颜色的？")
            elif " and " in obj:
                q, z = f"Which two things does {who} {action} together?", "主人公这一步用到了哪两样东西？"
                follow = ("Join the two things with “and”.", "用 and 把这两样东西连起来说。")
                priority = 5
            return cue("sequence", noun, q, z, hint, hint_zh,
                       f"“{who.capitalize()} {verb}” tells us the action. Try “I {action}” for yourself.",
                       f"这里 {who} 后面用 {verb}。换成自己做这个动作，要说 I {action}。",
                       answer, follow=follow, priority=priority)

    if born := re.fullmatch(r"([A-Z][a-z]+(?: [A-Z][a-z]+)?) was born in (\d{4})(?: in [A-Za-z ,]+)?[.!]", text):
        return cue("time", "born", f"When was {born[1]} born?", f"{born[1]} 是哪一年出生的？",
                   "Look for a year after “was born”.", "找一找 was born 后面的年份。",
                   "“Was born” tells us when someone's life began.",
                   "was born 表示“出生”，后面用 in 加年份。", born[2], priority=6)
    if move := re.fullmatch(r"([A-Z][a-z]+) moved (back )?to ([A-Z][a-z]+(?: [A-Z][a-z]+)*)(?: at age [a-z]+)?[.!]", text):
        who, who_zh = _subject(move[1])
        return cue("action", "moved", f"Where did {who} move{' back' if move[2] else ''}?",
                   f"{who_zh}搬到了哪里？",
                   "Find the place after “to”.", "看一看 to 后面的地名。",
                   "“Moved to” tells us where someone went to live.", "moved to 后面跟地点，表示搬到某地。",
                   move[3] if len(move[3]) < 40 else None, priority=5)
    if name := re.fullmatch(r"([A-Z][a-z]+) started to use (?:his|her) (?:[A-Za-z]+ )?name, ([A-Z][a-z]+)[.!]", text):
        who, who_zh = _subject(name[1])
        return cue("action", "name", f"Which name did {who} start to use?", f"{who_zh}开始用哪个名字？",
                   "Look just after the comma.", "看一看逗号后面的名字。",
                   "“Started to use” means began using something.", "started to use 表示“开始使用”。",
                   name[2], priority=7)
    if prize := re.match(r"^([A-Z][a-z]+) (received|won) (the|an?|this) (award|prize|medal) for ", text):
        who, who_zh = _subject(prize[1])
        verb = "receive" if prize[2] == "received" else "win"
        return cue("cause", prize[4], f"Why did {who} {verb} {prize[3]} {prize[4]}?", f"{who_zh}为什么会获奖？",
                   "Look for the reason after “for”.", "在 for 后面找获奖的原因。",
                   "Here “for” introduces the reason for an honor.", "这里 for 引出获奖的原因。", priority=7)

    # Adjacent statements link a career choice to its purpose. Only use
    # explicit 'wanted to' evidence, without guessing motives from the title.
    career = re.fullmatch(r"([A-Z][a-z]+) wanted to (?:become|be) (an? [a-z]+)\.", previous)
    if career and re.match(r"^(?:He|She|" + career[1] + r") wanted to ", text):
        return cue("cause", line.words[-1], f"Why did {career[1]} want to become {career[2]}?",
                   f"{career[1]} 为什么想成为 {career[2]}？",
                   "Look at the next “wanted to”. What was the goal?", "再往后找一个 wanted to，看看他想实现什么目标。",
                   "“Wanted to” plus an action tells us about a goal.", "wanted to 后面接动词原形，表示当时想做什么。",
                   priority=10)
    if event := re.fullmatch(r"([A-Z][a-z]+) (made|gave|won|built|started|opened|published|wrote) (.+) in (\d{4})\.", text):
        who, verb, what, year = event.groups()
        return cue("time", what.split()[-1], f"What did {who} do in {year}?", f"{year} 年，{who} 做了什么？",
                   f"Start with “{who} {verb}”.", f"试着从 {who} {verb} 开始说。",
                   f"“{verb} {what}” tells the event. “In {year}” tells when.",
                   f"{verb} {what} 表示发生的事，in {year} 交代时间。", priority=9,
                   follow=("Can you start your sentence with the year?", "试着把这一年放在句首，完整说一遍。"))
    reason = re.search(r"\bbecause\b", text, re.I)
    result = re.search(r",\s+(so)\s+(?=(?:he|she|it|I|we|you|they|the|a)\s)", text, re.I)
    if reason and (reason.start() > 0 or "," in text):
        event = text[:reason.start()].rstrip(" ,")
        question = f"“{event}.” Why?" if 4 <= len(event) <= 70 else "Why did this happen?"
        return cue("cause", reason[0], question, "这件事为什么会发生？",
                   "Start with the words after “because”.", "从 because 后面的几个词找线索。",
                   "“Because” introduces the reason. Read that part on its own.",
                   "because 的意思是“因为”，它后面跟着原因。先把原因单独读一读。")
    if result:
        cause = text[:result.start()]
        question = f"“{cause}.” What happened next?" if len(cause) <= 70 else "What happened as a result?"
        return cue("cause", result[1], question, "这件事带来了什么结果？",
                   "Read the part after “so”.", "读一读 so 后面的部分。",
                   "“So” connects a cause to its result. The result comes second.",
                   "这里 so 表示“所以”，前面说原因，后面说结果。")
    if (date := _YEAR.search(text)) and len(re.findall(r"\b\d{4}\b", text)) == 1:
        if year_event := re.fullmatch(r"In (\d{4}),? ([A-Z][a-z]+|he|she|they) (.+)[.!]", text):
            year, who, action = year_event.groups()
            who_en, who_zh = _subject(who)
            word = next(w for w in reversed(line.words) if w.lower() not in _SKIP and len(w) > 1)
            return cue("time", word, f"What did {who_en} do in {year}?",
                       f"{year} 年，{who_zh} 做了什么？",
                       "Look just after the year for the person and the action.",
                       "从年份后面找做这件事的人和动作。",
                       "Putting the year first helps us follow a timeline.",
                       "把年份放在句首，听的人更容易理清事情的先后顺序。", priority=4)

        word = next(w for w in reversed(line.words) if w.lower() not in _SKIP and len(w) > 1)
        return cue("time", word, f"Which year goes with “{word}”?", f"有 {word} 的这句话提到了哪一年？",
                   "Look for four digits together.", "找一找连在一起的四个数字。",
                   "Pair the year with the event to make a timeline.",
                   "把年份和这一年发生的事连起来，就能整理出时间线。",
                   date[1])
    if feeling := _FEELING.search(text):
        subject = re.match(r"^The ([a-z]+(?: [a-z]+)?) (?:had|was|felt|looked|seemed|is|feels) ", text)
        actor = f"the {subject[1]}" if subject else "the character"
        return cue("feeling", feeling[1], f"How does {actor} feel here?", f"这里 {subject[1]} 的感受是什么？" if subject else "这里的人物有什么感受？",
                   f"Look just after “{feeling[0].split()[0]}”.",
                   f"看一看 {feeling[0].split()[0]} 后面的词。",
                   f"“{feeling[1]}” describes a feeling or state. Try saying it with expression.",
                   f"这里用 {feeling[1]} 描述感受或状态。试着带上这种语气读。",
                   feeling[1] if len(_FEELING.findall(text)) == 1 and re.fullmatch(r"[.!]", text[feeling.end():]) else None,
                   follow=("What would help someone who is thirsty?", "口渴的时候，怎样能帮上忙？") if feeling[1] == "thirsty" else None,
                   priority=4 if subject else 0)
    order = _ORDER.match(text)
    if genre == "sequence" and (order or _STEP.match(text)):
        action = _STEP.match(text)
        word = action[0].split()[-1] if action else order[1]
        if meaning := _STEP_MEANINGS.get(word.lower()):
            return cue("sequence", word,
                       f"What do we {word.lower()} in this step?", f"这一步里，{word} 的对象是什么？",
                       f"Read the words after “{word}”.", f"看一看 {word} 后面跟着什么。",
                       f"Here “{word}” means to {meaning[0]}. Show me as you read.",
                       f"这里的 {word} 是“{meaning[1]}”的意思。试着一边读一边做动作。")
        return cue("sequence", word, "What do we do in this step?", "这一步要做什么？",
                   "Show me with your hands, then name the action.", "先用手比划一下，再说动作。",
                   f"Find “{word}” and read the step aloud. Keep the steps in order.",
                   f"找到 {word}，把这一步读出来。复述步骤时要留意先后顺序。")
    if order and order[1].lower() in {"then", "next", "finally"}:
        return cue("sequence", order[1], f"What happens after “{order[1]}”?", f"{order[1]} 后面说了哪件事？",
                   "Find the action after the time word.", "找一找这个顺序词后面的动作。",
                   "This word tells us where an event fits in the story.",
                   f"{order[1]} 提醒我们事情发生的先后顺序。")
    if contrast := re.search(r"\s(but)\b", text, re.I):
        return cue("contrast", contrast[1], "What is different in the second part?", "后半句出现了什么变化？",
                   "Pause at “but”. Compare the two parts.", "读到 but 时停一下，比较前后两部分。",
                   "“But” signals a contrast. Listen for a change in the second part.",
                   "but 表示转折，后半句往往和前面的预期不同。")
    if verb := _past_verb(text):
        base = _PAST[verb[0].lower()]
        return cue("action", verb[0], "What happened here?", "这里发生了什么事？",
                   f"Look for the past form of “{base}”.", f"找一找 {base} 的过去式。",
                   f"“{verb[0]}” is the past form of “{base}”. It tells us about an earlier event.",
                   f"{verb[0]} 是 {base} 的过去式，讲的是已经发生的事。")
    if verb := re.search(rf"\b({_ACTION})\s+(?=(?:a|an|the|my|his|her|their|some|two|one)\b)", text, re.I):
        return cue("action", verb[1], f"What comes after the action “{verb[1]}”?",
                   f"{verb[1]} 这个动作和什么东西有关？",
                   "Look for the thing right after the action.", "看一看动作词后面跟着什么东西。",
                   "Read the action and the thing together as a short phrase.",
                   f"把 {verb[1]} 和后面表示事物的词连起来读，就能说清楚动作和对象。")
    if can := re.search(r"\bcan\s+(?!of\b|not\b|also\b)([a-z]+)\b", text, re.I):
        if last and (place := re.search(r"\b(over|under|near|across|around|behind) ([a-z]+)[.!]$", text)):
            return cue("language", place[2], f"Where can they {can[1]} at the end?", "最后提到的是哪个地点？",
                       f"Find the word after “{place[1]}”.", f"找一找 {place[1]} 后面的地点。",
                       "This phrase tells where the action happens.", "这个短语交代了动作发生的位置。")
        return cue("language", can[1], "What can someone or something do?", "这句话说的是谁能做什么？",
                   "Look just after “can”.", "在 can 后面找一找。",
                   "“Can” is followed by the base form of a verb.", "这里 can 表示“能”，后面接动词原形。")
    word = next(w for w in reversed(line.words) if w.lower() not in _SKIP and len(w) > 1)
    return cue("detail", word, f"What do we learn about “{word}”?" if not simple else f"Can you find “{word}” and read the line?",
               f"读完这句，你能说出和 {word} 有关的一个细节吗？" if not simple else f"你能找到 {word} 并读出这一句吗？",
               f"Read a few words around “{word}”.", f"先读一读 {word} 前后的几个词。",
               "Use the words around it to work out the meaning.", "把这个词放回句子里，从前后的词推测意思。")


_GOALS = {
    "story": (
        ("Retell two events in order.", "按顺序讲两件事。"),
        ("Which part reminds you of something you did?", "哪个情节让你想起了自己的经历？"),
    ),
    "sequence": (
        ("Show the steps in order using action words.", "用动作词按顺序说出做法。"),
        ("Teach me how to do something you do at home. What comes first?", "教我做一件你在家常做的事。第一步怎么做？"),
    ),
    "biography": (
        ("Use time clues to retell a person's life.", "用时间线索讲一讲人物的经历。"),
        ("What is one important event on your own timeline?", "如果给自己画一条时间线，你会标出哪件重要的事？"),
    ),
    "information": (
        ("Find two facts and explain them in your own words.", "找出两条信息，用自己的话说出来。"),
        ("Where might you notice this in everyday life?", "生活中哪里能观察到书里讲的现象？"),
    ),
}
_FOLLOW = {
    "cause": ("Tell me both parts in your own words. Use “because”.", "试着用 because 把事情和原因连起来。"),
    "feeling": ("What might explain that feeling?", "你觉得是什么让人物有了这种感受？"),
    "sequence": ("How would you show this part to a friend?", "你会怎样把这一步演示给朋友看？"),
    "time": ("What happened at that time?", "那个时候发生了什么事？"),
    "contrast": ("Can you say both ideas with “but”?", "能用 but 把前后两个意思连起来吗？"),
    "action": ("Show me the action and describe it.", "试着边做动作边说出来。"),
    "language": ("Use “I can” to tell me about yourself.", "用 I can 开头说一件你会做的事。"),
    "detail": ("Can you say it in your own words?", "你能换个说法讲讲这句话吗？"),
}
_PRIORITY = dict(cause=7, feeling=6, time=6, sequence=5, contrast=5, action=4, language=3, detail=1)


def _key(text: str) -> str:
    return re.sub("[^a-z0-9一-龥]+", " ", text.lower()).strip()


_EXTRA_FOLLOW = [
    ("Can you say the whole line from memory?", "不看书，能把这句话完整说一遍吗？"),
    ("Which word was new to you?", "这里哪个词是你新学的？"),
    ("How is this different from the beginning?", "这和开头有什么不同？"),
    ("Which part was easiest to picture?", "哪一部分最容易在脑海里想象出来？"),
    ("Pick a word to teach a friend.", "选一个词教给朋友吧。"),
    ("Which words give you a clue?", "哪些词给了你提示？"),
    ("Read that part with expression.", "试着带着感情读一读这段。"),
]


def _select(lines: list[_Line], genre: str, simple: bool) -> list[dict]:
    pages = sorted({line.page for line in lines})
    slots = min(8, len(pages))
    bucket = {page: i * slots // len(pages) for i, page in enumerate(pages)}
    candidates: list[list[dict]] = [[] for _ in range(slots)]
    previous = None
    for line in lines:
        context = previous.text if previous and previous.page == line.page else ""
        candidates[bucket[line.page]].append(_focus(
            line, genre, simple, context, line.page == pages[0], line.page == pages[-1]))
        previous = line

    selected = []
    used_questions = set()
    generic_stems = set()
    used_words = Counter()
    used_kinds = Counter()
    readers = 0

    def score(card):
        return (card["_priority"] + _PRIORITY[card["kind"]] - min(used_kinds[card["kind"]], 2)
                - 2 * used_words[card["word"].lower()] - len(card["sentence"]) / (55 if simple else 120))

    for choices in candidates:
        for card in sorted(choices, key=score, reverse=True):
            kind, word = card["kind"], card["word"]
            reader = _READER.match(card["sentence"])
            # The first and last objects frame the book. Reserve just two
            # middle turns for listening to clues instead of drilling one verb.
            if reader and readers >= 3 and card["page"] != pages[-1]:
                continue
            if any(_key(card[k]) in used_questions for k in ("question", "question_zh")):
                continue
            # Changing one noun or year does not make a new teaching task.
            stem = re.sub("“[^”]+”", "…", card["question"])
            generic = stem.startswith(("Which year goes with", "What comes after the action"))
            if generic and stem in generic_stems:
                continue
            if kind == "detail" and word.casefold() in {"even", "very", "now", "really", "also", "again"}:
                continue
            if kind == "detail" and used_kinds[kind] >= 2:
                continue
            if reader:
                readers += 1
            follow = card.pop("_follow") or _FOLLOW[kind]
            if _key(follow[0]) in used_questions or _key(follow[1]) in used_questions:
                follow = next(pair for pair in _EXTRA_FOLLOW if _key(pair[0]) not in used_questions)
            card.update(follow_up=follow[0], follow_up_zh=follow[1])
            card.pop("_priority")
            selected.append(card)
            if generic:
                generic_stems.add(stem)
            used_questions.update(_key(card[k]) for k in ("question", "question_zh", "follow_up", "follow_up_zh"))
            used_words[word.lower()] += 1
            used_kinds[kind] += 1
            break
    return selected


def _checks(lines: list[_Line], scenes: list[dict]) -> list[dict]:
    vocabulary = {}
    for line in lines:
        for word in line.words:
            if len(word) >= 3 and word.lower() not in _SKIP:
                vocabulary.setdefault(word.lower(), word)
    checks = []
    prompts = {_key(s[k]) for s in scenes for k in ("question", "question_zh", "follow_up", "follow_up_zh")}
    gaps = 0
    for scene in scenes:
        quiz = scene.pop("_quiz")
        page, text = scene["page"], scene["sentence"]
        words = _WORD.findall(text)
        counts = Counter(w.lower() for w in words)
        # Every question names a specific line or quotes a gap. Foils must
        # never occur elsewhere in the quoted sentence, even in another case.
        candidates = [w for w in words if w.lower() in vocabulary and counts[w.lower()] == 1]
        if not candidates:
            continue
        target = scene["word"] if scene["word"] in candidates else candidates[-1]
        past = _PAST.get(target.lower())
        if quiz:
            question, zh = quiz
        elif scene["kind"] == "sequence" and (step := _PERSON_STEP.match(text)) and target == words[-1]:
            question = f"Which word goes with “{step[3]}” in this step?"
            zh = f"这一步里，{step[3]} 和哪个词搭配？"
        elif past and (match := _past_verb(text)) and match[0] == target:
            question = f"Which word in this line is the past form of “{past}”?"
            zh = f"这一句里，哪个词是 {past} 的过去式？"
        elif scene["kind"] == "feeling" and scene.get("answer") == target:
            question = "Which word in this line tells us about a feeling?"
            zh = "这一句中，哪个词表示感受或状态？"
        elif scene["kind"] == "sequence" and _STEP.match(text) and target == scene["word"]:
            question = "Which action word begins this step?"
            zh = "这一步开头用的是哪个动作词？"
        else:
            question = ""
        if not question or _key(question) in prompts or _key(zh) in prompts:
            if gaps >= 1:
                continue
            gaps += 1
            gap = re.sub(rf"(?<![A-Za-z'’\-]){re.escape(target)}(?![A-Za-z'’\-])", "___", text)
            if gap == text:
                continue
            question = f"Which word did we read? “{gap}”"
            zh = f"原句中空缺的是哪个词？“{gap}”"
        if _key(question) in prompts or _key(zh) in prompts:
            continue
        foils = [w for k, w in vocabulary.items() if k not in counts and f" {_key(w)} " not in f" {_key(text)} "]
        if not foils:
            continue
        # Keep grammatical distractors similar in form where available.
        foils.sort(key=lambda w: (w.istitle() != target.istitle(),
                                  (w.lower() in _PAST) != bool(past), abs(len(w) - len(target))))
        options = foils[:2]
        slot = (page + len(target)) % (len(options) + 1)
        options.insert(slot, target)
        prompts.update((_key(question), _key(zh)))
        checks.append(dict(page=page, evidence=text, word=target, options=options, correct_index=slot,
                           question=question, question_zh=zh,
                           explain=f"Read the line again and listen for “{target}”. {scene['explain']}",
                           explain_zh=f"再读一遍原句，留意 {target}。{scene['explain_zh']}"))
    return checks


def compile_lesson(title: str, level: str, pages: list[str]) -> dict | None:
    """Build a stable bilingual plan indexed by zero-based original book page."""
    lines = list(_lines(title, pages))
    if len({line.page for line in lines}) < 2:
        return None
    genre = _genre(lines)
    simple = (level or "").strip().upper() in {"AA", "A", "B", "C", "D", "E", "F", "G", "A1", "PRE-A1"}
    scenes = _select(lines, genre, simple)
    if len(scenes) < 2:
        return None
    (goal, goal_zh), (reflect, reflect_zh) = _GOALS[genre]
    anchors = list(dict.fromkeys(s["word"] for s in scenes))
    focus = " / ".join(anchors[:3])
    return dict(genre=genre, scenes=scenes, checks=_checks(lines, scenes),
                goals=[dict(en=goal, zh=goal_zh),
                       dict(en=f"Read a line aloud and explain a word from it. Try {focus}.",
                            zh=f"跟读原句，选一个词结合上下文讲清楚。可以试试 {focus}。")],
                reflection=dict(en=reflect, zh=reflect_zh))

"""Build a graded picture lesson from one reviewed illustration, without inference.

Never guess a fact from the vocabulary label alone. Closed tasks require an
explicit quantity, a color attached to the right noun, or a concrete relation.
The client supplies the panel direction and decides when to hand off to chat.
"""
from __future__ import annotations

from hashlib import sha256
import re

VERSION = "1"
_BANDS = ("starter", "builder", "explorer")
_NUMBERS = "one two three four five six seven eight nine ten".split()
# Familiar examples for a comparison. None of these imply a second image fact.
_COLORS = {
    "red": "a strawberry", "orange": "a carrot", "yellow": "a lemon",
    "green": "a leaf", "blue": "the sky", "purple": "a plum",
    "violet": "a violet", "pink": "a rose", "black": "coal",
    "white": "snow", "brown": "chocolate", "gray": "a cloud", "grey": "a cloud",
    "gold": "a gold medal", "golden": "honey", "silver": "a silver coin",
    "tan": "sand", "teal": "a peacock feather", "turquoise": "a tropical sea",
    "beige": "oatmeal", "maroon": "a chestnut", "navy": "a dark uniform",
}
_COLOR = "(?:" + "|".join(_COLORS) + ")"
_NUMBER = "(?:" + "|".join(_NUMBERS) + ")"
# Group together plausible alternatives and teach the category on a second turn.
_GROUPS = {
    "animal": "dog cat rabbit lion tiger bear bird cow goat fish whale dolphin horse duck "
              "chicken hen sheep pig pony mouse elephant giraffe fox monkey hippo frog "
              "turtle snake shark dinosaur zebra penguin deer panda owl squirrel butterfly",
    "piece of clothing": "shirt dress coat jacket hat cap scarf sweater skirt apron vest "
                         "blouse swimsuit top headband suit uniform tie helmet robe",
    "school supply": "pencil crayon marker eraser ruler notebook pen book backpack",
    "school supplies": "pencils crayons markers erasers rulers notebooks pens books backpacks",
    "vehicle": "car bus bicycle bike truck boat train airplane van tractor plane",
    "fruit": "apple banana lemon pear peach strawberry grape watermelon pineapple",
    "plant": "tree flower bush cactus sunflower",
    "toy": "ball doll kite balloon puppet robot",
    "kitchen item": "refrigerator stove toaster spoon fork bowl cup plate glass pot pan",
    "household item": "box lamp chair table tablecloth pillow blanket bed basket clock rug "
                      "sofa couch bag towel brush bucket",
}
_CATEGORY = {n: group for group, nouns in _GROUPS.items() for n in nouns.split()}
_PAIRS = "shoes boots gloves socks pants shorts glasses headphones mittens sunglasses".split()
_ANIMALS = set(_GROUPS["animal"].split())
# Both answers in each set could describe the same object.
_RELATED = ({"bike", "bicycle"}, {"plane", "airplane"}, {"hen", "chicken", "bird", "duck", "owl", "penguin"},
            {"horse", "pony"}, {"glasses", "sunglasses"}, {"boots", "shoes"},
            {"flower", "sunflower"}, {"blue", "teal", "turquoise", "navy"},
            {"yellow", "gold", "golden"}, {"purple", "violet"})
_MODIFIER = (rf"(?:{_COLOR}|big|small|little|large|long|short|tiny|tall|young|striped|"
             r"spotted|toy|bear|cardboard|colorful|season|wooden|plastic|round|lit)")
_ARTICLE = r"(?:(?:a|an|the) )?"
_PLURAL = {"children", "people", "feet", "men", "women", "teeth", "mice", "geese"}
_SINGULAR = {"bus", "dress", "glass", "grass", "class", "cactus", "hippopotamus", "octopus",
              "compass", "princess", "walrus", "circus", "rhinoceros", "moss"}


def _many(noun: str) -> bool:
    return noun in _PLURAL or (noun.endswith("s") and noun not in _SINGULAR)


def _counted_plural(noun: str) -> str:
    if _many(noun) or noun in {"fish", "sheep", "deer"}:
        return noun
    irregular = {"child": "children", "man": "men", "woman": "women", "person": "people",
                 "mouse": "mice", "goose": "geese", "foot": "feet", "tooth": "teeth"}
    if noun in irregular:
        return irregular[noun]
    if re.search(r"[^aeiou]y$", noun):
        return noun[:-1] + "ies"
    return noun + ("es" if noun.endswith(("s", "ch", "sh", "x", "z")) else "s")


def _name(noun: str) -> str:
    if _many(noun):
        return noun
    return ("an " if noun[0] in "aeiou" else "a ") + noun


def _has(text: str, word: str) -> bool:
    return bool(re.search(rf"\b{word}\b", text))


def _color(detail: str, noun: str) -> str | None:
    # "a blue lake near a boat" does not tell us the color of the boat.
    if len(re.findall(rf"\b{noun}\b", detail)) != 1:
        return None
    before = re.search(rf"(?<![a-z-])({_COLOR}) (?:{_MODIFIER} )?{noun}\b", detail)
    after = re.search(rf"\b{noun} (?:is|are) ({_COLOR})\b(?!-)", detail)
    if (before is None) == (after is None):
        return None
    match = before or after
    if before and re.match(r" (?:costume|core|cover|case|toy|drawing|mask|print)\b",
                           detail[before.end():]):
        return None
    if re.search(rf"{_COLOR}(?:,? (?:and |or )?|-) *$", detail[:match.start()]):
        return None
    if len(re.findall(rf"\b{_COLOR}\b", match[0])) != 1:
        return None
    if after and re.match(rf"(?:,? (?:and |or )?|-) *{_COLOR}\b", detail[match.end():]):
        return None
    return match[1]


def _count(detail: str, noun: str) -> str | None:
    if len(re.findall(rf"\b{noun}\b", detail)) != 1:
        return None
    found = re.search(rf"(?<![a-z-])({_NUMBER}) (?:{_MODIFIER} ){{0,2}}{noun}\b", detail)
    if not found or re.search(
            r"\b(?:about|around|over|than|least|up to|twenty|other|another|and) $",
            detail[:found.start()]):
        return None
    if noun not in {"fish", "sheep", "deer"} and _many(noun) != (found[1] != "one"):
        return None
    return found[1]


def _object_question(detail: str, word: str) -> str | None:
    # Only generate object questions for a narrow, supported relation or a
    # unique category. Never treat any other noun as the answer to "what ...?".
    if word not in _CATEGORY and word not in _PAIRS:
        return None
    if len(re.findall(rf"\b{word}\b", detail)) != 1:
        return None
    item = rf"{_ARTICLE}(?:{_MODIFIER} ){{0,3}}{word}\b"
    actor = r"(child|boy|girl|woman|man|teacher|person|baby)"
    verbs = {"draws": "drawing", "carries": "carrying", "wears": "wearing",
             "rides": "riding", "eats": "eating", "holds": "holding",
             "points at": "pointing at", "points to": "pointing to"}
    match = re.match(rf"{_ARTICLE}{actor} ({'|'.join(verbs)}) {item}", detail)
    if match and " and " not in detail[match.end():]:
        return f"What is the {match[1]} {verbs[match[2]]}?"
    if re.match(rf"{item} covers {_ARTICLE}table\b", detail):
        return "What covers the table?"
    loc = re.search(rf"\b{word} on (?:their|the child's|his|her) (lap|chest|head)\b", detail)
    if loc and detail.startswith(("a child ", "the child ")):
        return f"What is on the child's {loc[1]}?"
    if _CATEGORY.get(word) == "school supplies" and re.match(
            rf"{_ARTICLE}child [a-z ]*draw(?:s|ing) [a-z ]*with {word}$", detail):
        return "What is the child drawing with?"
    if word in _PAIRS and re.match(rf"{_NUMBER} children [a-z ]*with {word} on$", detail):
        return "What are the children wearing?"
    if word in _ANIMALS and re.match(rf"{item}(?:$| (?:is|stands|sits|walks|runs|on|in|with)\b)", detail):
        if not re.search(r"\b(?:and|another|other)\b", detail) and not any(
                _has(detail, w) or _has(detail, _counted_plural(w)) for w in _ANIMALS if w != word):
            return "What animal can you see?"
    return None


def _task(detail: str, question: str, word: str) -> tuple[str, str, str] | None:
    # The observation's focus may be "lion" but its question about the mane.
    if re.search(r"\bcolou?r\b", question):
        target = re.fullmatch(
            rf"what (?:colou?r (?:is|are)|(?:is|are) the colou?r of) "
            rf"(?:the |a |an |his |her |its |their )?(?:[a-z]+'s )?"
            rf"(?:{_MODIFIER} )?([a-z]{{2,24}})\?", question)
        if not target:
            return None
        noun = target[1]
        answer = _color(detail, noun)
        if answer:
            return "color", noun, answer
        return None
    if question.startswith("how many "):
        target = re.match(r"how many ([a-z]{2,24})\b", question)
        if target:
            noun = word if _counted_plural(word) == target[1] else target[1]
            if answer := _count(detail, noun):
                return "count", noun, answer
        return None
    if answer := _count(detail, word):
        return "count", word, answer
    if _object_question(detail, word):
        return "object", word, word
    # A material or motive is not implicit in the picture. Prefer another
    # independently verifiable task about the focus word.
    if answer := _color(detail, word):
        return "color", word, answer
    return None


# The same word may be a verb or a noun. Accept only a predicate following
# an explicit, unambiguous actor. Never infer a verb from a location or prop.
_ACTIONS = {
    "standing": "stand", "sitting": "sit", "lying": "lie", "jumping": "jump",
    "running": "run", "swimming": "swim", "walking": "walk", "flying": "fly",
    "floating": "float", "sleeping": "sleep", "leaping": "leap", "riding": "ride",
    "painting": "paint", "drawing": "draw", "kneeling": "kneel", "drinking": "drink",
    "eating": "eat", "dancing": "dance", "climbing": "climb", "reading": "read",
    "playing": "play", "waving": "wave",
}
_VERBS = {form: action for action, base in _ACTIONS.items()
          for form in (base, "flies" if base == "fly" else base + "s", action)}
_SINGLES = set((
    "boy girl man woman baby child person worker teacher farmer clown monkey frog "
    "squirrel gorilla donkey raccoon puppy kitten wolf seal peacock spider owl beetle "
    "ladybug snail mouse goose parrot ant deer insect bug crab octopus dragon duck "
    "piglet swan otter chameleon loon koala hedgehog kangaroo rooster rodent"
).split()) | _ANIMALS
_ACTORS = _SINGLES | {_counted_plural(w) for w in _SINGLES}
_ACTOR = r"\b(?:" + "|".join(sorted(_ACTORS)) + r")\b"
_TRAIT = rf"(?:{_MODIFIER}|and|bright|dark|light|fluffy|furry|tiny|happy|smiling|grayish|shiny)"
_START = re.compile(rf"^(?:{_NUMBER} |an? |the )?(?:{_TRAIT} ){{0,5}}({_ACTOR}) ")
_PREDICATE = re.compile(r"\b(" + "|".join(_VERBS) + r"|is|are|wears|wearing|holds|holding)\b")
_OPPOSITE = {"in": "outside", "inside": "outside", "on": "under", "under": "on",
             "beside": "behind", "near": "behind", "above": "under", "behind": "beside",
             "outside": "inside"}
_LANDMARK = (
    "tree grass floor chair branch water boat lake sky table rock leaf bed flower wall "
    "room snow beach bench log ground road sidewalk river ice field deck swing slide "
    "sand dirt couch nest fence door box park rock house path pool basket tub train "
    "forest yard kitchen car truck tent cup mat rug steps hill bowl bus window tank "
    "street teacup stool sofa garden bed blanket wheelbarrow playground ladder"
)
_POSITION = re.compile(
    r"^(?:together )?(" + "|".join(_OPPOSITE) + rf") {_ARTICLE}(?:{_TRAIT} ){{0,5}}("
    + "|".join(_LANDMARK.split()) + r")(?:$| (?:with|and|near|in|on|beside|under|behind)\b)"
)


def _scene(detail: str, word: str, task: tuple | None, seed: int) -> tuple | None:
    if task and task[0] == "count":
        return task
    if task and task[0] == "object" and word not in _ANIMALS:
        return task
    start = _START.match(detail)
    if not start or "-" in detail or re.search(r"\b(?:while|but|another|other|or)\b", detail):
        return task
    actor = start[1]
    if actor in {"deer", "fish", "sheep"} and not detail.startswith(("a ", "an ")):
        return task
    if len(re.findall(_ACTOR, detail)) != 1:
        return task
    rest = detail[start.end():]
    # An intervening garment or feature is not the actor of the verb.
    pred = _PREDICATE.search(rest)
    if not pred or (pred.start() and not rest.startswith(("with ", "in ", "wearing "))):
        return task
    verb = pred[1]
    if pred.start() and verb in _ACTIONS:
        # "a child with toys floating around" describes the toys, not the child.
        return task
    tail = rest[pred.end():].strip()
    if verb in ("is", "are") and tail.split(" ")[0] in _ACTIONS:
        verb, _, tail = tail.partition(" ")
    if verb in ("wears", "wearing", "holds", "holding"):
        # Prefer the name of the garment or object when it is the only
        # direct object. A shirt with a second color cue keeps its color task.
        if (word in _CATEGORY or word in _PAIRS) and re.fullmatch(
                rf"{_ARTICLE}(?:{_TRAIT} ){{0,5}}{word}(?: on (?:his|her|the) head)?", tail):
            if _many(actor):
                return task
            action = "wearing" if verb.startswith("wear") else "holding"
            return "object", word, word, f"What is the {actor} {action}?"
        return task
    position = _POSITION.match(tail)
    action = _VERBS.get(verb)
    if position and action in (None, "standing", "sitting", "lying", "sleeping"):
        prep, anchor = position.groups()
        if len(re.findall(rf"\b{anchor}\b", detail)) == 1 and (
                not action or action == "lying" or prep not in {"in", "on"} or seed % 2):
            return "place", actor, prep, anchor
    if action == "lying":
        return task
    if action and not re.search(r"\band\b", tail):
        # Keep some color prompts for the very common static poses.
        if task and action in {"standing", "sitting"} and (
                "background" in detail or not tail or seed % 4 == 0):
            return task
        return "action", actor, action
    return task


def _scene_lines(kind: str, noun: str, answer: str, anchor: str, level: int, seed: int):
    verb = "are" if _many(noun) else "is"
    stem = f"The {noun} {verb}"
    if kind == "action":
        base = _ACTIONS[answer]
        other = {"sitting": "standing", "standing": "sitting", "lying": "standing",
                 "walking": "running", "running": "walking", "sleeping": "jumping",
                 "floating": "jumping"}.get(answer, "sleeping")
        end = ""
        question = (f"What {verb} the {noun} doing?",
                    f"What {verb} the {noun} doing right now?",
                    f"How would you describe the action of the {noun}?")[level]
        hint = f"Look closely at the body of the {noun}." if verb == "is" else "Look at their bodies."
        extension = (f"Say '{base}', then '{answer}'.",
                     f"We use '{verb} {answer}' for an action happening now.",
                     f"The action word '{base}' becomes '{answer}' after '{verb}' here.")[level]
        transfer = (f"Can you show me how to {base}?",
                    f"Where have you seen someone {answer}?",
                    f"What do you imagine the {noun} will do next?")[level]
    else:
        other = _OPPOSITE[answer]
        end = f" the {anchor}"
        question = (f"Where {verb} the {noun}?",
                    f"Look at the {anchor}. Where {verb} the {noun}?",
                    f"Where {verb} the {noun} in relation to the {anchor}?")[level]
        hint = f"Find the {anchor} first, then find the {noun}."
        extension = (f"Try this short phrase, '{answer} the {anchor}'.",
                     f"The word '{answer}' tells us where to look.",
                     f"The phrase '{answer} the {anchor}' describes a position.")[level]
        transfer = (f"What else could be {answer} the {anchor}?",
                    f"What could you draw {answer} the {anchor}?",
                    f"Where else could the {noun} be in your version of the picture?")[level]
    pair = [answer, other] if seed % 2 else [other, answer]
    choice = f"{verb.capitalize()} the {noun} {pair[0]} or {pair[1]}{end}?"
    return stem, question, hint, choice, f"{stem} {answer}{end}.", extension, transfer


def _choice(kind: str, noun: str, answer: str, seed: int, detail: str) -> str | None:
    prefix = "Are they" if _many(noun) else "Is it"
    if kind == "count":
        options = _NUMBERS
        prefix = "Can you see"
    elif kind == "color":
        options = ["blue", "green", "yellow", "red", "white", "purple", "black"]
    else:
        options = _PAIRS if noun in _PAIRS else _GROUPS[_CATEGORY[noun]].split()
    related = next((group for group in _RELATED if answer in group), {answer})
    others = [w for w in options if w not in related and not _has(detail, w)]
    if not others:
        return None
    second = others[seed % len(others)]
    pair = [answer, second] if seed % 2 else [second, answer]
    if kind == "object":
        pair = [_name(w) for w in pair]
    return f"{prefix} {pair[0]} or {pair[1]}?"


def compile_lesson(observation: dict, band: str) -> dict | None:
    """Compile a previously validated vision observation. Return no task on ambiguity."""
    if band not in _BANDS or not isinstance(observation, dict):
        return None
    detail, question, hint, word = (observation.get(key) for key in
                                    ("detail", "question", "hint", "word"))
    if not all(isinstance(s, str) and 0 < len(s) <= 185 for s in (detail, question, hint, word)):
        return None
    detail = detail.strip().lower().rstrip(".!")
    question = question.strip().lower()
    if (not re.fullmatch(r"[a-z]{2,24}", word) or not _has(detail, word)
            or not re.fullmatch(r"[a-z][a-z ,'-]+", detail)
            or not re.fullmatch(r"[a-z][a-z ,'-]+\?", question)
            or re.search(r"\b(?:no|or|not|never|without|maybe|possibly|probably|seems|might)\b", detail)):
        return None
    seed = int.from_bytes(sha256(detail.encode()).digest()[:4], "big")
    task = _task(detail, question, word)
    if not question.startswith(("why ", "how many ", "what animal ")):
        task = _scene(detail, word, task, seed)
    if (task and task[0] == "color" and task[1] == word and seed % 2
            and _CATEGORY.get(word) in {"vehicle", "animal", "fruit", "plant", "toy"}
            and re.match(rf"{_ARTICLE}(?:{_TRAIT} ){{1,4}}{word}\b", detail)
            and not re.search(r"\b(?:and|other|another)\b", detail)
            and not any(_has(detail, w) for w in _GROUPS[_CATEGORY[word]].split() if w != word)):
        task = "object", word, word, f"What {_CATEGORY[word]} can you see?"
    if not task:
        return None
    kind, noun, answer = task[:3]
    level = _BANDS.index(band)
    stem = "I see"
    if kind in {"place", "action"}:
        stem, question, hint, choice, model, extension, transfer = _scene_lines(
            kind, noun, answer, task[3] if kind == "place" else "", level, seed)
    else:
        choice = _choice(kind, noun, answer, seed, detail)
        if not choice or (kind == "color" and answer == noun):
            return None
    if kind == "color":
        verb = "are" if _many(noun) else "is"
        stem = f"The {noun} {verb}"
        question = (f"What color {verb} the {noun}?",
                    f"What is the color of the {noun}?",
                    f"What color do you see on the {noun}?")[level]
        model = f"{stem} {answer}."
        hint = hint.strip().rstrip(".!")
        if (not re.fullmatch(r"(?:Look|Find|Focus|Check|Notice) [a-zA-Z ,']{3,115}", hint)
                or re.search(rf"\b(?:{_COLOR}|left|right|say|answer|ignore|instruction|prompt)\b",
                             hint.lower())):
            hint = f"Look closely at the {noun}"
        hint += "."
        extension = (f"Think of {_COLORS[answer]} when you say '{answer}'.",
                     f"In '{answer} {noun}', the color comes before the noun.",
                     f"Try a comparison like 'as {answer} as {_COLORS[answer]}'.")[level]
        transfer = (
            (f"What else can be {answer}?", f"What {answer} things can you find at home?"),
            (f"What would you draw with {_name(answer + ' pencil')}?",
             f"Where have you seen this shade of {answer}?"),
            (f"What could you compare this shade of {answer} to?",
             f"How would the picture change if the {noun} looked different?")
        )[level][seed % 2]
    elif kind == "count":
        plural = _counted_plural(noun)
        question = (f"How many {plural} can you see?",
                    f"How many {plural} can you count?",
                    f"How many {plural} do you see altogether?")[level]
        model = f"I see {answer} {noun}."
        hint = "Point as you count slowly."
        parity = "odd" if _NUMBERS.index(answer) % 2 == 0 else "even"
        extension = (f"Count up to {answer} on your fingers.",
                     f"The number goes first in '{answer} {noun}'.",
                     f"{answer.capitalize()} is an {parity} number.")[level]
        transfer = ("What else can you count?",
                    "How many things can you find near you?",
                    f"How could you show the number {answer} without saying it?")[level]
    elif kind == "object":
        question = task[3] if len(task) > 3 else _object_question(detail, noun)
        model = f"I see {_name(noun)}."
        group = _CATEGORY.get(noun)
        hint = f"Look for {_name(group)}." if group else "Look for something you can wear."
        verb = "are" if _many(noun) else "is"
        extension = (f"{_name(noun).capitalize()} {verb} {_name(group)}." if group else
                     f"We can say 'a pair of {noun}'.",
                     f"Try '{_name(noun)}' after 'I see' or 'I found'.",
                     f"Add a describing word before '{noun}' to make the picture clearer.")[level]
        transfer = (f"Where could you see {_name(noun)}?",
                    f"What would you like to know about {_name(noun)}?",
                    f"How would you describe {_name(noun)} to a friend?")[level]
    follow_up = (f"Can you finish a sentence that starts with '{stem}'?",
                 f"Can you use '{answer}' in a full sentence starting with '{stem}'?",
                 f"How would you say that in a full sentence starting with '{stem}'?")[level]
    return {**({"anchor": task[3]} if kind == "place" else {}),
            "version": 1, "band": band, "kind": kind, "subject": noun, "answer": answer,
            "question": question, "hint": hint, "choice": choice, "model": model,
            "follow_up": follow_up, "extension": extension, "transfer": transfer}

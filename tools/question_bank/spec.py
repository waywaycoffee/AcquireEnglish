"""Expected exam shape for KET, PET and FCE.

Transcribed by hand from ``cambridge_catalog.dart`` so that a parser bug cannot
become its own expected value. ``catalog_audit`` re-reads the Dart source and
fails when the two drift apart.

Part totals: KET 14, PET 16, FCE 17 = 47 parts.
"""

from dataclasses import dataclass

READING = "reading"
WRITING = "writing"
LISTENING = "listening"
SPEAKING = "speaking"
GRAMMAR = "grammar"

FOCUSES = (READING, WRITING, LISTENING, SPEAKING, GRAMMAR)

# mode is the app's answer mode: 0 = single-word gap, n>0 = n-way choice,
# -1 = writing task, -2 = speaking task. ``None`` means "decided by focus".
MODE_GAP = 0
MODE_WRITING = -1
MODE_SPEAKING = -2


@dataclass(frozen=True)
class PartSpec:
    index: int
    title: str
    focus: str
    questions: int
    choices: int = 0
    # Some parts change width from paper to paper: B2 First Part 7 matches into
    # however many text sections the passage is split into (4 or 5 in the
    # samples). ``choices`` is then the common case, this is the full set.
    allowed_choices: tuple[int, ...] = ()

    @property
    def choice_set(self) -> tuple[int, ...]:
        if self.allowed_choices:
            return self.allowed_choices
        return (self.choices,) if self.choices else ()

    @property
    def is_choice(self) -> bool:
        return self.choices > 0

    @property
    def mode(self) -> int:
        if self.focus == WRITING:
            return MODE_WRITING
        if self.focus == SPEAKING:
            return MODE_SPEAKING
        return self.choices


@dataclass(frozen=True)
class PaperSpec:
    index: int
    title: str
    minutes: int
    parts: tuple[PartSpec, ...]

    @property
    def question_count(self) -> int:
        return sum(part.questions for part in self.parts)

    @property
    def has_audio(self) -> bool:
        return any(part.focus == LISTENING for part in self.parts)

    @property
    def objective_questions(self) -> int:
        return sum(
            part.questions for part in self.parts if part.mode >= 0
        )


@dataclass(frozen=True)
class LevelSpec:
    id: str
    code: str
    cefr: str
    set_count: int
    papers: tuple[PaperSpec, ...]

    @property
    def part_count(self) -> int:
        return sum(len(paper.parts) for paper in self.papers)

    @property
    def objective_questions(self) -> int:
        return sum(paper.objective_questions for paper in self.papers)

    def codes(self) -> list[str]:
        """Published set ids, matching tools.cambridge.papers naming."""
        return [self.id if i == 1 else f"{self.id}{i}"
                for i in range(1, self.set_count + 1)]


def _parts(choices: tuple, *rows) -> tuple[PartSpec, ...]:
    """``choices`` is the public Cambridge answer width, one entry per row.

    An entry may be a tuple for parts whose option count differs between
    papers; the first number is the common case.
    """
    if len(choices) != len(rows):
        raise ValueError("choices/rows length mismatch")
    parts = []
    for i, (title, focus, questions) in enumerate(rows, start=1):
        width = choices[i - 1]
        if isinstance(width, tuple):
            parts.append(PartSpec(index=i, title=title, focus=focus,
                                  questions=questions, choices=width[0],
                                  allowed_choices=tuple(width)))
        else:
            parts.append(PartSpec(index=i, title=title, focus=focus,
                                  questions=questions, choices=width))
    return tuple(parts)


KET = LevelSpec(
    id="ket",
    code="KET",
    cefr="A2",
    set_count=6,
    papers=(
        PaperSpec(
            index=1,
            title="阅读与写作",
            minutes=60,
            parts=_parts(
                (3, 3, 3, 3, 0, 0, 0),
                ("Part 1 短文选择", READING, 6),
                ("Part 2 信息匹配", READING, 7),
                ("Part 3 长文选择", READING, 5),
                ("Part 4 选择填空", GRAMMAR, 6),
                ("Part 5 开放填空", GRAMMAR, 6),
                ("Part 6 短信或邮件", WRITING, 1),
                ("Part 7 看图写故事", WRITING, 1),
            ),
        ),
        PaperSpec(
            index=2,
            title="听力",
            minutes=30,
            parts=_parts(
                (3, 0, 3, 3, 8),
                ("Part 1 听对话选图", LISTENING, 5),
                ("Part 2 听独白填空", LISTENING, 5),
                ("Part 3 长对话选择", LISTENING, 5),
                ("Part 4 短篇主旨", LISTENING, 5),
                ("Part 5 信息匹配", LISTENING, 5),
            ),
        ),
        PaperSpec(
            index=3,
            title="口语",
            minutes=10,
            parts=_parts(
                (0, 0),
                ("Part 1 问答", SPEAKING, 0),
                ("Part 2 看图讨论", SPEAKING, 0),
            ),
        ),
    ),
)

PET = LevelSpec(
    id="pet",
    code="PET",
    cefr="B1",
    set_count=6,
    papers=(
        PaperSpec(
            index=1,
            title="阅读",
            minutes=45,
            parts=_parts(
                (3, 8, 4, 8, 4, 0),
                ("Part 1 短文选择", READING, 5),
                ("Part 2 人物匹配", READING, 5),
                ("Part 3 长文选择", READING, 5),
                ("Part 4 句子还原", READING, 5),
                ("Part 5 选择填空", GRAMMAR, 6),
                ("Part 6 开放填空", GRAMMAR, 6),
            ),
        ),
        PaperSpec(
            index=2,
            title="写作",
            minutes=45,
            parts=_parts(
                (0, 0),
                ("Part 1 回邮件", WRITING, 1),
                ("Part 2 文章或故事", WRITING, 1),
            ),
        ),
        PaperSpec(
            index=3,
            title="听力",
            minutes=30,
            parts=_parts(
                (3, 3, 0, 3),
                ("Part 1 短录音选图", LISTENING, 7),
                ("Part 2 短对话选择", LISTENING, 6),
                ("Part 3 独白填空", LISTENING, 6),
                ("Part 4 对话选择", LISTENING, 6),
            ),
        ),
        PaperSpec(
            index=4,
            title="口语",
            minutes=12,
            parts=_parts(
                (0, 0, 0, 0),
                ("Part 1 与考官交谈", SPEAKING, 0),
                ("Part 2 描述照片", SPEAKING, 0),
                ("Part 3 看图讨论", SPEAKING, 0),
                ("Part 4 延伸讨论", SPEAKING, 0),
            ),
        ),
    ),
)

FCE = LevelSpec(
    id="fce",
    code="FCE",
    cefr="B2",
    set_count=4,
    papers=(
        PaperSpec(
            index=1,
            title="阅读与语言运用",
            minutes=75,
            parts=_parts(
                (4, 0, 0, 0, 4, 7, (4, 5, 6)),
                ("Part 1 选择型完形", GRAMMAR, 8),
                ("Part 2 开放完形", GRAMMAR, 8),
                ("Part 3 词形转换", GRAMMAR, 8),
                ("Part 4 关键词改写", GRAMMAR, 6),
                ("Part 5 长文选择", READING, 6),
                ("Part 6 句子还原", READING, 6),
                ("Part 7 多项匹配", READING, 10),
            ),
        ),
        PaperSpec(
            index=2,
            title="写作",
            minutes=80,
            parts=_parts(
                (0, 0),
                ("Part 1 议论文", WRITING, 1),
                ("Part 2 选做", WRITING, 1),
            ),
        ),
        PaperSpec(
            index=3,
            title="听力",
            minutes=40,
            parts=_parts(
                (3, 0, 8, 3),
                ("Part 1 短篇选择", LISTENING, 8),
                ("Part 2 句子填空", LISTENING, 10),
                ("Part 3 多人匹配", LISTENING, 5),
                ("Part 4 访谈选择", LISTENING, 7),
            ),
        ),
        PaperSpec(
            index=4,
            title="口语",
            minutes=14,
            parts=_parts(
                (0, 0, 0, 0),
                ("Part 1 面试", SPEAKING, 0),
                ("Part 2 对比照片", SPEAKING, 0),
                ("Part 3 协作任务", SPEAKING, 0),
                ("Part 4 深入讨论", SPEAKING, 0),
            ),
        ),
    ),
)

LEVELS = {"ket": KET, "pet": PET, "fce": FCE}

TOTAL_PARTS = sum(level.part_count for level in LEVELS.values())

# Listening answers are keyed one letter per item; Cambridge never uses a true
# two-way choice, so every choice part offers at least three options.
MIN_CHOICES = 3
# The app refuses papers above two hours; KET reading & writing is the longest
# at 60 minutes and every other paper is shorter.
MAX_MINUTES = 120


def level(level_id: str) -> LevelSpec:
    try:
        return LEVELS[level_id]
    except KeyError:  # pragma: no cover - caller bug
        raise ValueError(f"unknown level {level_id!r}") from None


def part(level_id: str, paper_index: int, part_index: int) -> PartSpec:
    return level(level_id).papers[paper_index - 1].parts[part_index - 1]


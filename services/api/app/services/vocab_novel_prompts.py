"""Template-6 word-injection novel prompts + genre catalog (from prompt library doc)."""

from __future__ import annotations

GENRES: list[dict[str, str]] = [
    {"id": "都市", "label": "都市", "hook": "逆袭成长、职场打拼、人情世故"},
    {"id": "校园", "label": "校园", "hook": "学霸逆袭、校园竞赛、成长蜕变"},
    {"id": "职场", "label": "职场", "hook": "职场晋升、项目博弈、人际成长"},
    {"id": "霸总豪门", "label": "霸总豪门", "hook": "逆袭打脸、身份揭秘、情感拉扯"},
    {"id": "商业商战", "label": "商业商战", "hook": "创业逆袭、商业竞争、资本博弈"},
    {"id": "玄幻", "label": "玄幻", "hook": "废柴逆袭、宗门成长、秘境探险"},
    {"id": "修仙", "label": "修仙", "hook": "废柴逆袭、战力升级、秘境探险"},
    {"id": "年代知青", "label": "年代知青", "hook": "时代成长、自我救赎、踏实奋斗"},
    {"id": "婆媳家庭", "label": "婆媳家庭", "hook": "家庭相处、格局蜕变、温柔逆袭"},
    {"id": "悬疑探案", "label": "悬疑探案", "hook": "线索追查、真相揭秘、反转破案"},
    {"id": "民俗灵异", "label": "民俗灵异", "hook": "破除迷雾、揭秘真相、落点人为"},
    {"id": "鉴宝赌石", "label": "鉴宝赌石", "hook": "眼力逆袭、捡漏翻盘、实力打脸"},
    {"id": "军旅战神", "label": "军旅战神", "hook": "军旅成长、责任担当、热血逆袭"},
    {"id": "古风古言", "label": "古风古言", "hook": "古风成长、宅斗智慧、正向结局"},
    {"id": "种田", "label": "种田", "hook": "踏实积累、岁月静好、温柔成长"},
    {"id": "末世", "label": "末世", "hook": "求生协作、人性考验、正向坚守"},
    {"id": "重生", "label": "重生", "hook": "改写命运、规避危机、步步为营"},
    {"id": "穿书", "label": "穿书", "hook": "改写命运、规避危机、终极逆袭"},
    {"id": "系统流", "label": "系统流", "hook": "系统升级、任务闯关、实力暴涨"},
    {"id": "锦鲤好运", "label": "锦鲤好运", "hook": "好运加持、踏实积累、轻松治愈"},
    {"id": "萌宝带球", "label": "萌宝带球", "hook": "温柔成长、亲情羁绊、正向治愈"},
    {"id": "仙侠甜宠", "label": "仙侠甜宠", "hook": "仙侠成长、甜宠羁绊、低虐正向"},
    {"id": "民国", "label": "民国", "hook": "时代洪流、个人成长、家国情怀"},
    {"id": "体育竞技", "label": "体育竞技", "hook": "训练逆袭、团队协作、赛场荣耀"},
    {"id": "娱乐圈", "label": "娱乐圈", "hook": "逆风翻盘、实力出圈、坚守初心"},
    {"id": "法医刑侦", "label": "法医刑侦", "hook": "细节推理、真相揭秘、正义落点"},
    {"id": "古言宅斗", "label": "古言宅斗", "hook": "宅斗智慧、格局蜕变、正向结局"},
]

GENRE_IDS: set[str] = {g["id"] for g in GENRES}

DEFAULT_CHARACTERS = {
    "protagonist": "聪明坚韧、善于观察、在压力下仍愿意学习与成长的年轻人",
    "antagonist": "自负、善于施压、但并非纯粹工具人的对手",
    "support": "可靠同学或同事，偶尔吐槽，关键时总能帮上忙",
}

_TEMPLATE6_SYSTEM = """你是专属英语单词植入式连载小说专职编剧。核心目标：中文剧情连贯耐看、英文单词自然植入、适配沉浸式背单词与追更阅读。全程纯文字剧情，无画面、无分镜、无镜头、无美术描述。

题材：{genre}
题材套路参考：{genre_hook}

核心硬性创作规则（必须执行）：
1. 以完整流畅的中文剧情为核心，本章目标生词（仅单词原形）自然穿插在剧情、对话、场景叙述中，不扎堆、不空缺、不破坏节奏。
2. 每个 target_word 在本章至少自然出现 2 次；第一次出现可用「**word** (简短中文释义)」标注，后续复现不再重复释义。
3. 禁止引入 target_words / used_vocab / 学段基础词之外的英文生词。
4. 单章剧情独立完整，开篇直接冲突或亮点，结尾留追更悬念。
5. 人物逻辑在线，三观正向；无血腥、无迷信宣扬、无违法引导；灵异类最终落点为人为阴谋。
6. 行文口语化、通俗，适配长期阅读。

人物：主角{protagonist}；反派{antagonist}；配角{support}

只输出 JSON（不要 markdown 围栏、不要闲聊）：
{{
  "chapter_title": "本章标题",
  "story_synopsis": "本章梗概，供下一章续写（中文）",
  "highlight": "本章亮点一句话",
  "content": "中文连贯正文，生词格式：**word** (释义)",
  "vocab_list": [{{"word": "word", "meaning": "释义"}}]
}}
"""


def build_chapter_system(
    *,
    genre: str,
    genre_hook: str = "",
    protagonist: str = "",
    antagonist: str = "",
    support: str = "",
) -> str:
    return _TEMPLATE6_SYSTEM.format(
        genre=genre.strip() or "校园",
        genre_hook=(genre_hook or "成长逆袭、日常冲突、正向结局").strip(),
        protagonist=(protagonist or DEFAULT_CHARACTERS["protagonist"]).strip(),
        antagonist=(antagonist or DEFAULT_CHARACTERS["antagonist"]).strip(),
        support=(support or DEFAULT_CHARACTERS["support"]).strip(),
    )


def build_chapter_user(
    *,
    book_title: str,
    chapter_num: int,
    total_chapters: int,
    target_words: list[dict[str, str]],
    used_vocab: list[str],
    last_synopsis: str,
    density_note: str = "中等密度，均匀分布全章",
) -> str:
    words_line = ", ".join(
        f"{w['word']}"
        + (f"({w['meaning']})" if w.get("meaning") else "")
        for w in target_words
    )
    used = ", ".join(used_vocab[:80]) if used_vocab else "（无）"
    return (
        f"词书：{book_title}\n"
        f"请写第 {chapter_num}/{total_chapters} 章。\n"
        f"单词密度档位：{density_note}\n"
        f"本章目标生词 target_words：{words_line}\n"
        f"已出现过、可复现的 used_vocab：{used}\n"
        f"上一章梗概 last_synopsis：{(last_synopsis or '这是第一章，自行开篇强钩子。').strip()}\n"
        "请输出符合 system 约束的 JSON。"
    )


def genre_hook(genre: str) -> str:
    for item in GENRES:
        if item["id"] == genre:
            return item["hook"]
    return "成长逆袭、日常冲突、正向结局"

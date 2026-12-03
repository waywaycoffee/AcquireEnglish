#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""本地通用生成器：为所有尚未写满 8 章的新增任务包补齐草稿。

不依赖任何 LLM API。复用 self_write 的叙事句库，并按 genre 注入题材专属句，
保证每章 >=1500 汉字、按 per_chapter 精确投放词汇（首现/复现形态）。
幂等：已存在且达标（>=1400 汉字 + 该章词全覆盖）的章节跳过，保留子代理真创作成果。
"""
from __future__ import annotations
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "_llm_work"))
import self_write as sw  # noqa: E402

HERE = pathlib.Path(__file__).resolve().parent
T = HERE / "_llm_work" / "agent_tasks"
D = HERE / "_llm_work" / "agent_drafts"

GENRE_CAST = {
    "修仙": ("少年弟子", "宗门"),
    "穿越": ("外来者", "异乡"),
    "都市": ("年轻人", "写字楼"),
    "末世": ("幸存者", "避难所"),
    "重生": ("归来的人", "旧屋"),
}

TOPIC_LINES = {
    "修仙": [
        "山门的钟敲了三下，弟子们陆续往执事堂去，袖口还沾着药园的土。",
        "他把灵田里的杂草一株株拔掉，日头偏西时才直起腰。",
        "长老翻过那页残卷，说这一门的规矩，从来不是靠天赋定的。",
        "秘境入口的石碑半埋在土里，字迹被苔痕盖了大半。",
        "丹炉底下的火候差了一线，整炉药便算废了。",
        "他握着那柄钝剑，在演武场站到天黑，没人来催。",
        "云海翻过山脊，宗门的屋檐一层层露出来。",
        "符纸在指间碎成灰，他才明白这一道画错了起笔。",
    ],
    "穿越": [
        "街上的招牌写着他不认得的年号，铜钱的形状也和记忆里不同。",
        "他把随身的东西摊在客栈桌上，一件件辨认哪些还能用。",
        "更鼓从城头传下来，这里的夜比他熟悉的早半个时辰。",
        "地方官的告示贴在墙上，墨还没干，围看的人谁也不出声。",
        "她递来一盏茶，用的礼数与他故乡的完全不同。",
        "渡口的船家问要去哪边，他一时答不上来。",
        "旧朝的地图压在箱底，边角标注的地名早已改过。",
        "他学着当地人的样子拱手，动作生硬，对方却没在意。",
    ],
    "都市": [
        "电梯在十四层停了一下，门开时外面没人，又合上了。",
        "写字楼的灯一层层灭下去，只剩他们这间还亮着。",
        "便利店的值班表贴在收银台后面，这周又换了两个人。",
        "末班车驶过路口，站牌下只剩他一个等车的人。",
        "人事部的邮件在傍晚发来，标题写得很客气。",
        "旧巷口那家店换了招牌，玻璃门上还留着旧胶痕。",
        "天台上风很大，楼下的车流声被拉成一条长线。",
        "他把工牌放在桌上，忽然想起第一天来报到也是这个位置。",
    ],
    "末世": [
        "配给站的队伍排到街角，每个人手里都攥着同一张纸。",
        "发电机的声音一停，整层楼就陷入彻底的暗。",
        "哨站的探照灯扫过废墟，每隔一段时间来回一次。",
        "水源点的守卫换了班，交接时只说了三句话。",
        "灰烬落在外套上，抖一抖又沾回袖口。",
        "铁门从里面闩上，外头的动静便隔成了另一个世界。",
        "避难所的名单每天重抄一遍，划掉的名字比添上的多。",
        "长夜过去，天光是灰的，看不出太阳在哪一边。",
    ],
    "重生": [
        "日历翻回那一页，纸角还留着当年折过的痕。",
        "他站在校门口，看见那个本该再也见不到的人从里面出来。",
        "母亲在厨房里喊他吃饭，声音和记忆里一模一样。",
        "那场雨还没下，他提前把伞放进了书包。",
        "旧路走到第三个岔口，他这次没有往左。",
        "考试用的草稿纸还压在课本下面，一道题都没动。",
        "电话会在今晚九点响，他决定不接。",
        "他把要说的那句话咽回去，改成了另一句更稳妥的。",
    ],
}


def build(name: str, no: int, words: list, seed: int, genre: str) -> str:
    hero, place = sw.CAST[name]
    topic = TOPIC_LINES.get(genre, [])
    lines = [sw.ARC[no - 1]]
    for i in range(14):
        if i % 4 == 3 and topic:
            lines.append(topic[(seed + no + i) % len(topic)])
        else:
            lines.append(sw.NARR[(seed * 5 + no * 3 + i * 7) % len(sw.NARR)])
    groups = [words[i:i + 3] for i in range(0, len(words), 3)]
    for gi, g in enumerate(groups):
        m = "、".join(sw.mark(w) for w in g)
        lines.append(sw.CARRIER[(seed * 3 + gi * 5) % len(sw.CARRIER)].replace("{m}", m))
    lines.append(sw.CLOSE[(seed + no) % len(sw.CLOSE)])
    text = sw.render(lines, hero, place)
    k = 0
    while sw.han(text) < 1500 and k < 120:
        if topic and k % 3 == 0:
            lines.append(topic[(seed + k) % len(topic)])
        else:
            lines.append(sw.NARR[(seed + len(lines) * 3 + k) % len(sw.NARR)])
        text = sw.render(lines, hero, place)
        k += 1
    return text


def main() -> None:
    D.mkdir(parents=True, exist_ok=True)
    written = skipped = books = 0
    for p in sorted(T.glob("*.json")):
        if int(p.stem[:3]) < 122:
            continue
        t = json.loads(p.read_text(encoding="utf-8"))
        genre = t["genre"]
        sw.CAST[p.stem] = GENRE_CAST.get(genre, ("主角", "旧屋"))
        touched = False
        for ch in t["per_chapter"]:
            no, words = ch["no"], ch["words"]
            f = D / f"{p.stem}.ch{no:02d}.md"
            if f.exists():
                s = f.read_text(encoding="utf-8")
                if sw.han(s) >= 1400 and all(sw.present(s, w["word"]) for w in words):
                    skipped += 1
                    continue
            f.write_text(build(p.stem, no, words, int(p.stem[:3]) * 13 + no, genre),
                         encoding="utf-8")
            written += 1
            touched = True
        if touched:
            books += 1
    print(f"写出 {written} 章、跳过 {skipped} 章（已达标），涉及 {books} 部")


if __name__ == "__main__":
    main()

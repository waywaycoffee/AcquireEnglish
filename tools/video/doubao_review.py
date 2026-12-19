#!/usr/bin/env python3
"""用豆包（火山方舟 Ark）复核入库目录的「题材 / 技能 / 是否纯英语口播」判定，只出复核结果，不改 catalog。

在 API 服务器（ECS）上运行（读 services/api/.env 的 ARK_API_KEY）：

  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/video/doubao_review.py \
      --catalog /opt/acquireenglish/services/api/data/video_classified_catalog.json \
      --measured /tmp/measured_levels.json \
      --out /tmp/doubao_review.json

输出 JSON：{model, generated_at, total, items: {item_id: {primary_topic, secondary_topic,
skill_tag, is_english_oral, noise, confidence, reason, error?}}}
等级不由豆包判（A0–C2 只认字幕实测）；复核对象是散片，系列集（taxonomy 默认标签）跳过。
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path

import httpx

DEFAULT_BASE = "https://ark.cn-beijing.volces.com/api/v3"
DEFAULT_MODEL = "doubao-seed-2-1-pro-260915"
DEFAULT_ENV = Path("/opt/acquireenglish/services/api/.env")
DEFAULT_CATALOG = Path("/opt/acquireenglish/services/api/data/video_classified_catalog.json")

TOPICS = ("travel", "film", "gaming", "campus", "workplace", "tech", "daily_life")
SKILLS = ("oral_scene", "listening_explain", "shadowing", "chunks", "story_retell")
NOISE = ("合集", "直播回放", "中配", "非英语口播", "音乐MV", "低质感官")

SYSTEM_PROMPT = """你是 K12 英语学习 App「爱快英语」的视频入库审核员。给你一条 B 站/授权英语视频的标题、UP主、时长和英文字幕实测特征，请判断它该归入哪个栏目、什么技能标签，以及它是不是一条干净的英语口播学习视频。

栏目（7 选 1，可再给 1 个可选的次要栏目）：
- travel：旅行/旅游/机场/酒店/海关/签证/退税/问路等出行情景。
- film：电影、美剧、英剧、动画片、情景喜剧的片段或看剧学英语（老友记、绝望主妇等）。
- gaming：真实电子游戏内容（Minecraft/我的世界、Roblox、原神、塞尔达、荒野大镖客、GTA、生化危机、绝地求生等）里的英语解说/剧情。
- campus：校园/学科学习/英语知识教学：音标、发音、自然拼读、字母、语法、单词词汇、教材课本、雅思托福四六级、大学校园生活、儿童英语启蒙课程（如 Alphablocks、Big Muzzy）。
- workplace：职场/商务英语：面试、求职、办公室、会议、邮件、商务谈判、外贸、电话、BEC。
- tech：科技/科学科普：编程、计算机、AI、机器人、物理化学、太空、生物医学、TED-Ed 科普。
- daily_life：日常生活口语、情景对话、慢速英语、播客、英语听力/口语练习素材、儿歌、日常 vlog、故事；其他栏目都不合适时落这里。

技能标签（5 选 1）：
- shadowing：跟读/影子跟读/朗读模仿类（标题含「跟读/影子/Shadow/Repeat/朗读」）。
- chunks：单词/短语/高频句/每日一句/词汇速记类。
- listening_explain：有讲解、课程、教程、音标/语法讲解、TED 演讲、播客、听写。
- story_retell：影视剧情片段复述/旁白故事。
- oral_scene：情景对话、口语示范、采访、日常交流。

另外判断：
- is_english_oral：字幕内容是否为真实英语口播（false 表示字幕可疑、不是英语口播、纯音乐/BGM 等）。
- noise：从 ["合集","直播回放","中配","非英语口播","音乐MV","低质感官"] 里选，没有就给 []。「合集」= 多集/几百期/全N季打包的合集视频；「中配」= 中文配音；「非英语口播」= 不是英语口播；「音乐MV」= 纯歌曲 MV/歌词，不是教学。

只输出一个 JSON 对象，不要任何解释或 markdown：
{"primary_topic":"...","secondary_topic":null或"...","skill_tag":"...","is_english_oral":true,"noise":[],"confidence":0.0到1.0,"reason":"不超过30字的依据"}"""


def load_env(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if path.is_file():
        for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            out.setdefault(k.strip(), v.strip().strip('"').strip("'"))
    return out


def is_series_like(it: dict) -> bool:
    if it.get("series_id") or it.get("package_id"):
        return True
    title = (it.get("title") or "").strip()
    return re.match(r"^(bob|volka|ted|see & talk)\s*[:#]", title, flags=re.I) is not None


def build_user_prompt(it: dict, m: dict | None) -> str:
    m = m or {}
    lines = [
        f"标题：{it.get('title') or ''}",
        f"UP主/作者：{it.get('author') or ''}",
        f"时长秒：{it.get('duration_sec') or '未知'}",
        f"来源：{it.get('source') or ''}",
        f"当前规则标签：topic={','.join(it.get('topic_tags') or [])} skill={it.get('skill_tag')} level={it.get('level')}",
    ]
    if m:
        lines.append(
            "字幕实测："
            f"词数={m.get('word_count')} 词型={m.get('type_count')} "
            f"覆盖率={m.get('coverage')} 语速wpm={m.get('words_per_min')} 均句长={m.get('avg_words_per_cue')} "
            f"虚词占比={m.get('function_rate')} 疑问句比例={m.get('question_cue_rate')}"
        )
        toks = m.get("top_tokens") or []
        if toks:
            lines.append("字幕高频词：" + ", ".join(toks[:25]))
        sample = (m.get("sample") or "").replace("\n", " ")
        if sample:
            lines.append("字幕开头：" + sample[:220])
    else:
        lines.append("字幕实测：无（未获取到英文字幕）")
    return "\n".join(lines)


def parse_json_reply(text: str) -> dict:
    s = (text or "").strip()
    s = re.sub(r"^```(?:json)?\s*|\s*```$", "", s, flags=re.S).strip()
    start = s.find("{")
    end = s.rfind("}")
    if start >= 0 and end > start:
        s = s[start : end + 1]
    obj = json.loads(s)
    if not isinstance(obj, dict):
        raise ValueError("not_object")
    return obj


def normalize(obj: dict) -> dict:
    pt = str(obj.get("primary_topic") or "").strip()
    if pt not in TOPICS:
        raise ValueError(f"bad_primary_topic:{pt}")
    st = obj.get("secondary_topic")
    st = str(st).strip() if st else None
    if st not in TOPICS or st == pt:
        st = None
    sk = str(obj.get("skill_tag") or "").strip()
    if sk not in SKILLS:
        raise ValueError(f"bad_skill:{sk}")
    noise = obj.get("noise") or []
    if not isinstance(noise, list):
        noise = []
    noise = [str(x) for x in noise if str(x) in NOISE]
    try:
        conf = float(obj.get("confidence"))
    except (TypeError, ValueError):
        conf = 0.0
    conf = max(0.0, min(1.0, conf))
    eng = obj.get("is_english_oral")
    if isinstance(eng, str):
        eng = eng.lower() in ("true", "1", "yes", "是")
    return {
        "primary_topic": pt,
        "secondary_topic": st,
        "skill_tag": sk,
        "is_english_oral": bool(eng),
        "noise": noise,
        "confidence": round(conf, 2),
        "reason": str(obj.get("reason") or "")[:60],
    }


def review_one(client: httpx.Client, *, base_url: str, api_key: str, model: str, it: dict, m: dict | None) -> dict:
    payload = {
        "model": model,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": build_user_prompt(it, m)},
        ],
        "temperature": 0.1,
        "max_tokens": 400,
    }
    last_err = ""
    for attempt in range(3):
        try:
            resp = client.post(
                f"{base_url.rstrip('/')}/chat/completions",
                headers={"Authorization": f"Bearer {api_key}"},
                json=payload,
                timeout=60.0,
            )
            if resp.status_code != 200:
                last_err = f"http_{resp.status_code}:{resp.text[:120]}"
                continue
            text = resp.json()["choices"][0]["message"]["content"]
            return normalize(parse_json_reply(text))
        except Exception as exc:  # noqa: BLE001
            last_err = f"{type(exc).__name__}:{str(exc)[:120]}"
    return {"error": last_err or "unknown"}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", default=str(DEFAULT_CATALOG))
    ap.add_argument("--measured", default="/tmp/measured_levels.json")
    ap.add_argument("--out", default="/tmp/doubao_review.json")
    ap.add_argument("--env", default=str(DEFAULT_ENV))
    ap.add_argument("--model", default=DEFAULT_MODEL)
    ap.add_argument("--base-url", default=DEFAULT_BASE)
    ap.add_argument("--workers", type=int, default=10)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--ids", default="", help="逗号分隔，只复核指定 id")
    args = ap.parse_args()

    env = {**load_env(Path(args.env)), **os.environ}
    api_key = (env.get("ARK_API_KEY") or "").strip()
    if not api_key:
        raise SystemExit("ARK_API_KEY 未配置")

    catalog = json.loads(Path(args.catalog).read_text(encoding="utf-8"))
    measured = {}
    mp = Path(args.measured)
    if mp.is_file():
        measured = json.loads(mp.read_text(encoding="utf-8")).get("items") or {}

    picked: list[dict] = []
    for it in catalog.get("items") or []:
        if it.get("demo_only") or it.get("source") == "oss_inventory":
            continue
        if is_series_like(it):
            continue
        picked.append(it)
    if args.ids:
        want = {x.strip() for x in args.ids.split(",") if x.strip()}
        picked = [it for it in picked if it.get("id") in want]
    if args.limit > 0:
        picked = picked[: args.limit]

    results: dict[str, dict] = {}
    with httpx.Client() as client:
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
            futs = {
                pool.submit(
                    review_one, client, base_url=args.base_url, api_key=api_key, model=args.model,
                    it=it, m=measured.get(it.get("id")),
                ): it
                for it in picked
            }
            done = 0
            for fut in concurrent.futures.as_completed(futs):
                it = futs[fut]
                try:
                    results[it["id"]] = fut.result()
                except Exception as exc:  # noqa: BLE001
                    results[it["id"]] = {"error": f"{type(exc).__name__}:{exc}"}
                done += 1
                if done % 20 == 0 or done == len(picked):
                    print(f"  reviewed {done}/{len(picked)}", flush=True)

    ok = sum(1 for v in results.values() if "error" not in v)
    payload = {
        "model": args.model,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "total": len(picked),
        "ok": ok,
        "errors": len(picked) - ok,
        "items": results,
    }
    Path(args.out).write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps({"total": len(picked), "ok": ok, "errors": len(picked) - ok, "out": args.out}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
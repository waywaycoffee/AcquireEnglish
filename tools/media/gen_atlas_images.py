#!/usr/bin/env python3
"""用 Seedream 给「词光」词库补齐缺失的单词插画。

产物：OSS `{prefix}/misc/word_atlas/img/{word}.webp`（512×512，与既有图一致）。
客户端 `atlas_media_index.dart` 会按 lemma 直接拼这个 URL，上传即生效。

用法（在 ECS 上跑）：
  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/gen_atlas_images.py \
      --list /tmp/atlas_gen.json --limit 8 --concurrency 2
  # 补跑：默认跳过日志里已成功的词
  .venv/bin/python /opt/acquireenglish/tools/gen_atlas_images.py --list /tmp/atlas_gen.json
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import io
import json
import sys
import time
from pathlib import Path

import httpx
from PIL import Image

sys.path.insert(0, "/opt/acquireenglish/services/api")

from app.config import settings  # noqa: E402
from app.services import oss_storage  # noqa: E402

STYLE_REF_ON = False

STYLE = (
    "正方形 1:1 单词卡插画。复古扁平插画风格，类似上世纪中期欧美儿童绘本："
    "暖米白背景（接近 #F7EFE0），主色为赭红、橄榄绿、奶油黄、深蓝、木色；"
    "边缘略有颗粒与纸感，光线柔和均匀，构图简洁、主体居中、留白充足；"
    "画面里绝对不要出现文字、字母、数字、招牌、书页、屏幕界面，不要边框和水印。"
)


def build_prompt(word: str, gloss: str, topic: str) -> str:
    gloss_cn = (gloss or "").strip()[:60]
    topic_cn = (topic or "").strip()
    lines = [
        STYLE,
        f"这张卡要表达的单词是「{word}」，中文释义：{gloss_cn or word}。",
        "画面必须让不懂英文的人也能一眼猜到这个词的意思：名词就画该物件的具体形态与使用场景，"
        "动词就画一个正在做这个动作的人物（动作要夸张清楚），形容词/副词用人物姿态、表情或环境气氛表达。",
        "只画一个主体场景，不要多格拼贴，不要罗列同一个词的多重含义。",
        "画面内容必须由这个词本身决定，场景、人物、道具都不能套用常见的通用模板。",
        "整体要让学习者觉得有趣、好记，风格温和不喧闹。",
    ]
    if topic_cn:
        lines.append(f"题材参考：{topic_cn}。")
    lines.append("再次强调：画面内不出现任何文字。")
    return "\n".join(lines)


def _style_ref() -> list[str] | None:
    """把本仓库自带的风格参考图作为 Seedream 的 image 参考。"""
    for cand in (
        Path("/opt/acquireenglish/services/api/assets/word_atlas_style_ref.png"),
        Path("/opt/acquireenglish/services/api/assets/flashcard_style_ref.png"),
    ):
        if cand.is_file():
            data = cand.read_bytes()
            return [f"data:image/png;base64,{base64.b64encode(data).decode()}"]
    return None


async def gen_one(
    client: httpx.AsyncClient, item: dict, sem: asyncio.Semaphore
) -> tuple[str, str, bytes | None]:
    word = item["word"]
    prompt = build_prompt(word, item.get("gloss", ""), item.get("topic", ""))
    payload: dict = {
        "model": "doubao-seedream-5-0-flash-260915",
        "prompt": prompt,
        "size": "1K",
        "response_format": "url",
        "output_format": "png",
        "watermark": False,
    }
    ref = _style_ref() if STYLE_REF_ON else None
    if ref:
        payload["image"] = ref
    async with sem:
        for attempt in (1, 2, 3):
            try:
                resp = await client.post(
                    f"{settings.ark_base_url.rstrip('/')}/images/generations",
                    headers={
                        "Authorization": f"Bearer {settings.ark_api_key.strip()}",
                        "Content-Type": "application/json",
                    },
                    json=payload,
                    timeout=180,
                )
                if resp.status_code >= 400:
                    raise RuntimeError(f"Ark {resp.status_code}: {resp.text[:200]}")
                first = (resp.json().get("data") or [{}])[0]
                b64 = str(first.get("b64_json") or "").strip()
                if b64:
                    return word, "ok", base64.b64decode(b64)
                url = str(first.get("url") or "").strip()
                if not url:
                    raise RuntimeError("Ark 未返回图片地址")
                got = await client.get(url, timeout=180)
                got.raise_for_status()
                return word, "ok", got.content
            except Exception as exc:  # noqa: BLE001
                if attempt == 3:
                    return word, f"fail:{type(exc).__name__}:{str(exc)[:120]}", None
                await asyncio.sleep(3 * attempt)
    return word, "fail:unknown", None


def to_webp(png: bytes) -> bytes:
    img = Image.open(io.BytesIO(png)).convert("RGB")
    side = min(img.size)
    img = img.crop(
        (
            (img.width - side) // 2,
            (img.height - side) // 2,
            (img.width + side) // 2,
            (img.height + side) // 2,
        )
    ).resize((512, 512), Image.LANCZOS)
    out = io.BytesIO()
    img.save(out, format="WEBP", quality=82, method=6)
    return out.getvalue()


def upload(word: str, data: bytes) -> str:
    rel = f"misc/word_atlas/img/{word}.webp"
    if oss_storage.oss_configured():
        oss_storage.put_bytes(rel, data, content_type="image/webp")
    local = Path("/opt/acquireenglish/services/api/media") / rel
    local.parent.mkdir(parents=True, exist_ok=True)
    local.write_bytes(data)
    return rel


async def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", required=True)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--concurrency", type=int, default=3)
    ap.add_argument("--log", default="/opt/acquireenglish/atlas_gen_log.jsonl")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument(
        "--style-ref",
        action="store_true",
        help="把风格参考图作为 image 一并送入（容易照抄参考图，默认关闭）",
    )
    args = ap.parse_args()
    global STYLE_REF_ON
    STYLE_REF_ON = bool(args.style_ref)

    items = json.loads(Path(args.list).read_text(encoding="utf-8"))
    done: set[str] = set()
    logp = Path(args.log)
    if logp.is_file():
        for line in logp.read_text(encoding="utf-8").splitlines():
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if str(row.get("status", "")).startswith("ok"):
                done.add(row.get("word", ""))
    todo = [it for it in items if it["word"] not in done]
    if args.limit:
        todo = todo[: args.limit]
    print(f"total={len(items)} done={len(done)} todo={len(todo)}")
    if args.dry_run:
        return 0

    sem = asyncio.Semaphore(args.concurrency)
    ok = fail = 0
    t0 = time.time()
    with logp.open("a", encoding="utf-8") as logf:
        async with httpx.AsyncClient() as client:
            tasks = [asyncio.create_task(gen_one(client, it, sem)) for it in todo]
            for idx, fut in enumerate(asyncio.as_completed(tasks), 1):
                word, status, data = await fut
                if data:
                    try:
                        webp = to_webp(data)
                        rel = upload(word, webp)
                        status = f"ok:{rel}:{len(webp)}"
                        ok += 1
                    except Exception as exc:  # noqa: BLE001
                        status = f"fail:{type(exc).__name__}:{str(exc)[:120]}"
                        fail += 1
                else:
                    fail += 1
                logf.write(json.dumps({"word": word, "status": status}, ensure_ascii=False) + "\n")
                logf.flush()
                if idx % 20 == 0 or idx == len(todo):
                    el = time.time() - t0
                    print(
                        f"[{idx}/{len(todo)}] ok={ok} fail={fail} "
                        f"{el:.0f}s  {el / idx:.1f}s/张",
                        flush=True,
                    )
    print(f"done ok={ok} fail={fail} in {time.time() - t0:.0f}s")
    return 0 if fail == 0 else 1


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))

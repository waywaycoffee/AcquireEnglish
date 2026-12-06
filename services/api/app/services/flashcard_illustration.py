"""单词闪卡插画：火山方舟 Doubao-Seedream-5.0-flash 出图 → OSS/本地落盘。

设计约束（照 words-flashcard 的做法）：
- AI 只画**无文字**的场景，单词、IPA、中文释义全部由客户端渲染在卡面上，
  避免模型把英文拼错、把中文画成乱码。
- 必须附一张风格参考图（`assets/flashcard_style_ref.png`），否则画风漂移。
- 3–5 个目标词要能在同一画面里都找到实物/动作，所以 prompt 里逐个点名。
"""

from __future__ import annotations

import asyncio
import base64
import logging
from pathlib import Path

import httpx

from app.config import settings
from app.services import content_media, oss_storage

logger = logging.getLogger(__name__)

_STYLE_REF = Path(__file__).resolve().parents[2] / "assets" / "flashcard_style_ref.png"

# 单张卡最多并发 1 次出图；全局限 3，避免把 Ark 的 IPM 打满。
_slots = asyncio.Semaphore(3)

_NAMESPACE = "misc"

_STYLE_BLOCK = (
    "画风：儿童英语绘本插画，暖米白背景（#FDF6EA 附近），圆润干净的深蓝灰线稿，"
    "平涂加重彩（gouache 厚涂），轻微纸纹，柔和阴影，饱和度中等偏高。"
    "正面视角、全景构图，不裁切主体。"
)

_NO_TEXT_BLOCK = (
    "画面里**不要出现任何文字**：不要字母、单词、数字、标点、招牌文字、书名、"
    "标签、水印、签名、对话框文字。只在画面右下角留一处空白便于客户端叠加词条。"
)

# pos 前缀 → 画法提示。名词画实物，动词画明显动作，形容词副词画姿态/氛围。
_POS_HINT = {
    "n": "画成可辨认的实物",
    "v": "画成正在发生的、明显的动作",
    "adj": "用姿态、表情或环境暗示",
    "adv": "用姿态、表情或环境暗示",
}


def _pos_hint(pos: str) -> str:
    key = (pos or "").strip().lower()
    if not key:
        return "画成可辨认的实物或动作"
    for prefix, hint in _POS_HINT.items():
        if key.startswith(prefix):
            return hint
    return "画成可辨认的实物或动作"


def style_reference_data_uri() -> str:
    """Base64 data URI for the style reference image (Ark accepts base64)."""
    data = _STYLE_REF.read_bytes()
    return f"data:image/png;base64,{base64.b64encode(data).decode()}"


def build_prompt(words: list[dict], plan: dict) -> str:
    """Compose a scene brief that must contain every target word as a visible object."""
    who = str(plan.get("who") or "").strip()
    where = str(plan.get("where") or "").strip()
    when = str(plan.get("when") or "").strip()
    what = str(plan.get("what") or "").strip()
    how = str(plan.get("how") or "").strip()

    scene_lines: list[str] = []
    if who:
        scene_lines.append(f"主角：{who}")
    if where:
        scene_lines.append(f"场景：{where}")
    if when:
        scene_lines.append(f"时间：{when}")
    if what:
        scene_lines.append(f"正在发生：{what}")
    if how:
        scene_lines.append(f"动作细节：{how}")

    objects: list[str] = []
    for item in words:
        lemma = str(item.get("lemma") or "").strip()
        gloss = str(item.get("gloss") or "").strip()
        if not lemma:
            continue
        hint = _pos_hint(str(item.get("pos") or ""))
        objects.append(f"{lemma}（{gloss or '该词所指'} · {hint}）")

    return "\n".join(
        [
            "竖版 3:4 单幅场景插画，为一张英语单词记忆闪卡配图。",
            _STYLE_BLOCK,
            *scene_lines,
            "画面必须清楚画出以下目标词所指的实物或动作，每个都要能被一眼认出，"
            "分布在画面的不同位置、互不遮挡：" + "、".join(objects) + "。"
            "动词要画出清楚的肢体动作，形容词/副词用姿态、表情或环境元素表达；"
            "确实画不出来的词，就用最接近的姿势或场景细节暗示，绝不写字。",
            "整体要有荒诞、幽默、略微超现实的感觉，但物件造型写实可辨认。",
            _NO_TEXT_BLOCK,
        ]
    )


class IllustrationError(RuntimeError):
    """Ark 不可用 / 生成失败 / 下载失败。"""


def _ark_ready() -> bool:
    return bool((settings.ark_api_key or "").strip())


async def generate_png(prompt: str) -> bytes:
    """Call Ark images/generations and return raw image bytes."""
    if not _ark_ready():
        raise IllustrationError("ARK_API_KEY 未配置")
    payload: dict = {
        "model": settings.flashcard_image_model.strip(),
        "prompt": prompt,
        "size": settings.flashcard_image_size.strip() or "2K",
        # Prefer URL over b64_json: 2K PNGs as base64 stall the ECS worker for minutes.
        "response_format": "url",
        "output_format": "png",
        # 卡面自带我们的品牌视觉，不要平台的“AI 生成”角标。
        "watermark": False,
    }
    try:
        payload["image"] = [style_reference_data_uri()]
    except OSError:
        logger.warning("flashcard style reference missing; generating without it")
    async with _slots:
        async with httpx.AsyncClient(
            timeout=settings.flashcard_image_timeout_seconds
        ) as client:
            resp = await client.post(
                f"{settings.ark_base_url.rstrip('/')}/images/generations",
                headers={
                    "Authorization": f"Bearer {settings.ark_api_key.strip()}",
                    "Content-Type": "application/json",
                },
                json=payload,
            )
    if resp.status_code >= 400:
        raise IllustrationError(
            f"Ark {resp.status_code}: {resp.text[:300]}"
        )
    body = resp.json()
    items = body.get("data") or []
    if not items:
        raise IllustrationError("Ark 未返回图片")
    first = items[0] or {}
    b64 = str(first.get("b64_json") or "").strip()
    if b64:
        return base64.b64decode(b64)
    url = str(first.get("url") or "").strip()
    if not url:
        raise IllustrationError("Ark 返回缺少图片地址")
    # Seedream 2K PNG can be multi‑MB; ECS→TOS download needs headroom.
    async with httpx.AsyncClient(timeout=120) as client:
        got = await client.get(url)
    if got.status_code >= 400:
        raise IllustrationError(f"下载生成图失败 {got.status_code}")
    return got.content


def store_png(user_id: int, card_id: str, data: bytes) -> str:
    """Persist PNG to OSS (preferred) or local media cache; return the relative key."""
    relative = f"flashcards/{user_id}/{card_id}.png"
    if oss_storage.oss_configured():
        oss_storage.put_bytes(
            f"{_NAMESPACE}/{relative}", data, content_type="image/png"
        )
    root = content_media.namespace_root(_NAMESPACE)
    path = root / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return relative


def url_for(relative: str) -> str:
    if not relative:
        return ""
    try:
        return content_media.public_url(_NAMESPACE, relative)
    except ValueError:
        return ""


async def illustrate(words: list[dict], plan: dict, user_id: int, card_id: str) -> str:
    """Generate → store → return relative key. One retry on transient failure."""
    prompt = build_prompt(words, plan)
    last: Exception | None = None
    for attempt in (1, 2):
        try:
            data = await generate_png(prompt)
            return store_png(user_id, card_id, data)
        except (IllustrationError, httpx.HTTPError, OSError) as exc:
            last = exc
            logger.warning(
                "flashcard illustration attempt %s failed for %s: %s",
                attempt,
                card_id,
                exc,
            )
            if attempt == 1:
                await asyncio.sleep(2.5)
    raise IllustrationError(str(last or "未知错误"))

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
    "画风：儿童英语绘本插画，圆润干净的深蓝灰线稿，平涂加重彩（gouache 厚涂），"
    "轻微纸纹，柔和阴影，饱和度中等偏高。正面视角、全景构图，不裁切主体。"
    "**整体基调保持明亮**：底色为暖米白/浅奶油色，主体被暖光打亮；"
    "即使场景设定在夜晚或雨天，也只把天空与远景做浅灰蓝处理，"
    "不要把整幅画面压暗、不要做暗调夜景、不要电影感调色。"
)

_NO_TEXT_BLOCK = (
    "画面里**不要出现任何文字**：不要字母、单词、数字、标点、招牌文字、书名、"
    "标签、水印、签名、对话框文字。**不要画空白方块、留白卡片、白纸贴片之类的叠加层**，"
    "画面就是一整张完整插画，四边不留硬边白块。"
    "**不要画手机屏幕、平板、显示器、软件界面、弹窗、对话框、书籍内页**这类天然带字的物件；"
    "如果某个词本身是软件、程序、应用或抽象概念，就把它画成一个不带字的实体（本子、盒子、"
    "发光的物件或一个具体的人物），绝不要画成一块写着字的屏幕或卡片。"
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


_LIGHT_BLOCK = (
    "【明度约束，优先级最高】画面底色必须是浅暖米白（#FBF3E4 附近），整体明亮通透。"
    "故事里的夜晚、雨天、午夜、暗巷只用来决定光的方向，"
    "不要把天空、远景、墙面画成深蓝或黑色，不要暗调、不要冷色滤镜、不要电影感打光。"
    "主体与前景一律被暖黄色灯光照亮，画面留白充足，方便客户端叠加词条文字。"
)

# 强夜色措辞会把整幅画面压暗，出图时降级成"入夜/照明"而非"午夜"。
# 场景词里的"雨夜""夜色"同样是暗调来源，所以 where 也要过一遍。
_NIGHT_REWRITES = [
    ("雨夜", "雨后傍晚"),
    ("雪夜", "雪后傍晚"),
    ("夜色", "傍晚暮色"),
    ("夜色中", "暮色中"),
    ("午夜", "傍晚"),
    ("深夜", "傍晚"),
    ("半夜", "傍晚"),
    ("凌晨", "清晨"),
    ("夜里", "傍晚"),
    ("夜晚", "傍晚"),
    ("黑夜", "傍晚"),
    ("三更", "傍晚"),
    ("大屏幕", "发光的毯子"),
    ("屏幕", "发光的毯子"),
    ("显示器", "发光的镜子"),
    ("平板", "发光的木板"),
    ("手机", "会亮的盒子"),
    ("界面", "光晕"),
    ("弹窗", "光团"),
    ("招牌", "木牌"),
    ("霓虹", "街灯"),
]


def _tame_time(text: str) -> str:
    """把会压暗画面的夜色措辞换成明亮的等价说法。"""
    if not text:
        return ""
    for src, dst in _NIGHT_REWRITES:
        text = text.replace(src, dst)
    return text


def build_prompt(words: list[dict], plan: dict) -> str:
    """Compose a scene brief that must contain every target word as a visible object."""
    who = str(plan.get("who") or "").strip()
    where = _tame_time(str(plan.get("where") or "").strip())
    when = _tame_time(str(plan.get("when") or "").strip())
    what = _tame_time(str(plan.get("what") or "").strip())
    how = _tame_time(str(plan.get("how") or "").strip())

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
            _LIGHT_BLOCK,
        ]
    )


class IllustrationError(RuntimeError):
    """Ark / wanx 不可用 / 生成失败 / 下载失败 / 被算力链路关掉。"""


def _ark_ready() -> bool:
    return bool((settings.ark_api_key or "").strip())


def _dashscope_ready() -> bool:
    return bool((settings.dashscope_api_key or "").strip())


async def _download_image(url: str) -> bytes:
    async with httpx.AsyncClient(timeout=120) as client:
        got = await client.get(url)
    if got.status_code >= 400:
        raise IllustrationError(f"下载生成图失败 {got.status_code}")
    return got.content


async def _generate_png_ark(prompt: str) -> bytes:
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
    return await _download_image(url)


async def _generate_png_wanx(prompt: str) -> bytes:
    """DashScope wanx2.1 async text2image (billable per image)."""
    if not _dashscope_ready():
        raise IllustrationError("DASHSCOPE_API_KEY 未配置")
    api_key = settings.dashscope_api_key.strip()
    body = {
        "model": "wanx2.1-t2i-turbo",
        "input": {
            "prompt": prompt,
            "negative_prompt": (
                "text, letters, words, chinese characters, numbers, watermark, "
                "logo, qr code, barcode, signature, caption"
            ),
        },
        "parameters": {"size": "1024*1024", "n": 1, "prompt_extend": False},
    }
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
        "X-DashScope-Async": "enable",
    }
    async with _slots:
        async with httpx.AsyncClient(timeout=60) as client:
            created = await client.post(
                "https://dashscope.aliyuncs.com/api/v1/services/aigc/text2image/image-synthesis",
                headers=headers,
                json=body,
            )
            if created.status_code >= 400:
                raise IllustrationError(
                    f"wanx {created.status_code}: {created.text[:300]}"
                )
            task_id = str(
                ((created.json() or {}).get("output") or {}).get("task_id") or ""
            )
            if not task_id:
                raise IllustrationError("wanx 未返回 task_id")
            image_url = ""
            for _ in range(40):
                await asyncio.sleep(1.5)
                polled = await client.get(
                    f"https://dashscope.aliyuncs.com/api/v1/tasks/{task_id}",
                    headers={"Authorization": f"Bearer {api_key}"},
                )
                if polled.status_code >= 400:
                    raise IllustrationError(
                        f"wanx poll {polled.status_code}: {polled.text[:200]}"
                    )
                output = (polled.json() or {}).get("output") or {}
                status = str(output.get("task_status") or "")
                if status == "SUCCEEDED":
                    results = output.get("results") or []
                    if results and isinstance(results[0], dict):
                        image_url = str(results[0].get("url") or "")
                    break
                if status in {"FAILED", "CANCELED", "UNKNOWN"}:
                    raise IllustrationError(
                        f"wanx_{status}: {str(output.get('message') or '')[:200]}"
                    )
            if not image_url:
                raise IllustrationError("wanx_timeout")
    return await _download_image(image_url)


async def generate_png(prompt: str) -> bytes:
    """Generate card art according to admin compute-routing image_batch."""
    from app.services.compute_routing import image_provider

    provider = image_provider()
    if provider in {"local_gpu", "off"}:
        raise IllustrationError(
            "云端出图已关闭（算力链路=本机 GPU / off）。"
            "请在 7900 XTX 批跑后上传，或后台切到「全走云端」/ ark / wanx。"
        )
    if provider == "wanx":
        return await _generate_png_wanx(prompt)
    return await _generate_png_ark(prompt)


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

"""扫描版试卷 OCR：PDF 页面渲染 + DashScope 视觉模型逐页转写。

只用服务端已配置的 DASHSCOPE_API_KEY，不让客户端上传密钥。
逐页转写，保序拼接；任何一页失败整份标 needs_ocr，不拼接残缺文本。
"""

from __future__ import annotations

import asyncio
import base64
import os
import re
from typing import Any

import httpx

from app.config import settings

_COMPATIBLE_URL = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
_DEFAULT_MODEL = "qwen3-vl-plus"
_FALLBACK_MODEL = _DEFAULT_MODEL
MAX_PAGES_DEFAULT = 30
DPI_DEFAULT = 150
_PAGE_CONCURRENCY = 3
_OPTION_RE = re.compile(r'(?m)^([A-D])\s+')

_SYSTEM = (
    "You transcribe scanned English exam pages into plain text. "
    "Output text only, no markdown, no translation, no explanation. "
    "Preserve question numbers, option letters (A. B. C. D.) and paragraph breaks. "
    "Keep the original order. If a word is unreadable, write [?] instead of guessing. "
    "Never answer the questions or invent content that is not on the page."
)


def _api_key() -> str:
    return (settings.dashscope_api_key or os.getenv('DASHSCOPE_API_KEY', '')).strip()


def _model() -> str:
    return (os.getenv('EXAM_OCR_MODEL', _DEFAULT_MODEL).strip() or _DEFAULT_MODEL)


def _dpi() -> int:
    try:
        return min(240, max(96, int(os.getenv('EXAM_OCR_DPI', str(DPI_DEFAULT)))))
    except ValueError:
        return DPI_DEFAULT


def _max_pages() -> int:
    try:
        return min(60, max(1, int(os.getenv('EXAM_OCR_MAX_PAGES', str(MAX_PAGES_DEFAULT)))))
    except ValueError:
        return MAX_PAGES_DEFAULT


def render_pdf_pages(data: bytes, *, dpi: int | None = None, max_pages: int | None = None) -> list[bytes]:
    """把 PDF 每页渲染成 PNG；超出上限只渲染前 N 页，由调用方负责提示。"""
    try:
        import pymupdf  # type: ignore
    except ImportError:  # pragma: no cover
        try:
            import fitz as pymupdf  # type: ignore
        except ImportError as exc:
            raise RuntimeError('缺少 pymupdf，无法渲染 PDF') from exc

    target_dpi = dpi or _dpi()
    limit = max_pages or _max_pages()
    doc = pymupdf.open(stream=data, filetype='pdf')
    try:
        pages = []
        for index, page in enumerate(doc):
            if index >= limit:
                break
            pixmap = page.get_pixmap(dpi=target_dpi, alpha=False)
            pages.append(pixmap.tobytes('png'))
        return pages
    finally:
        doc.close()


async def _post_page(image: bytes, model: str) -> str:
    key = _api_key()
    if not key:
        raise RuntimeError('缺少 DASHSCOPE_API_KEY，无法 OCR')
    payload = {
        'model': model,
        'messages': [{
            'role': 'user',
            'content': [
                {'type': 'text', 'text': _SYSTEM},
                {'type': 'image_url', 'image_url': {
                    'url': 'data:image/png;base64,' + base64.b64encode(image).decode('ascii'),
                }},
            ],
        }],
        'temperature': 0.0,
    }
    async with httpx.AsyncClient(timeout=120.0) as client:
        response = await client.post(
            _COMPATIBLE_URL,
            headers={'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'},
            json=payload,
        )
    if response.status_code >= 400:
        body = response.text[:300]
        raise RuntimeError(f'OCR HTTP {response.status_code}: {body}')
    data = response.json()
    text = data['choices'][0]['message']['content']
    if isinstance(text, list):
        text = ''.join(str(part.get('text') or '') for part in text if isinstance(part, dict))
    return str(text or '').strip()


async def ocr_page_image(image: bytes) -> str:
    """单页 OCR，主模型失败时回退到通用视觉模型。"""
    model = _model()
    try:
        return await _post_page(image, model)
    except RuntimeError as exc:
        if model == _FALLBACK_MODEL or 'model' not in str(exc).lower():
            raise
        return await _post_page(image, _FALLBACK_MODEL)


async def ocr_pdf(
    data: bytes,
    *,
    max_pages: int | None = None,
    dpi: int | None = None,
) -> dict[str, Any]:
    """整份 PDF OCR；返回文本、页数、是否截断与引擎信息。"""
    pages = render_pdf_pages(data, dpi=dpi, max_pages=max_pages)
    if not pages:
        return {'text': '', 'pages': 0, 'ocr_pages': 0, 'truncated': False, 'engine': _model()}

    semaphore = asyncio.Semaphore(_PAGE_CONCURRENCY)

    async def run(image: bytes) -> str:
        async with semaphore:
            return await ocr_page_image(image)

    texts = await asyncio.gather(*(run(image) for image in pages), return_exceptions=True)
    errors = [item for item in texts if isinstance(item, Exception)]
    if errors:
        raise RuntimeError(f'OCR 第 {texts.index(errors[0]) + 1} 页失败：{errors[0]}')

    limit = max_pages or _max_pages()
    joined = '\n\n'.join(str(item) for item in texts).strip()
    # 视觉模型常把 “A. apple” 输出成 “A apple”，补回选项点号，避免拆卷丢选项。
    joined = _OPTION_RE.sub(r'\1. ', joined)
    return {
        'text': joined,
        'pages': len(pages),
        'ocr_pages': len(pages),
        'truncated': len(pages) >= limit,
        'engine': _model(),
    }

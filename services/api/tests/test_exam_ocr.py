"""扫描件 OCR：页面渲染、逐页转写、失败不拼接残缺文本。"""

from __future__ import annotations

import asyncio

import pytest

from app.config import settings
from app.services import exam_ingest, exam_ocr


def _pdf_bytes(pages: int = 1, text: str | None = None) -> bytes:
    import pymupdf

    doc = pymupdf.open()
    for _ in range(pages):
        page = doc.new_page()
        if text:
            page.insert_textbox(pymupdf.Rect(72, 72, 520, 760), text)
    data = doc.tobytes()
    doc.close()
    return data


def test_render_pdf_pages_returns_png_per_page():
    pages = exam_ocr.render_pdf_pages(_pdf_bytes(pages=2), dpi=96, max_pages=5)
    assert len(pages) == 2
    assert all(page.startswith(b'\x89PNG') for page in pages)


def test_render_respects_max_pages():
    pages = exam_ocr.render_pdf_pages(_pdf_bytes(pages=3), dpi=96, max_pages=2)
    assert len(pages) == 2


def test_ocr_pdf_joins_pages_in_order(monkeypatch):
    seen: list[int] = []

    async def fake_page(image: bytes) -> str:
        seen.append(len(image))
        return f'page {len(seen)}'

    monkeypatch.setattr(exam_ocr, 'ocr_page_image', fake_page)
    result = asyncio.run(exam_ocr.ocr_pdf(_pdf_bytes(pages=2), dpi=96, max_pages=5))
    assert result['text'] == 'page 1\n\npage 2'
    assert result['ocr_pages'] == 2
    assert result['truncated'] is False


def test_ocr_pdf_restores_option_punctuation(monkeypatch):
    async def fake_page(image: bytes) -> str:
        return 'A apple   B banana'

    monkeypatch.setattr(exam_ocr, 'ocr_page_image', fake_page)
    result = asyncio.run(exam_ocr.ocr_pdf(_pdf_bytes(), dpi=96))
    assert result['text'] == 'A. apple   B banana'


def test_ocr_pdf_raises_on_page_failure(monkeypatch):
    async def fake_page(image: bytes) -> str:
        raise RuntimeError('OCR HTTP 401')

    monkeypatch.setattr(exam_ocr, 'ocr_page_image', fake_page)
    with pytest.raises(RuntimeError):
        asyncio.run(exam_ocr.ocr_pdf(_pdf_bytes(), dpi=96))


def test_ocr_pdf_truncated_flag(monkeypatch):
    async def fake_page(image: bytes) -> str:
        return 'text'

    monkeypatch.setattr(exam_ocr, 'ocr_page_image', fake_page)
    result = asyncio.run(exam_ocr.ocr_pdf(_pdf_bytes(pages=3), dpi=96, max_pages=2))
    assert result['truncated'] is True
    assert result['ocr_pages'] == 2


def test_import_uses_ocr_for_scanned_pdf(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, 'media_cache_dir', str(tmp_path))
    monkeypatch.setattr(settings, 'oss_enabled', False)

    async def fake_ocr(data: bytes, **kwargs) -> dict:
        return {'text': '1. Choose the correct answer.\nA. one\nB. two', 'ocr_pages': 1,
                'pages': 1, 'truncated': False, 'engine': 'qwen-vl-ocr-latest'}

    monkeypatch.setattr(exam_ocr, 'ocr_pdf', fake_ocr)
    class Client:
        async def download_bytes(self, path: str, *, max_bytes: int = 0) -> bytes:
            return _pdf_bytes()

    groups = [{'folder': '/root', 'pdf_name': 'scan.pdf', 'pdf_path': '/root/scan.pdf',
               'audio_paths': [], 'exam_type': 'KET', 'year': '2024'}]
    result = asyncio.run(exam_ingest.import_papers(Client(), groups, decompose=False, limit=1))
    item = result['items'][0]
    assert item['status'] == 'ok'
    assert item['ocr_used'] is True
    assert item['ocr_pages'] == 1
    assert 'OCR' not in ' '.join(item['issues'])


def test_import_keeps_needs_ocr_when_ocr_fails(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, 'media_cache_dir', str(tmp_path))
    monkeypatch.setattr(settings, 'oss_enabled', False)

    async def fake_ocr(data: bytes, **kwargs) -> dict:
        raise RuntimeError('缺少 DASHSCOPE_API_KEY')

    monkeypatch.setattr(exam_ocr, 'ocr_pdf', fake_ocr)

    class Client:
        async def download_bytes(self, path: str, *, max_bytes: int = 0) -> bytes:
            return _pdf_bytes()

    groups = [{'folder': '/root', 'pdf_name': 'scan.pdf', 'pdf_path': '/root/scan.pdf',
               'audio_paths': [], 'exam_type': 'KET', 'year': '2024'}]
    result = asyncio.run(exam_ingest.import_papers(Client(), groups, decompose=False, limit=1))
    item = result['items'][0]
    assert item['status'] == 'needs_ocr'
    assert any('OCR 失败' in issue for issue in item['issues'])

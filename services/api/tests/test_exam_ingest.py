"""半自动试卷入库：配对、PDF 提取、单批处理。"""

from __future__ import annotations

import asyncio

import pytest

from app.config import settings
from app.main import app
from app.services import exam_ingest


def _pdf_bytes(text: str | None = None) -> bytes:
    import pymupdf

    doc = pymupdf.open()
    page = doc.new_page()
    if text:
        page.insert_textbox(pymupdf.Rect(72, 72, 520, 760), text)
    data = doc.tobytes()
    doc.close()
    return data


class FakeClient:
    def __init__(self, files: dict[str, bytes]):
        self.files = files
        self.downloaded: list[str] = []

    async def download_bytes(self, path: str, *, max_bytes: int = 0) -> bytes:
        self.downloaded.append(path)
        return self.files[path]


def test_routes_registered():
    paths = {route.path for route in app.routes}
    assert '/api/netdisk/exam/scan' in paths
    assert '/api/netdisk/exam/import' in paths


def test_normalize_stem_removes_audio_and_answer_tokens():
    assert exam_ingest.normalize_stem('KET_2024_R1_听力.mp3') == exam_ingest.normalize_stem('KET_2024_R1.pdf')
    assert exam_ingest.normalize_stem('中考2023答案.pdf') == '中考2023'


def test_infer_exam_type_and_year():
    assert exam_ingest.infer_exam_type('/试卷/KET/2024/KET_R1.pdf') == 'KET'
    assert exam_ingest.infer_exam_type('/试卷/中考/模拟.pdf') == '中考'
    assert exam_ingest.infer_exam_type('/x.pdf') == '未分类'
    assert exam_ingest.infer_year('/试卷/KET/2024/KET_R1.pdf') == '2024'
    assert exam_ingest.infer_year('/x.pdf') == 'unknown'


def test_pair_assets_matches_audio_by_stem():
    files = [
        {'name': 'KET_2024_R1.pdf', 'path': '/root/KET/KET_2024_R1.pdf'},
        {'name': 'KET_2024_R1_听力.mp3', 'path': '/root/KET/KET_2024_R1_听力.mp3'},
        {'name': 'KET_2024_R1_答案.pdf', 'path': '/root/KET/KET_2024_R1_答案.pdf'},
        {'name': 'PET_2023_R2.pdf', 'path': '/root/PET/PET_2023_R2.pdf'},
    ]
    groups = exam_ingest.pair_assets(files)
    ket = [g for g in groups if 'R1' in g['pdf_name']][0]
    assert ket['exam_type'] == 'KET'
    assert ket['year'] == '2024'
    assert ket['audio_paths']
    pet = [g for g in groups if 'R2' in g['pdf_name']][0]
    assert pet['audio_paths'] == []


def test_extract_pdf_text_and_needs_ocr():
    ok = exam_ingest.extract_pdf_text(_pdf_bytes('Reading part one. ' * 20))
    assert ok['needs_ocr'] is False
    assert ok['chars'] > 200

    blank = exam_ingest.extract_pdf_text(_pdf_bytes())
    assert blank['needs_ocr'] is True


def test_import_papers_runs_without_oss(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, 'media_cache_dir', str(tmp_path))
    monkeypatch.setattr(settings, 'oss_enabled', False)

    pdf = _pdf_bytes('The museum was visited by many people last year. ' * 8)
    audio = b'ID3fake'
    client = FakeClient({
        '/root/KET/KET_2024_R1.pdf': pdf,
        '/root/KET/KET_2024_R1.mp3': audio,
    })
    groups = exam_ingest.pair_assets([
        {'name': 'KET_2024_R1.pdf', 'path': '/root/KET/KET_2024_R1.pdf'},
        {'name': 'KET_2024_R1.mp3', 'path': '/root/KET/KET_2024_R1.mp3'},
    ])
    result = asyncio.run(exam_ingest.import_papers(
        client, groups, exam_type='KET', year='2024', decompose=False, limit=5,
    ))
    assert result['processed'] == 1
    assert result['items'][0]['status'] == 'ok'
    assert result['items'][0]['audios']
    assert result['items'][0]['audios'][0]['name'] == 'KET_2024_R1.mp3'
    assert 'OSS 未配置' in ' '.join(result['items'][0]['issues'])
    assert result['report_path']


def test_import_papers_reports_scanned_pdf_as_needs_ocr(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, 'media_cache_dir', str(tmp_path))
    monkeypatch.setattr(settings, 'oss_enabled', False)
    client = FakeClient({'/root/scan.pdf': _pdf_bytes()})
    groups = [{'folder': '/root', 'pdf_name': 'scan.pdf', 'pdf_path': '/root/scan.pdf',
               'audio_paths': [], 'exam_type': '未分类', 'year': 'unknown'}]
    result = asyncio.run(exam_ingest.import_papers(client, groups, decompose=False, allow_ocr=False, limit=1))
    assert result['items'][0]['status'] == 'needs_ocr'
    assert result['needs_ocr'] == 1


def test_import_papers_records_download_error(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, 'media_cache_dir', str(tmp_path))

    class BrokenClient:
        async def download_bytes(self, path: str, *, max_bytes: int = 0) -> bytes:
            from app.services.openlist_client import OpenListError
            raise OpenListError('文件不存在')

    groups = [{'folder': '/root', 'pdf_name': 'x.pdf', 'pdf_path': '/root/x.pdf',
               'audio_paths': [], 'exam_type': 'KET', 'year': '2024'}]
    result = asyncio.run(exam_ingest.import_papers(BrokenClient(), groups, decompose=False, limit=1))
    assert result['items'][0]['status'] == 'error'
    assert '文件不存在' in result['items'][0]['issues'][0]


def test_pair_assets_ignores_video_and_other_types():
    files = [
        {'name': 'KET_R1.pdf', 'path': '/root/KET_R1.pdf'},
        {'name': 'KET_R1_听力.mp3', 'path': '/root/KET_R1_听力.mp3'},
        {'name': 'lesson01.mp4', 'path': '/root/lesson01.mp4'},
        {'name': 'notes.docx', 'path': '/root/notes.docx'},
    ]
    groups = exam_ingest.pair_assets(files)
    assert len(groups) == 1
    assert groups[0]['audio_paths'] == ['/root/KET_R1_听力.mp3']


def test_pair_assets_strict_mp3_excludes_m4a():
    files = [
        {'name': 'KET_R2.pdf', 'path': '/root/KET_R2.pdf'},
        {'name': 'KET_R2_audio.m4a', 'path': '/root/KET_R2_audio.m4a'},
    ]
    any_audio = exam_ingest.pair_assets(files)
    assert any_audio[0]['audio_paths']

    strict = exam_ingest.pair_assets(files, audio_exts=('.mp3',))
    assert strict[0]['audio_paths'] == []

"""半自动试卷入库：网盘目录 → 下载 → 文本提取 → 清洗 → OSS → 可选拆卷。

只处理用户自己绑定的网盘（OpenList），不接分享链接。
单次最多 20 份；每份独立成败，不因一份失败中断整批。
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
import time
from pathlib import Path, PurePosixPath
from typing import Any, Iterable

from app.config import settings
from app.services import oss_storage
from app.services.openlist_client import OpenListClient, OpenListError

def _shared_dir() -> Path:
    for base in Path(__file__).resolve().parents:
        candidate = base / 'shared' / 'exam_text.py'
        if candidate.is_file():
            return base / 'shared'
    return Path(__file__).resolve().parents[4] / 'shared'


_SHARED = _shared_dir()
if str(_SHARED) not in sys.path:
    sys.path.insert(0, str(_SHARED))

import exam_text  # noqa: E402

PDF_EXTS = ('.pdf',)
AUDIO_EXTS = ('.mp3', '.m4a', '.wav', '.aac')
IMAGE_EXTS = ('.jpg', '.jpeg', '.png')

_EXAM_HINTS = (
    ('ket', 'KET'), ('pet', 'PET'), ('fce', 'FCE'),
    ('ielts', '雅思'), ('toefl', '托福'),
    ('中考', '中考'), ('高考', '高考'),
)

_STRIP_TOKENS = (
    '听力', '音频', '答案', '解析', '试卷', '原文', '材料',
    'listening', 'audio', 'answers', 'answer', 'key', 'script', 'paper',
)

MAX_BYTES = 300 * 1024 * 1024
MAX_PAPERS = 20


def normalize_stem(name: str) -> str:
    stem = PurePosixPath(name).stem.lower()
    for token in _STRIP_TOKENS:
        stem = stem.replace(token, '')
    stem = re.sub(r'[^\w\u4e00-\u9fff]+', '', stem)
    return stem.strip('_')


def infer_exam_type(path: str, fallback: str | None = None) -> str:
    if fallback:
        return fallback
    lower = path.lower()
    for hint, label in _EXAM_HINTS:
        if hint in lower:
            return label
    return '未分类'


def infer_year(path: str, fallback: str | None = None) -> str:
    if fallback:
        return fallback
    years = re.findall(r'(20\d{2})', path)
    return years[-1] if years else 'unknown'


def safe_name(name: str, limit: int = 80) -> str:
    stem = PurePosixPath(name).stem
    stem = re.sub(r'[\\/:*?"<>|\s]+', '_', stem).strip('_')
    return (stem or 'paper')[:limit]


def asset_key(path: str) -> str:
    digest = hashlib.sha1(path.encode('utf-8')).hexdigest()[:8]
    return digest


def pair_assets(
    files: Iterable[dict[str, Any]],
    *,
    audio_exts: tuple[str, ...] = AUDIO_EXTS,
) -> list[dict[str, Any]]:
    """把同一目录、同一卷名的 PDF 与配套音频配成组；其他类型一律忽略。"""
    by_dir: dict[str, dict[str, list[dict[str, Any]]]] = {}
    for row in files:
        name = str(row.get('name') or '')
        if not name:
            continue
        suffix = PurePosixPath(name).suffix.lower()
        if suffix not in PDF_EXTS + audio_exts + IMAGE_EXTS:
            continue
        folder = str(row.get('path') or '').rsplit('/', 1)[0]
        bucket = by_dir.setdefault(folder, {'pdf': [], 'audio': [], 'image': []})
        if suffix in PDF_EXTS:
            bucket['pdf'].append(row)
        elif suffix in audio_exts:
            bucket['audio'].append(row)
        else:
            bucket['image'].append(row)

    groups: list[dict[str, Any]] = []
    for folder, bucket in by_dir.items():
        audios = bucket['audio']
        for pdf in bucket['pdf']:
            stem = normalize_stem(str(pdf['name']))
            matched = [
                audio for audio in audios
                if normalize_stem(str(audio['name'])) == stem
            ]
            if not matched:
                matched = [
                    audio for audio in audios
                    if normalize_stem(str(audio['name'])).startswith(stem)
                    or stem.startswith(normalize_stem(str(audio['name'])))
                ]
            groups.append({
                'folder': folder,
                'pdf_path': str(pdf['path']),
                'pdf_name': str(pdf['name']),
                'audio_paths': [str(audio['path']) for audio in matched],
                'exam_type': infer_exam_type(str(pdf['path'])),
                'year': infer_year(str(pdf['path'])),
            })
    groups.sort(key=lambda g: g['pdf_path'].lower())
    return groups


async def scan_folder(
    client: OpenListClient,
    root: str,
    *,
    max_depth: int = 4,
    max_entries: int = 800,
    audio_exts: tuple[str, ...] = AUDIO_EXTS,
) -> list[dict[str, Any]]:
    folders: list[tuple[str, int]] = [(root.rstrip('/') or '/', 0)]
    files: list[dict[str, Any]] = []
    examined = 0
    while folders:
        folder, depth = folders.pop(0)
        rows = await client.fs_list_all(folder)
        examined += len(rows)
        if examined > max_entries:
            raise OpenListError(f'文件夹条目超过 {max_entries}，请缩小目录范围')
        for row in rows:
            name = str(row.get('name') or '')
            if not name or name in ('.', '..'):
                continue
            child = f"{folder.rstrip('/')}/{name}"
            if row.get('is_dir'):
                if depth < max_depth:
                    folders.append((child, depth + 1))
                continue
            files.append({'name': name, 'path': child})
    return pair_assets(files, audio_exts=audio_exts)


def extract_pdf_text(data: bytes) -> dict[str, Any]:
    """PDF 文本层提取；扫描件返回 needs_ocr，不做假提取。"""
    try:
        import pymupdf  # type: ignore
    except ImportError:  # pragma: no cover
        try:
            import fitz as pymupdf  # type: ignore
        except ImportError as exc:
            raise RuntimeError('缺少 pymupdf，无法提取 PDF 文本') from exc

    doc = pymupdf.open(stream=data, filetype='pdf')
    try:
        pages = doc.page_count
        chunks = []
        for page in doc:
            chunks.append(page.get_text('text'))
        raw = '\n\n'.join(chunks).strip()
    finally:
        doc.close()

    needs_ocr = len(raw) < max(200, pages * 60)
    return {
        'pages': pages,
        'chars': len(raw),
        'needs_ocr': needs_ocr,
        'text': raw,
    }


def _write_report(payload: dict[str, Any]) -> Path:
    stamp = time.strftime('%Y%m%d-%H%M%S')
    folder = Path(settings.media_cache_dir) / 'exam_bank' / '_imports'
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f'{stamp}.json'
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding='utf-8')
    return path


async def import_papers(
    client: OpenListClient,
    groups: list[dict[str, Any]],
    *,
    exam_type: str | None = None,
    year: str | None = None,
    decompose: bool = True,
    allow_ocr: bool = True,
    limit: int = 5,
    offset: int = 0,
) -> dict[str, Any]:
    picked = groups[offset: offset + min(limit, MAX_PAPERS)]
    results: list[dict[str, Any]] = []
    for group in picked:
        item: dict[str, Any] = {
            'pdf_name': group['pdf_name'],
            'folder': group['folder'],
            'exam_type': exam_type or group.get('exam_type') or '未分类',
            'year': year or group.get('year') or 'unknown',
            'status': 'ok',
            'issues': [],
        }
        try:
            pdf_bytes = await client.download_bytes(group['pdf_path'], max_bytes=MAX_BYTES)
            extracted = extract_pdf_text(pdf_bytes)
            item.update(pages=extracted['pages'], chars=extracted['chars'])
            if extracted['needs_ocr']:
                item['needs_ocr'] = True
                if allow_ocr:
                    try:
                        from app.services.exam_ocr import ocr_pdf
                        ocr = await ocr_pdf(pdf_bytes)
                        if ocr.get('text'):
                            extracted['text'] = ocr['text']
                            item['status'] = 'ok'
                            item['ocr_used'] = True
                            item['ocr_pages'] = ocr.get('ocr_pages', 0)
                            item['ocr_engine'] = ocr.get('engine', '')
                            if ocr.get('truncated'):
                                item['issues'].append('OCR 页数达到上限，后续页未转写')
                        else:
                            item['status'] = 'needs_ocr'
                            item['issues'].append('OCR 未返回文本，需人工复核或换引擎')
                    except Exception as exc:  # noqa: BLE001
                        item['status'] = 'needs_ocr'
                        item['issues'].append(f'OCR 失败:{exc}')
                else:
                    item['status'] = 'needs_ocr'
                    item['issues'].append('已关闭 OCR，扫描件未转写')

            stem = safe_name(group['pdf_name'])
            suffix = PurePosixPath(group['pdf_name']).suffix.lower() or '.pdf'
            relative = f"exam/{item['exam_type']}/{item['year']}/{stem}-{asset_key(group['pdf_path'])}{suffix}"
            if oss_storage.oss_configured():
                oss_storage.put_bytes(relative, pdf_bytes, content_type='application/pdf')
                item['pdf_oss_relative'] = relative
                item['pdf_oss_url'] = oss_storage.public_url_for_relative(relative)
            else:
                item['issues'].append('OSS 未配置，原件只下载未上传')

            audios = []
            for audio_path in group.get('audio_paths') or []:
                try:
                    data = await client.download_bytes(audio_path, max_bytes=MAX_BYTES)
                except OpenListError as exc:
                    item['issues'].append(f'音频下载失败:{exc}')
                    continue
                name = PurePosixPath(audio_path).name
                arel = f"exam/{item['exam_type']}/{item['year']}/audio/{asset_key(audio_path)}-{name}"
                entry = {'name': name, 'oss_relative': arel}
                if oss_storage.oss_configured():
                    ctype = 'audio/mpeg' if name.lower().endswith('.mp3') else 'audio/mp4'
                    oss_storage.put_bytes(arel, data, content_type=ctype)
                    entry['oss_url'] = oss_storage.public_url_for_relative(arel)
                else:
                    item['issues'].append('OSS 未配置，音频未上传')
                audios.append(entry)
            item['audios'] = audios

            cleaned = exam_text.clean_text(extracted['text']) if extracted['text'] else ''
            item['chars'] = len(extracted['text'] or '')
            item['cleaned_chars'] = len(cleaned)

            if decompose and cleaned and item['status'] == 'ok':
                try:
                    from exam_decompose import decompose_text
                    questions, q_issues = decompose_text(cleaned)
                    item['questions'] = len(questions)
                    item['issues'].extend(q_issues[:10])
                    if questions:
                        qrel = f"exam/{item['exam_type']}/{item['year']}/bank/{stem}-{asset_key(group['pdf_path'])}.jsonl"
                        body = '\n'.join(json.dumps(q, ensure_ascii=False) for q in questions) + '\n'
                        local = Path(settings.media_cache_dir) / qrel
                        local.parent.mkdir(parents=True, exist_ok=True)
                        local.write_text(body, encoding='utf-8')
                        item['questions_local'] = str(local)
                        if oss_storage.oss_configured():
                            oss_storage.put_bytes(qrel, body.encode('utf-8'), content_type='application/x-ndjson')
                            item['questions_oss_url'] = oss_storage.public_url_for_relative(qrel)
                except RuntimeError as exc:
                    item['issues'].append(f'跳过拆卷:{exc}')
                except Exception as exc:  # noqa: BLE001 - 单份失败不影响整批
                    item['issues'].append(f'拆卷失败:{exc}')
        except OpenListError as exc:
            item['status'] = 'error'
            item['issues'].append(str(exc))
        except Exception as exc:  # noqa: BLE001
            item['status'] = 'error'
            item['issues'].append(f'{type(exc).__name__}: {exc}')
        results.append(item)

    payload = {
        'generated_at': time.strftime('%Y-%m-%d %H:%M:%S'),
        'total_groups': len(groups),
        'processed': len(results),
        'ok': sum(1 for r in results if r['status'] == 'ok'),
        'needs_ocr': sum(1 for r in results if r['status'] == 'needs_ocr'),
        'failed': sum(1 for r in results if r['status'] == 'error'),
        'items': results,
    }
    payload['report_path'] = str(_write_report(payload))
    return payload

#!/usr/bin/env python3
"""Mac RAZ importer: local PDF/OCR/ASR -> signed direct OSS PUT -> small ECS catalog.

No vendor/OSS private keys are copied to the Mac. No media is processed on ECS.
Use --local-root, --cache-dir and --vision-ocr; default is a local dry run.
--publish uploads verified packages; --repair-existing prioritizes old books.
"""
from __future__ import annotations
import argparse
import base64
import asyncio
import csv
import hashlib
import json
import os
import re
import shlex
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import httpx
import pymupdf
from PIL import Image

from raz_audio import assign_clips, align_page, embedded_audio, tokens
from raz_text import clean_text, normalize_title, pick_title

REPO = Path(__file__).resolve().parents[2]
MANIFEST = Path(__file__).with_name('raz_intake') / 'raz_manifest.csv'
PIPELINE_VERSION = 2
LEVEL_CEFR = {level: ('A1' if level in ['AA', *'ABCDE'] else 'A2' if level in 'FGHIJKLM' else 'B1') for level in ['AA', *'ABCDEFGHIJKLMNOPQRSTUVWXYZ']}


def log(**values):
    print(json.dumps(values, ensure_ascii=False), flush=True)


def run(command, **kwargs):
    return subprocess.run(command, check=True, capture_output=True, **kwargs)


def remote(args, request):
    command = f'cd /opt/acquireenglish/services/api && PYTHONPATH=. .venv/bin/python {shlex.quote(args.remote_helper)}'
    for attempt in range(3):
        try:
            proc = run(['ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', args.host, command],
                input=json.dumps(request, ensure_ascii=False), text=True, timeout=240)
            return json.loads(proc.stdout)
        except (subprocess.SubprocessError, ValueError):
            if attempt == 2:
                raise
            time.sleep(3 * (attempt + 1))


def sha(path):
    with path.open('rb') as fh:
        return hashlib.file_digest(fh, 'sha256').hexdigest()


def ocr_page(page, image: Path, args, level):
    raw = page.get_text('words')
    if raw:
        width, height = page.rect.width, page.rect.height
        return [{'text': w[4], 'line': '', 'box': {'x': w[0]/width, 'y': w[1]/height, 'w': (w[2]-w[0])/width, 'h': (w[3]-w[1])/height}} for w in raw], page.get_text()
    proc = run([str(args.vision_ocr), str(image)], text=True, timeout=120)
    words = json.loads(proc.stdout)['words']
    lines = []
    for w in words:
        if not lines or lines[-1] != w['line']:
            lines.append(w['line'])
    # Low-level RAZ captions sit below the illustration. Ignore photographed
    # shirt/sign lettering when a complete printed caption exists in that band.
    if level in {'AA', 'A', 'B', 'C'} and page.number >= 2 and not any('connections' in line.lower() for line in lines):
        caption_lines = {w['line'] for w in words if w['box']['y'] > .55 and re.search(r'[.!?]$', w['line']) and len(tokens(w['line'])) >= 3}
        if caption_lines:
            caption_lines |= {w['line'] for w in words if w['box']['y'] > .65 and w['box']['y'] < .92 and not re.search(r'level [a-z]{1,2}$', w['line'], re.I)}
            lines = [line for line in lines if line in caption_lines]
            words = [w for w in words if w['line'] in caption_lines]
    return words, '\n'.join(lines)


def narration_text(raw, title, index):
    lines = []
    for line in clean_text(raw).splitlines():
        low = line.lower().strip()
        if re.match(r'^(wri\w*|ill\w*) by\b', low):
            continue
        if index > 0 and tokens(line) == tokens(normalize_title(title)):
            continue
        if (low.startswith(('word count:', 'a reading a-z', 'a reading a–z', 'for thousands of books', 'level a leveled book'))
                or low in {'reading a-z', 'reading a–z'}):
            continue
        lines.append(line)
    return '\n'.join(lines)


def strip_stray_lines(text, level):
    """A-C 级低龄书页面上常见插图旁杂字（页码、"ani"、"29 Jl" 之类拍摄文字）。
    这类孤立短行会挤掉正文与原生音频的对齐，只在这些级别里剔除。
    整页都是短行时原样返回，避免误删真正的短句正文。"""
    if level not in {'AA', 'A', 'B', 'C'}:
        return text
    lines = [line for line in text.splitlines() if line.strip()]
    solid = [line for line in lines if sum(1 for t in tokens(line) if any(c.isalpha() for c in t)) >= 2]
    return '\n'.join(solid) if solid else text


def transcribe(path, args, model, prompt):
    cache = path.with_suffix('.' + hashlib.sha256((str(args.model) + prompt).encode()).hexdigest()[:8] + '.asr.json')
    if cache.exists():
        return json.loads(cache.read_text())
    segments, _ = model.transcribe(str(path), language='en', word_timestamps=True,
        beam_size=5, vad_filter=True, condition_on_previous_text=False, initial_prompt=' '.join(prompt.split())[:1000])
    words = [{'text': w.word.strip(), 'start': round(w.start, 3), 'duration': round(w.end-w.start, 3)}
             for seg in segments for w in seg.words or [] if w.word.strip()]
    cache.write_text(json.dumps(words))
    return words


async def synth(text, path):
    import edge_tts
    # Explicit real word boundaries. No sentence-duration proportional splitting.
    com = edge_tts.Communicate(text, 'en-US-AriaNeural', boundary='WordBoundary')
    words = []
    with path.open('wb') as fh:
        async for chunk in com.stream():
            if chunk['type'] == 'audio':
                fh.write(chunk['data'])
            elif chunk['type'] == 'WordBoundary':
                words.append({'text': chunk['text'], 'start': round(chunk['offset']/10_000_000, 3), 'duration': round(chunk['duration']/10_000_000, 3)})
    if not words or path.stat().st_size == 0:
        raise ValueError('TTS produced no measured word boundaries')
    return words


def build(row, args, model):
    source = args.local_root / row['source_rel']
    candidates = [source] + [source.parent / name for name in row.get('merged_from', '').split(';') if name]
    actual = None
    for candidate in candidates:
        if not candidate.is_file():
            continue
        try:
            with pymupdf.open(candidate) as probe:
                if len(probe) == 0:
                    continue
                # A primary PDF that opens but has damaged page objects is abnormal too.
                for page in probe:
                    _ = page.rect
            actual = candidate
            break
        except Exception:
            continue
    if actual is None:
        raise FileNotFoundError('No readable primary or duplicate PDF: ' + str(source))
    source = actual
    digest = sha(source)
    bid = row['book_id']
    revision = f'v{PIPELINE_VERSION}-{digest[:12]}'
    folder = args.cache_dir / bid / revision
    folder.mkdir(parents=True, exist_ok=True)
    ready = folder / 'book.json'
    if ready.exists():
        return json.loads(ready.read_text()), folder
    images = folder / 'assets'
    images.mkdir(exist_ok=True)
    audio = folder / 'audio'
    audio.mkdir(exist_ok=True)
    clips_dir = args.cache_dir / 'asr-cache' / digest
    clips_dir.mkdir(parents=True, exist_ok=True)
    pages = []
    clips = []
    seen = set()
    with pymupdf.open(source) as doc:
        for index, page in enumerate(doc):
            image = images / f'page-{index+1:03d}.jpg'
            if not image.exists():
                page.get_pixmap(dpi=150, alpha=False, annots=False).save(str(image), jpg_quality=86)
            ocr_cache = image.with_suffix('.ocr.json')
            if ocr_cache.exists():
                got = json.loads(ocr_cache.read_text()); words, raw = got['words'], got['text']
            else:
                words, raw = ocr_page(page, image, args, row['level'])
                ocr_cache.write_text(json.dumps({'words': words, 'text': raw}))
            text = strip_stray_lines(narration_text(raw, row['title'], index), row['level'])
            allowed = set(tokens(text))
            # Keep positional information for point-word canvas highlights.
            boxes = [{'text': w['text'], 'meaningZh': '', 'audio': '', 'box': w['box']} for w in words if any(t in allowed for t in tokens(w['text']))]
            pages.append({'index': index, 'image': f'{revision}/assets/{image.name}', 'enText': text,
                'zhText': '', 'words': boxes, 'wordTimings': [], 'englishAudio': '', 'chineseAudio': '', 'audioSource': ''})
            for c in embedded_audio(doc, page):
                if c['sha256'] in seen:
                    continue
                seen.add(c['sha256'])
                path = clips_dir / (c['sha256'] + '.mp3')
                if not path.exists():
                    path.write_bytes(c['data'])
                measured = transcribe(path, args, model, "")
                clips.append({'page': index, 'path': path, 'words': measured, 'sha256': c['sha256'], 'stream': c['stream']})
    texts = [p['enText'] for p in pages]
    for clip in clips:
        if not any(align_page(text, clip['words']) for text in texts):
            retried = transcribe(clip['path'], args, model, texts[clip['page']])
            if any(align_page(text, retried) for text in texts):
                clip['words'] = retried
    matches, unused = assign_clips(texts, clips)
    # Never replace an existing but unrecognized native clip with TTS silently.
    # Leave the whole book for review rather than publish wrong-page narration.
    if unused:
        report = [{'page': clips[i]['page'], 'sha256': clips[i]['sha256'], 'text': ' '.join(w['text'] for w in clips[i]['words'])} for i in unused]
        (folder / 'needs-review.json').write_text(json.dumps(report, ensure_ascii=False, indent=2))
        raise ValueError(f'{len(unused)} native clips could not be matched to printed pages; review required')
    for index, page in enumerate(pages):
        path = audio / f'page-{index+1:03d}.mp3'
        if index in matches:
            match = matches[index]; clip = clips[match['clip']]
            start = max(0, match['start']-.08)
            duration = match['end'] - start + .12
            # Decode/re-encode for accurate cuts; source clip and its hash are retained.
            run(['ffmpeg', '-v', 'error', '-y', '-ss', str(start), '-i', str(clip['path']), '-t', str(duration), '-map_metadata', '-1', '-threads', '1', '-codec:a', 'libmp3lame', '-b:a', '128k', str(path)])
            page['wordTimings'] = [{**w, 'start': round(max(0, w['start']-start), 3)} for w in match['timings']]
            page.update(audioSource='pdf_embedded', timingSource='whisper_word_timestamps',
                audioMatch={'coverage': match['coverage'], 'density': match['density'], 'annotationPage': clip['page'], 'stream': clip['stream'], 'sourceSha256': clip['sha256']})
        elif tokens(page['enText']):
            page['wordTimings'] = asyncio.run(synth(page['enText'], path))
            page.update(audioSource='tts', timingSource='edge_word_boundary', audioFallbackReason='no_matching_native_clip')
        else:
            continue
        page['englishAudio'] = f'{revision}/audio/{path.name}'
    title = normalize_title(row['title'])
    if 'title_needs_pdf' in row.get('flags', '') and texts:
        title = normalize_title(pick_title(texts[0], title))
    with Image.open(images / 'page-001.jpg') as image:
        image.thumbnail((720,720)); image.save(folder / 'cover.jpg', quality=85)
    sources = {p['audioSource'] for p in pages if p['englishAudio']}
    detail = {'schemaVersion': 1, 'book_id': bid, 'title': title, 'level': LEVEL_CEFR[row['level']],
        'raz_level': row['level'], 'series': 'RAZ', 'sourceLanguage': 'en', 'translationLanguage': 'zh-CN',
        'pipeline': 'tapbook', 'audio_pipeline_version': PIPELINE_VERSION, 'source_sha256': digest,
        'source_filename': source.relative_to(args.local_root).as_posix(),
        'preferred_source_filename': row['source_rel'], 'used_pdf_fallback': source != candidates[0], 'built_at': datetime.now(timezone.utc).isoformat(),
        'audio_source': 'mixed' if len(sources)>1 else next(iter(sources), 'none'),
        'embedded_audio_pages': sum(p['audioSource']=='pdf_embedded' for p in pages),
        'tts_audio_pages': sum(p['audioSource']=='tts' for p in pages),
        'has_embedded_audio': bool(clips), 'cover': f'{revision}/cover.jpg',
        'license_note': 'RAZ 内容版权归原出版方，仅用于已获授权的点读学习。',
        'presentation': {'pageMode': 'single'}, 'pages': pages}
    ready.write_text(json.dumps(detail, ensure_ascii=False, indent=2))
    return detail, folder


def publish(detail, folder, args):
    marker = folder / '.published'
    if not any(p['zhText'] for p in detail['pages']):
        translated = remote(args, {'action': 'translate', 'texts': [p['enText'] for p in detail['pages']]})['pages']
        for p, zh in zip(detail['pages'], translated):
            p['zhText'] = zh
        (folder / 'book.json').write_text(json.dumps(detail, ensure_ascii=False, indent=2))
    revision = folder.name
    assets = [{'path': f'{revision}/{p.relative_to(folder).as_posix()}', 'sha256': sha(p), 'md5': base64.b64encode(hashlib.md5(p.read_bytes(), usedforsecurity=False).digest()).decode(), 'bytes': p.stat().st_size}
        for p in sorted(folder.rglob('*')) if p.is_file() and p.suffix in {'.jpg', '.mp3'}]
    response = remote(args, {'action': 'sign', 'book_id': detail['book_id'], 'assets': assets})
    with httpx.Client(timeout=120, trust_env=False) as client:
        def put(asset):
            path = folder / Path(asset['path']).relative_to(revision)
            for attempt in range(3):
                try:
                    with path.open('rb') as fh:
                        result = client.put(asset['url'], headers=asset['headers'], content=fh)
                    result.raise_for_status(); return
                except (httpx.HTTPError, OSError):
                    if attempt == 2: raise RuntimeError('OSS upload failed: ' + asset['path']) from None
                    time.sleep(2*(attempt+1))
        with ThreadPoolExecutor(max_workers=args.upload_concurrency) as pool:
            list(pool.map(put, response['uploads']))
    result = remote(args, {'action': 'publish', 'book_id': detail['book_id'], 'detail': detail, 'assets': assets})
    marker.write_text(json.dumps(result))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--local-root', type=Path, required=True)
    parser.add_argument('--cache-dir', type=Path, required=True)
    parser.add_argument('--vision-ocr', type=Path, required=True)
    parser.add_argument('--model', default='small.en')
    parser.add_argument('--level', default='')
    parser.add_argument('--book-id', default='')
    parser.add_argument('--limit', type=int)
    parser.add_argument('--publish', action='store_true')
    parser.add_argument('--repair-existing', action='store_true')
    parser.add_argument('--host', default='root@8.163.45.100')
    parser.add_argument('--remote-helper', default='/opt/acquireenglish/tools/reading/raz_remote.py')
    parser.add_argument('--upload-concurrency', type=int, choices=[1,2], default=2)
    args = parser.parse_args()
    if not args.local_root.is_dir() or not args.vision_ocr.is_file():
        parser.error('Local PDF directory and compiled Vision OCR are required')
    args.cache_dir.mkdir(parents=True, exist_ok=True)
    # One local worker: never run concurrent full-book OCR/ASR pipelines.
    import fcntl
    lock = (args.cache_dir / '.worker.lock').open('a')
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    rows = list(csv.DictReader(MANIFEST.open(encoding='utf-8-sig')))
    if args.level:
        levels = set(args.level.upper().split(',')); rows = [r for r in rows if r['level'] in levels]
    if args.book_id:
        rows = [r for r in rows if r['book_id'] == args.book_id]
    existing = remote(args, {'action': 'inventory'})['books'] if args.publish or args.repair_existing else {}
    rows = [r for r in rows if existing.get(r['book_id'], {}).get('audio_pipeline_version') != PIPELINE_VERSION]
    if args.repair_existing:
        rows.sort(key=lambda r: (r['book_id'] not in existing, existing.get(r['book_id'], {}).get('audio_source') not in {'pdf_embedded', 'legacy_unverified'}))
    if args.limit: rows = rows[:args.limit]
    log(queued=len(rows), existing=len(existing), publish=args.publish)
    from faster_whisper import WhisperModel
    model = WhisperModel(args.model, device='cpu', compute_type='int8', cpu_threads=2, num_workers=1)
    failed, done = [], []
    for row in rows:
        started = time.monotonic()
        log(start=row['book_id'])
        try:
            detail, folder = build(row, args, model)
            if args.publish: publish(detail, folder, args)
            done.append(row['book_id'])
            log(ok=row['book_id'], native=detail['embedded_audio_pages'], tts=detail['tts_audio_pages'], seconds=round(time.monotonic()-started,1))
        except Exception as exc:
            # Avoid signed URLs/private tokens in logs or persistent reports.
            message = str(exc) if isinstance(exc, (ValueError, FileNotFoundError)) else type(exc).__name__
            failed.append({'book_id': row['book_id'], 'error': message})
            log(failed=row['book_id'], error=message)
        (args.cache_dir / 'run-result.json').write_text(json.dumps({'done': done, 'failed': failed, 'remaining': len(rows)-len(done)-len(failed)}, ensure_ascii=False, indent=2))
    log(finished=len(done), failed=len(failed))
    if failed: raise SystemExit(1)

if __name__ == '__main__':
    main()

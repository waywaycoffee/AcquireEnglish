#!/usr/bin/env python3
"""Small SSH-only control plane. OSS/vendor keys stay on ECS; no PDF processing.

stdin is JSON {action,...}. stdout is JSON. Run with the API venv from API cwd.
"""
from __future__ import annotations
import asyncio
import fcntl
import json
import os
import re
import sys
from pathlib import Path


def main():
    from dotenv import load_dotenv
    load_dotenv(Path.cwd() / '.env')
    from app.config import settings
    from app.services import oss_storage as oss
    request = json.load(sys.stdin)
    root = Path(settings.media_cache_dir) / 'reading/tapbooks'
    root.mkdir(parents=True, exist_ok=True)
    action = request['action']
    if action == 'inventory':
        books = {}
        for path in root.glob('raz-*/book.json'):
            d = json.loads(path.read_text())
            books[path.parent.name] = {k: d.get(k) for k in (
                'audio_source', 'audio_pipeline_version', 'source_sha256', 'title', 'built_at')}
        result = {'books': books}
    elif action == 'audit_legacy':
        corrected = []
        with (root / '.catalog-publish.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            for path in root.glob('raz-*/book.json'):
                detail = json.loads(path.read_text())
                if detail.get('audio_pipeline_version') == 2:
                    continue
                if detail.get('audio_source') == 'pdf_embedded':
                    detail['legacy_audio_source_claim'] = detail['audio_source']
                    detail['audio_source'] = 'legacy_unverified'
                    detail['audio_verification_required'] = True
                    for page in detail.get('pages', []):
                        if page.get('englishAudio'):
                            page['audioSource'] = 'legacy_unverified'
                            page['timingSource'] = 'legacy_unverified'
                    data = json.dumps(detail, ensure_ascii=False, indent=2)
                    oss._public_bucket().put_object(oss.object_key_for_relative(f'reading/tapbooks/{path.parent.name}/book.json'), data.encode(),
                        headers={'Content-Type': 'application/json', 'Cache-Control': 'no-cache'})
                    tmp = path.with_suffix('.audit.tmp'); tmp.write_text(data); tmp.replace(path)
                    corrected.append(path.parent.name)
            catalog = root / 'catalog.json'
            if catalog.exists() and corrected:
                data = json.loads(catalog.read_text())
                for book in data.get('books', []):
                    if book.get('book_id') in corrected:
                        book['audio_source'] = 'legacy_unverified'
                data['version'] = int(data.get('version', 1)) + 1
                tmp = catalog.with_suffix('.audit.tmp'); tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2)); tmp.replace(catalog)
        result = {'corrected': corrected}
    elif action == 'translate':
        # Only small text payloads reach ECS. Vendor credentials never leave it.
        import httpx
        texts = request['texts']
        async def translate():
            key = os.getenv('DEEPSEEK_API_KEY', '').strip()
            if not key:
                raise RuntimeError('ECS DEEPSEEK_API_KEY missing')
            async with httpx.AsyncClient(timeout=120) as client:
                response = await client.post(os.getenv('DEEPSEEK_BASE_URL', 'https://dashscope.aliyuncs.com/compatible-mode/v1').rstrip('/') + '/chat/completions',
                    headers={'Authorization': 'Bearer ' + key}, json={
                        'model': 'qwen-max', 'temperature': .1,
                        'response_format': {'type': 'json_object'},
                        'messages': [
                            {'role': 'system', 'content': 'Translate English picture-book pages into simple natural Chinese. Preserve empty pages. Return JSON {"pages":[Chinese strings]} with the same array length. No additions.'},
                            {'role': 'user', 'content': json.dumps({'pages': texts}, ensure_ascii=False)}]})
                response.raise_for_status()
                pages = json.loads(response.json()['choices'][0]['message']['content'])['pages']
                if len(pages) != len(texts) or any(not isinstance(p, str) for p in pages):
                    raise ValueError('Translation length/type mismatch')
                return pages
        result = {'pages': asyncio.run(translate())}
    else:
        bid = request['book_id']
        if not re.fullmatch(r'raz-[a-z0-9-]+', bid):
            raise ValueError('Invalid RAZ id')
        def relative(rel):
            path = Path(rel)
            if path.is_absolute() or '..' in path.parts or not path.parts:
                raise ValueError('Invalid asset path')
            return f'reading/tapbooks/{bid}/{path.as_posix()}'
        if action == 'sign':
            uploads = []
            bucket = oss._public_bucket()
            for asset in request['assets']:
                rel = relative(asset['path'])
                headers = oss.object_headers(rel)
                headers['x-oss-meta-sha256'] = asset['sha256']
                headers['Content-MD5'] = asset['md5']
                uploads.append({'path': asset['path'], 'headers': headers,
                    'url': bucket.sign_url('PUT', oss.object_key_for_relative(rel), 7200, headers=headers, slash_safe=True)})
            result = {'uploads': uploads}
        elif action == 'publish':
            detail = request['detail']
            if detail['book_id'] != bid or detail.get('audio_pipeline_version') != 2:
                raise ValueError('Unverified book metadata')
            asset_paths = {asset['path'] for asset in request['assets']}
            references = {detail['cover']}
            for page in detail['pages']:
                references.add(page['image'])
                if page.get('englishAudio'):
                    references.add(page['englishAudio'])
                    if page.get('audioSource') not in {'pdf_embedded', 'tts'} or not page.get('wordTimings'):
                        raise ValueError('Missing verified audio source/timings')
                    timings = page['wordTimings']
                    if any(w['start'] < 0 or w['duration'] <= 0 for w in timings):
                        raise ValueError('Invalid word boundaries')
                    if any(a['start'] > b['start'] for a,b in zip(timings,timings[1:])):
                        raise ValueError('Unordered word boundaries')
            if not references <= asset_paths:
                raise ValueError('Missing referenced assets')
            bucket = oss._public_bucket()
            for asset in request['assets']:
                info = bucket.head_object(oss.object_key_for_relative(relative(asset['path'])))
                if int(info.content_length) != asset['bytes'] or info.headers.get('x-oss-meta-sha256') != asset['sha256']:
                    raise ValueError('OSS verification failed: ' + asset['path'])
            data = json.dumps(detail, ensure_ascii=False, indent=2)
            # Mutable manifests must not receive year-long immutable caching.
            bucket.put_object(oss.object_key_for_relative(relative('book.json')), data.encode(),
                headers={'Content-Type': 'application/json', 'Cache-Control': 'no-cache'})
            folder = root / bid
            folder.mkdir(exist_ok=True)
            tmp = folder / 'book.json.local-upload.tmp'
            tmp.write_text(data)
            tmp.replace(folder / 'book.json')
            catalog = root / 'catalog.json'
            with (root / '.catalog-publish.lock').open('a') as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                existing = json.loads(catalog.read_text()) if catalog.exists() else {'books': []}
                books = [b for b in existing['books'] if b.get('book_id') != bid]
                books.append({k: detail[k] for k in ('book_id', 'title', 'level', 'raz_level', 'series', 'built_at', 'pipeline', 'audio_source', 'license_note')}
                    | {'page_count': len(detail['pages']), 'cover_relpath': detail['cover'], 'audio_pipeline_version': 2})
                updated = {'version': int(existing.get('version', 1)) + 1, 'count': len(books), 'books': books}
                tmp = root / '.catalog-publish.tmp'
                tmp.write_text(json.dumps(updated, ensure_ascii=False, indent=2))
                tmp.replace(catalog)
            result = {'published': bid, 'pages': len(detail['pages'])}
        else:
            raise ValueError('Unknown action')
    print(json.dumps(result, ensure_ascii=False))

if __name__ == '__main__':
    main()

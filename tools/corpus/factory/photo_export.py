"""Verify an hf1000 return archive and export only learner-facing text."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
from zipfile import ZipFile

from . import engine as e, teaching
from .scene_loop import verdict, read_manifest
from .doubao_import import validate
from .preview import snapshot

PASS = {'合格', '修订稿复核通过'}


def verified_row(key, source, status, job, receipt):
    skill = job['skill']
    version = e.digest(e.enc(skill))
    if (status not in PASS or job['id'] != key or job['version'] != version
            or job['audit'] != receipt or receipt.get('repairOriginal') is True
            or not e.passed(verdict(receipt, key, version))):
        raise ValueError('进度、稿件或终审回执不一致')
    revised = status == '修订稿复核通过'
    if (revised != job['revised'] or revised and receipt.get('revisionVerified') is not True
            or job.get('localOnly') and receipt.get('originalVerified') is not True):
        raise ValueError('缺少原卡或修订复核')
    if source['id'] != skill['skillId'] or job['definition'] != source['definition']:
        raise ValueError('义项清单不匹配')
    raw = dict(skill, phrase=skill['target'])
    card = validate(source, raw)
    script = dict(skill, sourceHash=e.digest(e.enc(teaching.distill(card))))
    row = snapshot({'cards': [card], 'license': 'OEWN'}, {source['id']: script})['words'][0]
    if row['skill'] != skill or re.search(r'd[eé]j[aà]', e.enc(row), re.I):
        raise ValueError('教学内容不一致或包含来源字样')
    return row


def export(archive, manifest, output):
    sources = read_manifest(manifest)
    with ZipFile(archive) as z:
        files = {}
        for info in z.infolist():
            name = info.filename.replace(chr(92), '/')
            if name in files or info.file_size > 512000:
                raise ValueError('重复或过大的文件')
            files[name] = info

        def read(name):
            return json.loads(z.read(files[name]).decode('utf-8-sig'))

        progress = read('场景进度.json')
        states = progress['items']
        if (len(sources) != 1000 or sources.keys() != states.keys()
                or Counter(states.values()) != progress['counts']):
            raise ValueError('进度清单不完整')
        print(progress['counts'])
        rows = []
        rejected = {}
        for key, status in sorted(states.items()):
            if status not in PASS:
                continue
            try:
                rows.append(verified_row(key, sources[key], status,
                                         read(f'场景合格/{key}.json'),
                                         read(f'场景审核回执/{key}.json')))
            except (ValueError, KeyError, TypeError, AttributeError) as error:
                rejected[key] = str(error)
        print('核验通过', len(rows), '隔离', rejected)
        if not rows or len({r['senseId'] for r in rows}) != len(rows):
            raise ValueError('无合格记录或编号重复，不覆盖旧包')
        data = dict(schema=1, id='chunk_studio_v1', words=rows, version=e.digest(e.enc(rows)))
        temp = output.with_suffix('.partial')
        temp.write_text(e.enc(data), encoding='utf-8')
        temp.replace(output)


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    for arg in ['archive', 'manifest', 'output']:
        cli.add_argument(arg, type=Path)
    export(**vars(cli.parse_args()))

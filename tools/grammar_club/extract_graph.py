#!/usr/bin/env python3
"""Extract grammar-club markdown into AcquireEnglish knowledge-graph seed JSON.

Usage:
  git clone --depth 1 https://github.com/llwslc/grammar-club.git /tmp/grammar-club
  python3 tools/grammar_club/extract_graph.py [/tmp/grammar-club/docs/content]

Does NOT copy full chapter prose into the app — only structure + short examples.
"""

from __future__ import annotations

import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONTENT = Path('/tmp/grammar-club/docs/content')
OUT_DIR = REPO_ROOT / 'services/api/data/grammar_club'
OUT_MAP = Path(__file__).resolve().parent / 'chapter_map.md'

PARTS = {
    range(1, 12): ('part.basic', '初级 · 简单句', 'scaffold.sentence_parts'),
    range(12, 16): ('part.complex', '中级 · 复句与合句', 'scaffold.clauses'),
    range(16, 23): ('part.advanced', '高级 · 简化从句与倒装', 'scaffold.advanced'),
}

CHAPTER_SCAFFOLD = {
    1: 'scaffold.sentence_patterns',
    2: 'scaffold.noun',
    3: 'scaffold.verb_tense',
    4: 'scaffold.infinitive',
    5: 'scaffold.gerund',
    6: 'scaffold.participle',
    7: 'scaffold.adjective',
    8: 'scaffold.adverb',
    9: 'scaffold.mood',
    10: 'scaffold.preposition',
    11: 'scaffold.agreement',
    12: 'scaffold.noun_clause',
    13: 'scaffold.adverb_clause',
    14: 'scaffold.relative_clause',
    15: 'scaffold.coordination',
    16: 'scaffold.reduction_general',
    17: 'scaffold.adj_reduction',
    18: 'scaffold.noun_reduction',
    19: 'scaffold.adv_reduction_1',
    20: 'scaffold.adv_reduction_2',
    21: 'scaffold.reduction_drill',
    22: 'scaffold.inversion',
}

LEAF_PARENT = {
    'scaffold.noun': 'scaffold.word_class',
    'scaffold.adjective': 'scaffold.word_class',
    'scaffold.adverb': 'scaffold.word_class',
    'scaffold.preposition': 'scaffold.word_class',
    'scaffold.verb_tense': 'scaffold.word_class',
    'scaffold.infinitive': 'scaffold.word_class',
    'scaffold.gerund': 'scaffold.word_class',
    'scaffold.participle': 'scaffold.word_class',
    'scaffold.mood': 'scaffold.word_class',
    'scaffold.agreement': 'scaffold.sentence_parts',
    'scaffold.sentence_patterns': 'scaffold.sentence_parts',
    'scaffold.noun_clause': 'scaffold.clauses',
    'scaffold.adverb_clause': 'scaffold.clauses',
    'scaffold.relative_clause': 'scaffold.clauses',
    'scaffold.coordination': 'scaffold.clauses',
    'scaffold.reduction_general': 'scaffold.advanced',
    'scaffold.adj_reduction': 'scaffold.advanced',
    'scaffold.noun_reduction': 'scaffold.advanced',
    'scaffold.adv_reduction_1': 'scaffold.advanced',
    'scaffold.adv_reduction_2': 'scaffold.advanced',
    'scaffold.reduction_drill': 'scaffold.advanced',
    'scaffold.inversion': 'scaffold.advanced',
}

SKIP_HEADS = {'结语', 'Test', '测验', '练习'}
RELATED = [
    (1, 2), (2, 7), (3, 9), (4, 5), (5, 6),
    (12, 14), (13, 14), (14, 17), (16, 17), (16, 18), (22, 9),
]


def part_for(n: int) -> tuple[str, str, str]:
    for r, v in PARTS.items():
        if n in r:
            return v
    return ('part.other', '其他', 'scaffold.other')


def slug(s: str) -> str:
    s = re.sub(r'[^\w\u4e00-\u9fff]+', '_', s).strip('_')
    return s[:48] or 'node'


def extract_examples(section_text: str, limit: int = 8) -> list[str]:
    ex: list[str] = []
    for m in re.finditer(r'<Note[^>]*>([^<]{8,120})</Note>', section_text):
        t = re.sub(r'\s+', ' ', m.group(1)).strip()
        if re.search(r'[A-Za-z]', t):
            ex.append(t)
    for m in re.finditer(
        r'(?m)^(?:\d+\.\s*|-\s*)?([A-Z][^。\n]{12,140}[.!?])\s*(?:（|$)',
        section_text,
    ):
        t = re.sub(r'\s+', ' ', m.group(1)).strip()
        t = re.sub(r'<[^>]+>', '', t)
        if re.search(r'[A-Za-z]{3,}', t):
            ex.append(t)
    seen: set[str] = set()
    out: list[str] = []
    for e in ex:
        k = e.lower()
        if k in seen:
            continue
        seen.add(k)
        out.append(e)
        if len(out) >= limit:
            break
    return out


def build(content_dir: Path) -> dict:
    nodes: list[dict] = []
    edges: list[dict] = []
    chapters_meta: list[dict] = []
    scaffold_roots = [
        {'id': 'scaffold.root', 'titleZh': '语法脚手架', 'kind': 'root', 'parentId': None},
        {'id': 'scaffold.word_class', 'titleZh': '词类用法', 'kind': 'branch', 'parentId': 'scaffold.root'},
        {
            'id': 'scaffold.sentence_parts',
            'titleZh': '句子成分与句型',
            'kind': 'branch',
            'parentId': 'scaffold.root',
        },
        {'id': 'scaffold.clauses', 'titleZh': '从句', 'kind': 'branch', 'parentId': 'scaffold.root'},
        {
            'id': 'scaffold.advanced',
            'titleZh': '简化与倒装',
            'kind': 'branch',
            'parentId': 'scaffold.root',
        },
    ]

    for n in range(1, 23):
        path = content_dir / f'Chapter{n:02d}.md'
        text = path.read_text(encoding='utf-8')
        title_m = re.search(r'^#\s+(.+)$', text, re.M)
        chapter_title = title_m.group(1).strip() if title_m else f'第{n}章'
        part_id, part_title, _ = part_for(n)
        leaf_id = CHAPTER_SCAFFOLD[n]
        chapters_meta.append(
            {
                'chapter': n,
                'titleZh': chapter_title,
                'partId': part_id,
                'partTitleZh': part_title,
                'scaffoldLeafId': leaf_id,
                'sourceFile': f'Chapter{n:02d}.md',
            }
        )
        ch_id = f'club.ch{n:02d}'
        nodes.append(
            {
                'id': ch_id,
                'titleZh': chapter_title,
                'kind': 'chapter',
                'chapter': n,
                'scaffoldPath': leaf_id,
                'partId': part_id,
                'source': 'grammar-club',
                'sourceUrl': (
                    'https://github.com/llwslc/grammar-club/blob/master/'
                    f'docs/content/Chapter{n:02d}.md'
                ),
                'examples': [],
                'masteryDefault': 0,
            }
        )
        edges.append({'from': leaf_id, 'to': ch_id, 'relation': 'contains'})

        prev_section = None
        for block in re.split(r'(?m)^##\s+', text)[1:]:
            lines = block.splitlines()
            head = lines[0].strip()
            if any(s in head for s in SKIP_HEADS):
                continue
            body = '\n'.join(lines[1:])
            sid = f'club.ch{n:02d}.{slug(head)}'
            examples = extract_examples(body, 8)
            defn = ''
            for para in re.split(r'\n\s*\n', body):
                para = re.sub(r'<[^>]+>', '', para).strip()
                para = re.sub(r'\|.+\|', '', para)
                if len(para) >= 20 and re.search(r'[\u4e00-\u9fff]', para):
                    defn = para[:180]
                    break
            nodes.append(
                {
                    'id': sid,
                    'titleZh': head,
                    'kind': 'section',
                    'chapter': n,
                    'scaffoldPath': leaf_id,
                    'partId': part_id,
                    'parentId': ch_id,
                    'definitionZh': defn,
                    'source': 'grammar-club',
                    'sourceUrl': (
                        'https://github.com/llwslc/grammar-club/blob/master/'
                        f'docs/content/Chapter{n:02d}.md'
                    ),
                    'examples': [
                        {
                            'sentenceEn': e,
                            'sourceType': 'system_typical',
                            'sourceLabel': f'语法俱乐部 · 第{n}章',
                        }
                        for e in examples
                    ],
                    'masteryDefault': 0,
                }
            )
            edges.append({'from': ch_id, 'to': sid, 'relation': 'section'})
            if prev_section:
                edges.append({'from': prev_section, 'to': sid, 'relation': 'sequence'})
            prev_section = sid

    for leaf, parent in LEAF_PARENT.items():
        title = next(
            (c['titleZh'] for c in chapters_meta if c['scaffoldLeafId'] == leaf),
            leaf,
        )
        nodes.insert(
            0,
            {
                'id': leaf,
                'titleZh': title,
                'kind': 'scaffold_leaf',
                'parentId': parent,
                'source': 'grammar-club-map',
                'examples': [],
                'masteryDefault': 0,
            },
        )
        edges.append({'from': parent, 'to': leaf, 'relation': 'scaffold'})

    for s in scaffold_roots:
        nodes.insert(
            0,
            {**s, 'source': 'app', 'examples': [], 'masteryDefault': 0},
        )
        if s['parentId']:
            edges.append({'from': s['parentId'], 'to': s['id'], 'relation': 'scaffold'})

    for a, b in RELATED:
        edges.append(
            {'from': f'club.ch{a:02d}', 'to': f'club.ch{b:02d}', 'relation': 'related'}
        )

    return {
        'schemaVersion': 1,
        'generatedAt': datetime.now(timezone.utc).isoformat(),
        'source': {
            'name': 'grammar-club',
            'repo': 'https://github.com/llwslc/grammar-club',
            'book': '语法俱乐部（旋元佑）',
            'note': (
                '结构化抽取章节/小节/典型例句作知识图谱种子；不内嵌全书正文。'
                '完整原文见上游仓库。'
            ),
        },
        'scaffold': scaffold_roots,
        'chapters': chapters_meta,
        'nodes': nodes,
        'edges': edges,
        'stats': {
            'chapters': 22,
            'nodes': len(nodes),
            'edges': len(edges),
            'sections': sum(1 for n in nodes if n.get('kind') == 'section'),
            'examples': sum(len(n.get('examples') or []) for n in nodes),
        },
    }


def _write_ecs_split(payload: dict) -> None:
    """Write outline + per-chapter JSON for ECS on-demand fetch (not APK)."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    chapters_dir = OUT_DIR / 'chapters'
    chapters_dir.mkdir(exist_ok=True)
    parts = [
        {'id': 'part.basic', 'titleZh': '初级 · 简单句', 'chapters': list(range(1, 12))},
        {'id': 'part.complex', 'titleZh': '中级 · 复句与合句', 'chapters': list(range(12, 16))},
        {'id': 'part.advanced', 'titleZh': '高级 · 简化与倒装', 'chapters': list(range(16, 23))},
    ]
    ch_by_n = {c['chapter']: c for c in payload['chapters']}
    tree = {'id': 'scaffold.root', 'titleZh': '语法脚手架', 'children': []}
    for part in parts:
        part_node = {
            'id': part['id'],
            'titleZh': part['titleZh'],
            'kind': 'part',
            'children': [],
        }
        for n in part['chapters']:
            c = ch_by_n[n]
            part_node['children'].append(
                {
                    'id': f'club.ch{n:02d}',
                    'titleZh': c['titleZh'],
                    'kind': 'chapter',
                    'chapter': n,
                    'scaffoldLeafId': c['scaffoldLeafId'],
                    'expandable': True,
                    'childrenLoaded': False,
                }
            )
        tree['children'].append(part_node)

    outline_kinds = {'root', 'branch', 'scaffold_leaf', 'chapter'}
    outline_nodes = []
    for n in payload['nodes']:
        if n.get('kind') in outline_kinds:
            slim = {k: v for k, v in n.items() if k != 'examples'}
            slim['examples'] = []
            outline_nodes.append(slim)
    outline_edges = [
        e
        for e in payload['edges']
        if e.get('relation') in ('scaffold', 'contains', 'related')
    ]
    outline = {
        'schemaVersion': payload['schemaVersion'],
        'source': payload['source'],
        'tree': tree,
        'chapters': payload['chapters'],
        'nodes': outline_nodes,
        'edges': outline_edges,
        'stats': {
            'chapters': 22,
            'outlineNodes': len(outline_nodes),
            'sectionsTotal': sum(
                1 for n in payload['nodes'] if n.get('kind') == 'section'
            ),
        },
    }
    (OUT_DIR / 'outline.json').write_text(
        json.dumps(outline, ensure_ascii=False, indent=2), encoding='utf-8'
    )
    for n in range(1, 23):
        sections = [
            x
            for x in payload['nodes']
            if x.get('kind') == 'section' and x.get('chapter') == n
        ]
        ch = next((x for x in payload['nodes'] if x.get('id') == f'club.ch{n:02d}'), None)
        edges = [
            e
            for e in payload['edges']
            if (
                e.get('from', '').startswith(f'club.ch{n:02d}')
                or e.get('to', '').startswith(f'club.ch{n:02d}')
            )
            and e.get('relation') in ('section', 'sequence', 'contains')
        ]
        children = [
            {
                'id': s['id'],
                'titleZh': s['titleZh'],
                'kind': 'section',
                'definitionZh': s.get('definitionZh', ''),
                'exampleCount': len(s.get('examples') or []),
                'examples': (s.get('examples') or [])[:8],
                'sourceUrl': s.get('sourceUrl', ''),
            }
            for s in sections
        ]
        chapter_payload = {
            'chapter': n,
            'id': f'club.ch{n:02d}',
            'titleZh': ch['titleZh'] if ch else f'第{n}章',
            'children': children,
            'edges': edges,
            'source': payload['source'],
        }
        (chapters_dir / f'{n:02d}.json').write_text(
            json.dumps(chapter_payload, ensure_ascii=False, indent=2),
            encoding='utf-8',
        )
    (OUT_DIR / 'full_graph.json').write_text(
        json.dumps(payload, ensure_ascii=False), encoding='utf-8'
    )


def main() -> None:
    content = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_CONTENT
    if not content.is_dir():
        raise SystemExit(f'content dir not found: {content}')
    payload = build(content)
    _write_ecs_split(payload)
    lines = [
        '# grammar-club → AcquireEnglish 脚手架映射\n\n',
        '| 章 | 标题 | 篇 | scaffoldLeaf |\n|---|---|---|---|\n',
    ]
    for c in payload['chapters']:
        lines.append(
            f"| {c['chapter']} | {c['titleZh']} | {c['partTitleZh']} | "
            f"`{c['scaffoldLeafId']}` |\n"
        )
    OUT_MAP.write_text(''.join(lines), encoding='utf-8')
    print(json.dumps(payload['stats'], ensure_ascii=False))
    print('wrote ECS split under', OUT_DIR)


if __name__ == '__main__':
    main()

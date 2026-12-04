"""RAZ PDF audio extraction and measured word/page alignment (no synthetic timing)."""
from __future__ import annotations

import hashlib
import re
from difflib import SequenceMatcher


def tokens(text: str) -> list[str]:
    return re.findall(r"[a-z0-9]+(?:'[a-z]+)?", text.lower().replace('’', "'"))


def resolve(doc, kind: str, value: str) -> str:
    return doc.xref_object(int(value.split()[0])) if kind == 'xref' else value


def embedded_audio(doc, page) -> list[dict]:
    """Walk annotation assets in PDF order; accept MP3 MIME, not just hex names.

    RichMedia assets may be inline dictionaries, indirect dictionaries, literal
    names, or hex names. Also support /Sound streams only when actually MPEG.
    Never treat raw PCM /Sound streams as MP3.
    """
    clips = []
    seen = set()
    kind, value = doc.xref_get_key(page.xref, 'Annots')
    annotation_refs = re.findall(r'(\d+)\s+\d+\s+R', resolve(doc, kind, value)) if kind != 'null' else []
    for annotation_ref in annotation_refs:
        annotation = int(annotation_ref)
        if doc.xref_get_key(annotation, 'Subtype')[1] not in {'/RichMedia', '/Sound', '/FileAttachment'}:
            continue
        pending = [annotation]
        visited = set()
        while pending:
            xref = pending.pop(0)
            if xref in visited:
                continue
            visited.add(xref)
            obj = doc.xref_object(xref)
            if doc.xref_is_stream(xref):
                data = doc.xref_stream(xref)
                mime = '/audio#2Fmpeg' in obj or '/audio/mpeg' in obj
                magic = data.startswith(b'ID3') or (len(data) > 1 and data[0] == 255 and data[1] & 224 == 224)
                if mime or magic:
                    digest = hashlib.sha256(data).hexdigest()
                    if digest not in seen:
                        clips.append({'data': data, 'sha256': digest, 'annotation': annotation, 'stream': xref})
                        seen.add(digest)
                continue
            if obj.lstrip().startswith('['):
                pending.extend(int(m) for m in re.findall(r'(\d+)\s+\d+\s+R', obj))
                continue
            # Ignore /P (back reference to page), appearance streams and settings.
            for key in ('RichMediaContent', 'Assets', 'Names', 'Kids', 'EF', 'F', 'UF', 'Sound', 'FS'):
                kind, value = doc.xref_get_key(xref, key)
                if kind in {'xref', 'dict', 'array'}:
                    # Inline nested EF dicts and Names arrays contain stream/filespec refs.
                    pending.extend(int(m) for m in re.findall(r'(\d+)\s+\d+\s+R', value))
    return clips


def align_page(text: str, measured: list[dict]) -> dict | None:
    """Align printed tokens to ASR words. Timing is always measured, never interpolated.

    Extra narration (title/credits) is allowed; require >=85% printed-token coverage
    and >=70% density inside the selected span. Uncertain words are not invented.
    """
    expected = tokens(text)
    actual = []
    owners = []
    for i, word in enumerate(measured):
        for token in tokens(word['text']):
            actual.append(token)
            owners.append(i)
    if not expected or not actual:
        return None
    matcher = SequenceMatcher(None, expected, actual, autojunk=False)
    pairs = [(a + k, b + k) for a, b, size in matcher.get_matching_blocks() for k in range(size)]
    if not pairs:
        return None
    coverage = len(pairs) / len(expected)
    first, last = pairs[0][1], pairs[-1][1]
    density = len(pairs) / (last - first + 1)
    if coverage < .85 or density < .70 or (len(expected) <= 4 and coverage < 1):
        return None
    selected = measured[owners[first]:owners[last] + 1]
    if any(w['duration'] <= 0 or w['start'] < 0 for w in selected):
        return None
    return {'coverage': coverage, 'density': density, 'score': coverage * density,
            'start': selected[0]['start'],
            'end': selected[-1]['start'] + selected[-1]['duration'],
            'timings': selected}


def assign_clips(texts: list[str], clips: list[dict]) -> tuple[dict, list]:
    """Content outranks annotation location. Multiple page segments can share a clip.

    Prefer the original annotation page only for equal textual matches. Repeated
    titles must not steal a narration segment already assigned to another page.
    """
    candidates = []
    for ci, clip in enumerate(clips):
        for pi, text in enumerate(texts):
            match = align_page(text, clip['words'])
            if match:
                candidates.append((match['score'], len(tokens(text)), pi == clip['page'], pi, ci, match))
    candidates.sort(key=lambda c: c[:3], reverse=True)
    assigned = {}
    occupied = {}
    for _, _, _, pi, ci, match in candidates:
        if pi in assigned:
            continue
        span = (match['start'], match['end'])
        if any(min(span[1], b) > max(span[0], a) + .02 for a, b in occupied.get(ci, [])):
            continue
        assigned[pi] = {'clip': ci, **match}
        occupied.setdefault(ci, []).append(span)
    unused = [i for i in range(len(clips)) if i not in occupied]
    return assigned, unused

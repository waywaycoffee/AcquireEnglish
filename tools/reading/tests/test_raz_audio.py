import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import pymupdf
from raz_audio import embedded_audio, assign_clips, align_page


def measured(text):
    return [{'text': w, 'start': i*.5+1, 'duration': .4} for i,w in enumerate(text.split())]


def test_wrong_page_annotation_is_mapped_by_speech_not_location():
    texts = ['A Fish Sees', 'Fred sees a friend.', 'Writing and art. Draw a picture.']
    clips = [dict(page=0, words=measured('Writing and art. Draw a picture.')),
             dict(page=1, words=measured('Fred sees a friend.'))]
    assigned, unused = assign_clips(texts, clips)
    assert 0 not in assigned
    assert assigned[2]['clip'] == 0
    assert assigned[1]['clip'] == 1
    assert unused == []


def test_measured_timestamps_are_not_proportional_or_fabricated():
    words = measured('Fred sees a friend.')
    match = align_page('Fred sees a friend.', words)
    assert match['timings'] == words
    assert align_page('Fred sees a bed.', words) is None
    assert align_page('Fred sees a friend.', [{**w, 'duration': 0} for w in words]) is None


def test_multi_page_clip_is_split_without_overlapping_spans():
    clips = [dict(page=0, words=measured('Fred sees a bed. Fred sees a cat.'))]
    assigned, unused = assign_clips(['Fred sees a bed.', 'Fred sees a cat.'], clips)
    assert set(assigned) == {0,1}
    assert assigned[0]['end'] <= assigned[1]['start']
    assert unused == []


def test_rich_media_extracts_literal_mp3_and_inline_mime_assets():
    with pymupdf.open() as doc:
        page=doc.new_page()
        stream=doc.get_new_xref();doc.update_object(stream,'<< /Type /EmbeddedFile /Subtype /audio#2Fmpeg >>');doc.update_stream(stream,b'ID3real-mp3-test')
        fs=doc.get_new_xref();doc.update_object(fs,f'<< /Type /Filespec /F (native.mp3) /EF << /F {stream} 0 R >> >>')
        annot=doc.get_new_xref();doc.update_object(annot,f'<< /Type /Annot /Subtype /RichMedia /Rect [0 0 20 20] /RichMediaContent << /Assets << /Names [(native.mp3) {fs} 0 R] >> >> >>')
        doc.xref_set_key(page.xref,'Annots',f'[{annot} 0 R]')
        clips=embedded_audio(doc,page)
        assert [c['data'] for c in clips] == [b'ID3real-mp3-test']

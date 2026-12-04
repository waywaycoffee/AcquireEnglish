import io
import json
import sys
import types
from pathlib import Path
from types import SimpleNamespace
import pytest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import raz_remote


def setup_remote(monkeypatch, tmp_path, request, valid=True):
    writes=[]
    bucket=SimpleNamespace(
        head_object=lambda key:SimpleNamespace(content_length=3,headers={'x-oss-meta-sha256':'expected' if valid else 'wrong'}),
        put_object=lambda *a,**k:writes.append(a[0]))
    oss=SimpleNamespace(_public_bucket=lambda:bucket,object_key_for_relative=lambda p:'media/'+p)
    monkeypatch.setitem(sys.modules,'dotenv',SimpleNamespace(load_dotenv=lambda *a:None))
    monkeypatch.setitem(sys.modules,'app',types.ModuleType('app'))
    monkeypatch.setitem(sys.modules,'app.config',SimpleNamespace(settings=SimpleNamespace(media_cache_dir=str(tmp_path))))
    monkeypatch.setitem(sys.modules,'app.services',SimpleNamespace(oss_storage=oss))
    monkeypatch.setattr(sys,'stdin',io.StringIO(json.dumps(request)))
    return writes


def request():
    return {'action':'publish','book_id':'raz-a-example','assets':[{'path':p,'bytes':3,'sha256':'expected'} for p in ['v2/a.mp3','v2/page.jpg','v2/cover.jpg']],
        'detail':{'book_id':'raz-a-example','audio_pipeline_version':2,'pages':[{'image':'v2/page.jpg','englishAudio':'v2/a.mp3','audioSource':'pdf_embedded','wordTimings':[{'text':'Hello','start':0,'duration':1}]}], 'title':'Example','level':'A1','raz_level':'A','series':'RAZ','built_at':'now','pipeline':'tapbook','audio_source':'pdf_embedded','license_note':'authorized','cover':'v2/cover.jpg'}}


def test_failed_oss_check_cannot_publish_partial_book(monkeypatch,tmp_path):
    writes=setup_remote(monkeypatch,tmp_path,request(),valid=False)
    with pytest.raises(ValueError,match='verification failed'):raz_remote.main()
    assert writes==[]
    assert not (tmp_path/'reading/tapbooks/raz-a-example/book.json').exists()
    assert not (tmp_path/'reading/tapbooks/catalog.json').exists()


def test_publish_preserves_other_catalog_books(monkeypatch,tmp_path,capsys):
    root=tmp_path/'reading/tapbooks';root.mkdir(parents=True)
    (root/'catalog.json').write_text(json.dumps({'version':1,'books':[{'book_id':'other'}]}))
    writes=setup_remote(monkeypatch,tmp_path,request())
    raz_remote.main()
    assert json.loads(capsys.readouterr().out)['published']=='raz-a-example'
    assert {b['book_id'] for b in json.loads((root/'catalog.json').read_text())['books']}=={'other','raz-a-example'}
    assert len(writes)==1

from types import SimpleNamespace
import json

from fastapi import FastAPI
from fastapi.testclient import TestClient
import pytest

from app.config import settings
from app.deps import get_current_user
from app.routers import content_media, foundation_media
from app.routers.app_settings_backup import AppSettingsState
from app.services import content_media as cm


@pytest.fixture
def api(tmp_path, monkeypatch):
    monkeypatch.setattr(cm, 'media_cache_root', lambda: tmp_path)
    monkeypatch.setattr(settings, 'media_publisher_user_ids', '12, 42')
    monkeypatch.setattr(cm.oss_storage, 'oss_configured', lambda: False)
    app = FastAPI()
    app.include_router(content_media.router)
    app.include_router(foundation_media.router)
    with TestClient(app) as client:
        yield client


def upload(api, ns="reading", book="book", key="story", filename="voice.mp3", route="content"):
    return api.post(f"/{route}/media/upload", data=dict(namespace=ns, book_id=book, key=key),
                    files={"file": (filename, b"audio")})


def test_upload_permissions(api):
    assert upload(api).status_code == 401
    api.app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=2)
    assert upload(api).status_code == 403
    assert upload(api, route="foundation").status_code == 403
    api.app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=42)
    assert upload(api).status_code == 200


def test_recordings_never_listed(api):
    api.app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=2)
    args = ("oral", "user_42", "shadow_1", "voice.m4a")
    first, second = (upload(api, *args).json() for _ in range(2))
    assert first["book_id"] == "user_2"
    assert first["item"]["audio_url"] != second["item"]["audio_url"]
    assert cm.rebuild_manifest("oral")["items"] == []
    cm.manifest_path("oral").write_text(json.dumps({"items": [first["item"]]}))
    assert cm.load_manifest("oral")["items"] == []
    assert upload(api, "oral", "user_2", "shadow_1", "clip.mp4").status_code == 415


def test_settings_cleaned_on_upload_and_read():
    doc = AppSettingsState.model_validate(dict(version=1, learningSettings={
        "bilibiliSessdata": "secret", "nested": [{"api_key": "secret", "voice": "mia"}],
        "translationApiSecret": "secret", "oralCoachPipelineUrl": "secret",
        "digitalHumanId": "leo",
    }, wordReviewPrefs={"daily": 20, "accessToken": "secret"}))
    assert "secret" not in doc.model_dump_json()
    assert doc.learningSettings == {"nested": [{"voice": "mia"}], "digitalHumanId": "leo"}
    assert doc.wordReviewPrefs == {"daily": 20}


def test_shared_task_visibility(tmp_path, monkeypatch):
    from app.routers import shared_subtitles as route
    from app.services import gpu_subtitle_queue as queue

    monkeypatch.setattr(settings, "media_cache_dir", str(tmp_path))
    job = queue.enqueue("BV1CS4y1v7sQ", 1, user_id=5)
    queue.enqueue("BV1CS4y1v7sQ", 1, user_id=6)
    app = FastAPI()
    app.include_router(route.router)
    with TestClient(app) as client:
        for uid in [5, 6, 7]:
            app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=uid)
            response = client.get(route.router.prefix + "/jobs/" + job["id"])
            assert response.status_code == (404 if uid == 7 else 200)
            assert "requesters" not in response.json()
            items = client.get(route.router.prefix + "/reservations").json()["items"]
            assert [x["job_id"] for x in items] == ([] if uid == 7 else [job["id"]])


@pytest.mark.parametrize("route", ["content", "foundation"])
def test_default_publish(api, monkeypatch, route):
    default = type(settings).model_fields["media_publisher_user_ids"].default
    monkeypatch.setattr(settings, "media_publisher_user_ids", default)
    assert upload(api, route=route).status_code == 401
    api.app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=2)
    assert upload(api, book="USER_42", route=route).status_code == 400
    assert upload(api, route=route).status_code == 200
    assert upload(api, route=route).status_code == 409
    monkeypatch.setattr(settings, "media_publisher_user_ids", "*,2")
    assert upload(api, route=route).status_code == 200
    monkeypatch.setattr(settings, "media_publisher_user_ids", "")
    assert upload(api, route=route).status_code == 403


def test_oss_conflict_no_local_fallback(tmp_path, monkeypatch):
    oss = cm.oss_storage

    def conflict(key, data, headers):
        assert headers["x-oss-forbid-overwrite"] == "true"
        err = RuntimeError("conflict")
        err.status = 409
        raise err

    monkeypatch.setattr(oss, "oss_configured", lambda: True)
    monkeypatch.setattr(oss, "_bucket", lambda: SimpleNamespace(put_object=conflict))
    dest = tmp_path / "story.mp3"
    with pytest.raises(FileExistsError):
        oss.create_media("reading/book/story.mp3", b"audio", dest)
    assert not dest.exists()

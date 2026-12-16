import io
from unittest.mock import Mock

from app.services import tapbook_vision as vision


def test_missing_illustration_uses_bounded_book_object(tmp_path, monkeypatch):
    monkeypatch.setattr(vision.settings, "media_cache_dir", str(tmp_path))
    book = tmp_path / "reading/tapbooks/demo"
    book.mkdir(parents=True)
    (book / "book.json").write_text("{}")
    get = Mock(return_value=io.BytesIO(b"picture"))
    monkeypatch.setattr(vision.oss_storage, "open_object_stream", get)
    monkeypatch.setattr(vision.oss_storage, "oss_configured", lambda: True)
    for path in ("../demo/test.jpg", "/test.png", "https://test.org/a.jpg", "bad.txt"):
        assert vision._read_image(book, path) is None
    assert vision._read_image(tmp_path, "a.jpg") is None
    local = book / "p.jpg"
    local.write_bytes(b"local")
    assert vision._read_image(book, "p.jpg") == b"local"
    get.assert_not_called()
    assert vision._read_image(book, "pages/p.jpg") == b"picture"
    get.assert_called_once_with("reading/tapbooks/demo/pages/p.jpg", byte_start=0, byte_end=vision._MAX_BYTES)
    monkeypatch.setattr(vision, "_MAX_BYTES", 3)
    get.return_value = io.BytesIO(b"large")
    assert vision._read_image(book, "remote.png") is None
    get.side_effect = OSError()
    assert vision._read_image(book, "remote.png") is None

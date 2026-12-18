"""Word flashcard collection: pool → card → attempt → quota gate."""

from __future__ import annotations

import os
import tempfile
from types import SimpleNamespace

_TMP_DB = os.path.join(tempfile.gettempdir(), "ae_flashcards_test.db")
if os.path.exists(_TMP_DB):
    os.remove(_TMP_DB)
os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TMP_DB}"

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.database import engine  # noqa: E402
from app.deps import get_current_user  # noqa: E402
from app.main import app  # noqa: E402
from app.services import flashcard_story  # noqa: E402

_WORDS = ["lantern", "octopus", "subway", "umbrella", "receipt"]

_STORY = {
    "story_zh": "早高峰的地铁里，一只穿西装的章鱼撑着雨伞给乘客算命，"
    "它翻出一张皱巴巴的收据当护身符，车厢灯突然全灭，只剩它头顶的灯笼还亮着。",
    "plan": {
        "who": "穿西装的章鱼",
        "where": "早高峰的地铁车厢",
        "when": "周一早上八点",
        "what": "章鱼给乘客算命",
        "why": "它想赚够钱买一副手套",
        "how": "用一张收据当护身符作法",
    },
    "slots": [
        {"n": 1, "word": "octopus", "meaning": "章鱼", "sentence": 1},
        {"n": 2, "word": "subway", "meaning": "地铁", "sentence": 1},
        {"n": 3, "word": "umbrella", "meaning": "雨伞", "sentence": 1},
        {"n": 4, "word": "receipt", "meaning": "收据", "sentence": 2},
        {"n": 5, "word": "lantern", "meaning": "灯笼", "sentence": 2},
    ],
}


@pytest.fixture()
def client(monkeypatch, request):
    # 每个测试用自己的 user_id，避免免费额度被前一个用例吃掉。
    user_id = abs(hash(request.node.name)) % 90000 + 10000

    async def fake_story(words):
        used = {w["lemma"] for w in words}
        return {
            "story_zh": _STORY["story_zh"],
            "plan": _STORY["plan"],
            "slots": [s for s in _STORY["slots"] if s["word"] in used],
        }

    monkeypatch.setattr(flashcard_story, "generate_story", fake_story)

    # 成卡后的插画是后台任务：默认 stub 掉，避免真实出图（无密钥 / 跨事件循环信号量）
    # 触发「失败退款」，让额度断言依赖执行时序。插画链路由专门用例显式调 _run_illustration。
    from app.routers import flashcards as router_mod

    monkeypatch.setattr(router_mod, "_schedule_illustration", lambda card_id: None)

    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=user_id, email="flashcard@example.com"
    )
    with TestClient(app) as c:
        c.user_id = user_id  # type: ignore[attr-defined]
        yield c
    app.dependency_overrides.pop(get_current_user, None)


def _collect(client, words):
    ids = []
    for word in words:
        resp = client.post(
            "/api/flashcards/pool",
            json={"lemma": word, "gloss": "测试释义", "module": "vocab"},
        )
        assert resp.status_code == 201, resp.text
        ids.append(resp.json()["id"])
    return ids


def test_pool_is_idempotent(client):
    first = _collect(client, ["lantern"])
    again = client.post("/api/flashcards/pool", json={"lemma": "Lantern"})
    assert again.json()["already"] is True
    assert again.json()["id"] == first[0]


def test_create_card_and_grade(client):
    ids = _collect(client, _WORDS)
    assert len(client.get("/api/flashcards/pool").json()["candidates"]) == 5

    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 201, resp.text
    card = resp.json()["card"]
    assert card["status"] == "READY"
    assert len(card["words"]) == 5
    assert card["story_zh"].startswith("早高峰")
    assert card["rarity"] == "N"  # 5 words, same module → N（8 词才到 SR）
    assert resp.json()["quota"]["free_used"] == 1

    # Consumed candidates leave the pool.
    assert client.get("/api/flashcards/pool").json()["candidates"] == []

    listed = client.get("/api/flashcards").json()["cards"]
    assert len(listed) == 1
    assert listed[0]["translated"] is False
    assert listed[0]["best_score"] == 0

    answer = (
        "On Monday morning an octopus in a suit stood on the subway floor, "
        "holding an umbrella, and read a passenger's future from a crumpled receipt "
        "while a small lantern glowed above its head."
    )
    graded = client.post(f"/api/flashcards/{card['id']}/attempt", json={"answer_en": answer})
    assert graded.status_code == 200, graded.text
    body = graded.json()
    assert body["coverage"]["missed"] == []
    assert body["score"] >= 60

    weaker = client.post(
        f"/api/flashcards/{card['id']}/attempt",
        json={"answer_en": "A lantern sat quietly on the subway seat today."},
    )
    assert weaker.status_code == 200, weaker.text
    again = client.get("/api/flashcards").json()["cards"]
    assert again[0]["translated"] is True
    assert again[0]["best_score"] == max(body["score"], weaker.json()["score"])


def test_partial_coverage_flags_missing_words(client):
    ids = _collect(client, ["violin", "penguin", "tram"])
    card = client.post("/api/flashcards", json={"pool_ids": ids}).json()["card"]
    graded = client.post(
        f"/api/flashcards/{card['id']}/attempt",
        json={"answer_en": "A penguin sat in the tram and read a book quietly."},
    ).json()
    assert graded["coverage"]["missed"] == ["violin"]
    assert graded["score"] < 100


def test_requires_three_to_five_words(client):
    ids = _collect(client, ["lantern", "octopus"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 422


def test_rejects_more_than_ten_words(client):
    """一张卡最多 10 词，11 词直接 422。"""
    ids = _collect(client, [f"cap{i}word" for i in range(11)])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 422
    assert "10" in str(resp.json())


def test_ten_words_single_module_is_sr(client):
    """10 词但只有 1 个来源模块 → SR；跨模块才升 SSR。"""
    ids = _collect(client, [f"tier{i}word" for i in range(10)])
    card = client.post("/api/flashcards", json={"pool_ids": ids}).json()["card"]
    assert len(card["words"]) == 10
    assert card["rarity"] == "SR"


def test_free_quota_blocks_fourth_card(client):
    """免费 3 张用完后第 4 张直接 402。"""
    for round_ in range(3):
        ids = _collect(client, [f"word{round_}a", f"word{round_}b", f"word{round_}c"])
        resp = client.post("/api/flashcards", json={"pool_ids": ids})
        assert resp.status_code == 201, resp.text
    ids = _collect(client, ["word3a", "word3b", "word3c"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 402
    assert "免费" in resp.json()["detail"]


def test_create_card_not_503_from_novel_kill_switch(client):
    """Novel writing kill-switch alone must not turn flashcard create into 503."""
    from app.services import novel_writing

    assert novel_writing.novel_writing_enabled() is False
    ids = _collect(client, ["novelgate_a", "novelgate_b", "novelgate_c"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 201, resp.text
    assert resp.json()["card"]["status"] == "READY"


def test_daily_success_cap_blocks_seventh_card(client, monkeypatch):
    """每天成功成卡上限 6；第 7 张返回 429。"""
    from app.routers import flashcards as router_mod

    # Bypass free quota (3) so daily cap is the binding limit.
    original_quota = router_mod._quota

    async def generous_quota(db, user_id):
        row = await original_quota(db, user_id)
        if row.free_limit < 20:
            row.free_limit = 20
            await db.commit()
            await db.refresh(row)
        return row

    monkeypatch.setattr(router_mod, "_quota", generous_quota)

    for round_ in range(6):
        ids = _collect(client, [f"day{round_}a", f"day{round_}b", f"day{round_}c"])
        resp = client.post("/api/flashcards", json={"pool_ids": ids})
        assert resp.status_code == 201, resp.text
    ids = _collect(client, ["day6a", "day6b", "day6c"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 429, resp.text
    assert "6" in resp.json()["detail"]


# ---- illustration pipeline (Ark stubbed, local media cache) ----

def test_illustration_stores_image_and_flips_status(client, tmp_path, monkeypatch):
    import asyncio

    from app.config import settings
    from app.routers import flashcards as router_mod
    from app.services import flashcard_illustration as art_svc

    monkeypatch.setattr(settings, "media_cache_dir", str(tmp_path))
    png = (
        b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
        b"\x08\x06\x00\x00\x00\x1f\x15\xc4\x89\x00\x00\x00\nIDATx\x9cc\x00\x01"
        b"\x00\x00\x05\x00\x01\r\n-\xb4\x00\x00\x00\x00IEND\xaeB`\x82"
    )

    async def fake_generate(prompt: str) -> bytes:
        assert "lantern" in prompt and "octopus" in prompt
        assert "不要出现任何文字" in prompt
        return png

    monkeypatch.setattr(art_svc, "generate_png", fake_generate)

    ids = _collect(client, ["lantern", "octopus", "violin"])
    card_id = client.post("/api/flashcards", json={"pool_ids": ids}).json()["card"]["id"]

    asyncio.run(router_mod._run_illustration(card_id))

    body = client.get(f"/api/flashcards/{card_id}").json()["card"]
    assert body["status"] == "ILLUSTRATED"
    # 3 words → N; illustration does not promote N→UR
    assert body["rarity"] == "N"
    uid = client.user_id
    assert body["image_url"].endswith(f"/media/misc/flashcards/{uid}/{card_id}.png")
    stored = tmp_path / "misc" / "flashcards" / str(uid) / f"{card_id}.png"
    assert stored.read_bytes() == png


def test_ssr_promotes_to_ur_after_illustration(client, tmp_path, monkeypatch):
    import asyncio

    from app.config import settings
    from app.routers import flashcards as router_mod
    from app.services import flashcard_illustration as art_svc

    monkeypatch.setattr(settings, "media_cache_dir", str(tmp_path))
    png = (
        b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
        b"\x08\x06\x00\x00\x00\x1f\x15\xc4\x89\x00\x00\x00\nIDATx\x9cc\x00\x01"
        b"\x00\x00\x05\x00\x01\r\n-\xb4\x00\x00\x00\x00IEND\xaeB`\x82"
    )

    async def fake_generate(prompt: str) -> bytes:
        return png

    monkeypatch.setattr(art_svc, "generate_png", fake_generate)

    ids = []
    for word, module in (
        ("alpha", "vocab"),
        ("bravo", "video"),
        ("charlie", "reading"),
        ("delta", "vocab"),
        ("echo", "video"),
        ("foxtrot", "reading"),
        ("golf", "vocab"),
        ("hotel", "video"),
        ("india", "reading"),
        ("juliet", "vocab"),
    ):
        resp = client.post(
            "/api/flashcards/pool",
            json={"lemma": word, "gloss": "x", "module": module},
        )
        assert resp.status_code == 201, resp.text
        ids.append(resp.json()["id"])
    card = client.post("/api/flashcards", json={"pool_ids": ids}).json()["card"]
    assert card["rarity"] == "SSR"
    asyncio.run(router_mod._run_illustration(card["id"]))
    again = client.get(f"/api/flashcards/{card['id']}").json()["card"]
    assert again["status"] == "ILLUSTRATED"
    assert again["rarity"] == "UR"


def test_illustration_failure_marks_failed(client, monkeypatch):
    import asyncio

    from app.routers import flashcards as router_mod
    from app.services import flashcard_illustration as art_svc

    async def boom(prompt: str) -> bytes:
        raise art_svc.IllustrationError("ARK_API_KEY 未配置")

    monkeypatch.setattr(art_svc, "generate_png", boom)

    ids = _collect(client, ["viola", "cello", "oboe"])
    created = client.post("/api/flashcards", json={"pool_ids": ids})
    assert created.status_code == 201, created.text
    assert created.json()["quota"]["free_used"] == 1
    card_id = created.json()["card"]["id"]
    asyncio.run(router_mod._run_illustration(card_id))

    body = client.get(f"/api/flashcards/{card_id}").json()["card"]
    assert body["status"] == "FAILED"
    assert body["image_url"] == ""
    # PRD: illustration failure refunds the create charge once.
    assert client.get("/api/flashcards/quota").json()["free_used"] == 0

    # Idempotent: re-running FAILED path must not drive free_used negative.
    asyncio.run(router_mod._run_illustration(card_id))
    assert client.get("/api/flashcards/quota").json()["free_used"] == 0
    assert client.get(f"/api/flashcards/{card_id}").json()["card"]["status"] == "FAILED"


def test_illustration_failure_refund_is_idempotent(client, monkeypatch):
    import asyncio

    from app.routers import flashcards as router_mod
    from app.services import flashcard_illustration as art_svc

    async def boom(prompt: str) -> bytes:
        raise art_svc.IllustrationError("boom")

    monkeypatch.setattr(art_svc, "generate_png", boom)

    ids = _collect(client, ["flute", "harp", "drum"])
    card_id = client.post("/api/flashcards", json={"pool_ids": ids}).json()["card"]["id"]
    assert client.get("/api/flashcards/quota").json()["free_used"] == 1

    asyncio.run(router_mod._run_illustration(card_id))
    assert client.get("/api/flashcards/quota").json()["free_used"] == 0

    # Second failure after refunded must not refund again (still 0, not wrapping).
    asyncio.run(router_mod._run_illustration(card_id))
    assert client.get("/api/flashcards/quota").json()["free_used"] == 0

    # A later successful create still charges from the refunded balance.
    ids2 = _collect(client, ["piano", "organ", "lute"])
    again = client.post("/api/flashcards", json={"pool_ids": ids2})
    assert again.status_code == 201, again.text
    assert again.json()["quota"]["free_used"] == 1


def _test_db_path() -> str:
    # Full-suite collection can initialize the API engine before this module
    # sets DATABASE_URL. Seed the same SQLite file the test client queries.
    assert engine.url.get_backend_name() == "sqlite"
    assert engine.url.database and engine.url.database != ":memory:"
    return engine.url.database


def _seed_pack(user_id: int, quantity: int = 10) -> None:
    """直接写库塞一张加量包权益（跳过支付链路）。"""
    import sqlite3

    conn = sqlite3.connect(_test_db_path())
    try:
        conn.execute(
            "INSERT OR REPLACE INTO user_entitlements "
            "(user_id, asset_kind, asset_ref, source, status, quantity, meta_json) "
            "VALUES (?, 'efficiency', 'flashcard_pack', 'test', 'active', ?, '{}')",
            (user_id, quantity),
        )
        conn.commit()
    finally:
        conn.close()


def test_pack_sku_catalog(client):
    """/packs 暴露两个加量包 SKU 与剩余张数。"""
    body = client.get("/api/flashcards/packs").json()
    assert body["pack_left"] == 0
    skus = {s["sku_code"]: s for s in body["skus"]}
    assert skus["flashcard.pack.10"]["cards"] == 10
    assert skus["flashcard.pack.10"]["price"] == 7.0
    assert skus["flashcard.pack.10"]["unit_price"] == 0.7
    assert skus["flashcard.pack.30"]["cards"] == 30
    assert skus["flashcard.pack.30"]["price"] == 18.0
    assert skus["flashcard.pack.30"]["unit_price"] == 0.6
    assert skus["flashcard.pack.30"]["duration_days"] == 180


def test_pack_takes_over_after_free_quota(client):
    """免费 3 张用完后，加量包接上；每抽一张扣 1，用尽后 402 提到加量包。"""
    _seed_pack(client.user_id, quantity=2)
    assert client.get("/api/flashcards/quota").json()["pack_left"] == 2

    for round_ in range(3):
        ids = _collect(client, [f"pack{round_}a", f"pack{round_}b", f"pack{round_}c"])
        assert client.post(
            "/api/flashcards", json={"pool_ids": ids}
        ).status_code == 201

    # 免费额度已尽，第 4、5 张走加量包
    for round_ in range(3, 5):
        ids = _collect(client, [f"pack{round_}a", f"pack{round_}b", f"pack{round_}c"])
        resp = client.post("/api/flashcards", json={"pool_ids": ids})
        assert resp.status_code == 201, resp.text
        assert resp.json()["card"]["id"]
    assert client.get("/api/flashcards/quota").json()["pack_left"] == 0

    ids = _collect(client, ["pack5a", "pack5b", "pack5c"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 402
    assert "加量包" in resp.json()["detail"]


def _seed_monthly(user_id: int, month_limit: int = 1) -> None:
    """把用户的闪卡额度行改成已订阅状态（1 张月度额度，到期日在一年后）。"""
    import sqlite3
    from datetime import datetime, timedelta

    key = datetime.now().date().isoformat()[:7]
    expires = (datetime.now() + timedelta(days=365)).strftime(
        "%Y-%m-%d %H:%M:%S.000000+00:00"
    )
    conn = sqlite3.connect(_test_db_path())
    try:
        conn.execute(
            "INSERT INTO user_flashcard_quotas "
            "(user_id, free_used, free_limit, plan, period_key, month_used, "
            "month_limit, pass_expires) "
            "VALUES (?, 0, 3, 'monthly', ?, 0, ?, ?) "
            "ON CONFLICT(user_id) DO UPDATE SET "
            "plan='monthly', period_key=excluded.period_key, "
            "month_used=0, month_limit=excluded.month_limit, "
            "pass_expires=excluded.pass_expires",
            (user_id, key, month_limit, expires),
        )
        conn.commit()
    finally:
        conn.close()


def test_subscription_is_exclusive(client):
    """独占订阅：订阅期内只吃月度额度，免费与加量包都不动；用尽即 402。"""
    _seed_monthly(client.user_id, month_limit=1)
    _seed_pack(client.user_id, quantity=3)

    ids = _collect(client, ["sub_a", "sub_b", "sub_c"])
    first = client.post("/api/flashcards", json={"pool_ids": ids})
    assert first.status_code == 201, first.text
    quota = client.get("/api/flashcards/quota").json()
    assert quota["plan"] == "monthly"
    assert quota["month_left"] == 0
    assert quota["free_used"] == 0       # 免费额度没被吃掉
    assert quota["pack_left"] == 3       # 加量包没被吃掉
    assert quota["subscription_exclusive"] is True

    ids2 = _collect(client, ["sub_d", "sub_e", "sub_f"])
    second = client.post("/api/flashcards", json={"pool_ids": ids2})
    assert second.status_code == 402
    assert "订阅" in second.json()["detail"]
    assert client.get("/api/flashcards/quota").json()["pack_left"] == 3


def test_badge_parse_tolerates_missing_y_key():
    from app.services.flashcard_badges import _parse

    raw = '[{"n":1,"x":0.38,0.51},{"n":2,"x":0.61,"y":0.92}]'
    got = _parse(raw)
    assert got == [
        {"n": 1.0, "x": 0.38, "y": 0.51},
        {"n": 2.0, "x": 0.61, "y": 0.92},
    ]


def test_badge_paint_skips_single_word():
    import asyncio

    from app.services.flashcard_badges import label_image

    png = b"\x89PNG\r\n\x1a\nfake"
    out = asyncio.run(label_image(png, [{"lemma": "pot", "gloss": "锅"}]))
    assert out == png

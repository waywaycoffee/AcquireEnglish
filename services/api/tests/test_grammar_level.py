"""接口链路测试：讲解→练习→应用→boss→点亮，以及错题进复习池。

跑法：cd integration/backend && python3 -m pytest tests -q
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

# 本测试用 X-User-Id 冒充用户，需要显式打开开关（线上不设）
os.environ.setdefault("GRAMMAR_ALLOW_USER_HEADER", "1")

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
# kit 内：ROOT=backend，包在 ROOT/grammar_level；仓库内：ROOT=services/api，包在 ROOT/app/grammar_level
_APP = ROOT / "app"
sys.path.insert(0, str(_APP if _APP.exists() else ROOT))

import importlib

router_module = importlib.import_module("grammar_level.router")

def _find_pack() -> Path:
    import os
    cands = [
        os.getenv("GRAMMAR_PACK_PATH"),
        # 测试需要 draft 关卡来验 409，优先带未填题位的试点包
        str(ROOT / "data" / "grammar_level" / "pack.tense.json"),
        str(ROOT / "data" / "grammar_level" / "pack.live.json"),
        str(ROOT.parent / "pack.tense.pilot.json"),                 # kit 内
        str(Path(__file__).resolve().parents[3] / "pack.tense.pilot.json"),  # 仓库根
    ]
    for c in cands:
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 pack，设置 GRAMMAR_PACK_PATH 或先执行 install_into_repo.sh")


PACK = _find_pack()


@pytest.fixture()
def client(tmp_path):
    router_module._PACK_PATH = PACK
    router_module._DB_PATH = tmp_path / "progress.db"
    router_module._service = None
    app = FastAPI()
    app.include_router(router_module.router, prefix="/api")
    app.include_router(router_module.writing_router, prefix="/api")
    with TestClient(app) as c:
        yield c
    router_module._service = None


H = {"X-User-Id": "u-test"}
B = "/api/grammar"


def test_path_starts_with_only_first_teach_level(client):
    data = client.get(f"{B}/path", headers=H).json()
    point = data["units"][0]["points"][0]
    assert point["id"] == "G-PRES-SIMPLE"
    states = {lv["id"]: lv["state"] for lv in point["levels"]}
    assert states["L-PS-1"] == "available"
    assert states["L-PS-2"] == "locked"
    # 跨点前置：第二个时态点整点锁着
    assert data["units"][0]["points"][1]["state"] == "locked"


def test_teach_viewed_unlocks_drill(client):
    assert client.post(f"{B}/level/L-PS-1/viewed", headers=H).json()["state"] == "passed"
    detail = client.get(f"{B}/level/L-PS-2", headers=H).json()
    assert detail["state"] == "available"
    assert len(detail["items"]) == 3
    # 讲解卡随 level 详情下发，前端不需要另拉目录
    assert detail["point"]["teach_cards"]


def test_submit_three_stars_and_unlock_apply(client):
    client.post(f"{B}/level/L-PS-1/viewed", headers=H)
    res = client.post(f"{B}/level/L-PS-2/submit", headers=H, json={"responses": {
        "ps-01": "B", "ps-02": ["B"], "ps-03": {"b1": "do not like"},
    }}).json()
    assert res["passed"] and res["stars"] == 3 and res["accuracy"] == 1.0
    assert res["best_stars"] == 3
    assert res["feedback"][2]["answer"]
    assert client.get(f"{B}/level/L-PS-3", headers=H).json()["state"] == "available"


def test_wrong_answer_goes_to_review_pool(client):
    client.post(f"{B}/level/L-PS-1/viewed", headers=H)
    res = client.post(f"{B}/level/L-PS-2/submit", headers=H, json={"responses": {
        "ps-01": "A", "ps-02": "B", "ps-03": {"b1": "don't like"},
    }}).json()
    assert res["wrong"] == 1 and res["stars"] == 1 and res["passed"]
    review = client.get(f"{B}/review", headers=H).json()
    # 刚错的题当天到期，第二天才进 due（这里查未来一天应能看到）
    assert review["count"] == 0
    from datetime import date, timedelta
    from grammar_level import service as svc_mod
    svc = router_module._service
    due = svc.store.due_review("u-test", limit=5, on=date.today() + timedelta(days=1))
    assert due and due[0]["item_id"] == "ps-01"


def test_review_replays_original_level_and_correct_answer_clears_queue(client):
    client.post(f"{B}/level/L-PS-1/viewed", headers=H)
    client.post(f"{B}/level/L-PS-2/submit", headers=H, json={"responses": {
        "ps-01": "A", "ps-02": "B", "ps-03": {"b1": "don't like"},
    }})
    svc = router_module._service
    with svc.store._conn() as conn:
        conn.execute("UPDATE review_items SET due_on='2000-01-01' WHERE user_id=?", ("u-test",))
    review = client.get(f"{B}/review", headers=H).json()
    assert review["count"] == 1
    row = review["items"][0]
    assert row["level_id"] == "L-PS-2"
    assert row["point_title"] and row["level_title"]
    assert client.get(f"{B}/review", headers={"X-User-Id": "another-user"}).json()["count"] == 0
    result = client.post(f"{B}/level/{row['level_id']}/submit", headers=H, json={"responses": {
        "ps-01": "B", "ps-02": "B", "ps-03": {"b1": "don't like"},
    }})
    assert result.status_code == 200
    assert result.json()["passed"]
    assert client.get(f"{B}/review", headers=H).json()["count"] == 0


def test_boss_gate_and_point_mastered(client):
    client.post(f"{B}/level/L-PS-1/viewed", headers=H)
    client.post(f"{B}/level/L-PS-2/submit", headers=H, json={"responses": {
        "ps-01": "B", "ps-02": "B", "ps-03": {"b1": "don't like"}}})
    # apply 关要求 75%：先只对一题，应判不过
    bad = client.post(f"{B}/level/L-PS-3/submit", headers=H, json={"responses": {
        "ps-04": "Does Tom play the piano every evening?",
        "ps-05": ["t1", "t3", "t2", "t4", "t5", "t6", "t7"]}}).json()
    assert not bad["passed"]
    ok = client.post(f"{B}/level/L-PS-3/submit", headers=H, json={"responses": {
        "ps-04": "does tom play the piano every evening",
        "ps-05": ["t1", "t2", "t3", "t4", "t5", "t6", "t7"]}}).json()
    assert ok["stars"] == 3
    assert client.get(f"{B}/level/L-PS-4", headers=H).json()["state"] == "available"

    boss = client.post(f"{B}/level/L-PS-4/submit", headers=H, json={"responses": {
        "ps-06": {"span": [11, 16], "replacement": "doesn't"},
        "ps-07": "He doesn't go to school by bike.",
        "ps-08": "My mother gets up at six every morning."}}).json()
    assert boss["passed"] and boss["stars"] == 3
    assert boss["point_state"] == "mastered"
    mastery = client.get(f"{B}/mastery", headers=H).json()
    assert mastery["points"][0]["stars"] == 9


def test_teach_level_rejects_submit(client):
    r = client.post(f"{B}/level/L-PS-1/submit", headers=H, json={"responses": {}})
    assert r.status_code == 400


def test_draft_level_returns_409(client):
    r = client.post(f"{B}/level/L-PP-2/submit", headers=H, json={"responses": {}})
    assert r.status_code == 409


def test_unknown_level_404(client):
    assert client.get(f"{B}/level/NOPE", headers=H).status_code == 404


def test_lint_endpoint(client):
    r = client.post(f"{B}/lint", json={"text": "My mother get up at six."})
    body = r.json()
    assert body["issues"] and body["issues"][0]["suggestions"] == ["gets"]
    assert body["issues"][0]["source"] == "local-agreement"


def test_writing_endpoint_maps_and_degrades(client, monkeypatch):
    from grammar_level import writing

    monkeypatch.setattr(writing, "_post_check", lambda text, language: {
        "matches": [{
            "message": "Use an instead of a", "offset": 0, "length": 1,
            "replacements": [{"value": "An"}],
            "rule": {"id": "EN_A_VS_AN", "category": {"id": "GRAMMAR"}},
        }]
    })
    writing._CACHE.clear()
    r = client.post("/api/writing/correct", json={"text": "A apple is here."})
    assert r.status_code == 200
    assert r.json()["matches"][0]["zh_hint"].startswith("冠词")

    monkeypatch.setattr(writing, "_post_check", lambda text, language: (_ for _ in ()).throw(OSError()))
    writing._CACHE.clear()
    r2 = client.post("/api/writing/correct", json={"text": "A banana is here."})
    assert r2.status_code == 200 and r2.json()["degraded"] is True


def test_locked_drill_cannot_be_submitted_or_award_progress(client):
    response = client.post(f"{B}/level/L-PS-2/submit", headers=H, json={"responses": {
        "ps-01": "B", "ps-02": "B", "ps-03": {"b1": "do not like"}}})
    assert response.status_code == 403
    detail = client.get(f"{B}/level/L-PS-2", headers=H).json()
    assert detail["state"] == "locked"
    assert detail["progress"]["best_stars"] == 0
    assert not detail["progress"]["attempted"]


def test_locked_cross_point_teach_cannot_be_marked_viewed(client):
    response = client.post(f"{B}/level/L-PP-1/viewed", headers=H)
    assert response.status_code == 403
    assert not client.get(f"{B}/level/L-PP-1", headers=H).json()["progress"]["viewed"]


def test_boss_cannot_be_submitted_before_prerequisites(client):
    client.post(f"{B}/level/L-PS-1/viewed", headers=H)
    assert client.post(f"{B}/level/L-PS-4/submit", headers=H, json={"responses": {}}).status_code == 403


def test_viewed_returns_the_newly_available_exercise(client):
    response = client.post(f"{B}/level/L-PS-1/viewed", headers=H).json()
    assert response["next_level_id"] == "L-PS-2"


def test_completion_prefers_same_point_over_global_recommendation(client, monkeypatch):
    from grammar_level import service as svc_mod
    monkeypatch.setattr(svc_mod.engine, "next_level", lambda *args: {"id": "unrelated-level"})
    viewed = client.post(f"{B}/level/L-PS-1/viewed", headers=H).json()
    assert viewed["next_level_id"] == "L-PS-2"
    submitted = client.post(f"{B}/level/L-PS-2/submit", headers=H, json={"responses": {
        "ps-01": "B", "ps-02": "B", "ps-03": {"b1": "do not like"}}}).json()
    assert submitted["passed"]
    assert submitted["next_level_id"] == "L-PS-3"

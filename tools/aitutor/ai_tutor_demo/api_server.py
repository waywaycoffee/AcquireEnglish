"""HTTP 服务（可选）：非流式 + 流式两个入口，给 App/H5 调用。

依赖：pip install fastapi uvicorn
启动：uvicorn api_server:app --reload --port 8000

接口原则：状态由服务端持有，前端只发"用户输入"和"界面事件"，不自己推进环节。
"""
from typing import Dict

from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from copy_loader import copy
from fsm import TutorSession
import streaming

app = FastAPI(title="AI Tutor FSM API")

_sessions: Dict[str, TutorSession] = {}


def _get(uid: str) -> TutorSession:
    if uid not in _sessions:
        _sessions[uid] = TutorSession(user_id=uid)
    return _sessions[uid]


class StartReq(BaseModel):
    user_id: str


class ChatReq(BaseModel):
    user_id: str
    text: str


class EventReq(BaseModel):
    user_id: str
    event: str


class WordReq(BaseModel):
    user_id: str
    word: str
    meaning: str = ""
    pos: str = ""


class ReviewReq(BaseModel):
    user_id: str
    word: str
    rating: str


@app.post("/session/start")
def start(req: StartReq):
    s = _get(req.user_id)
    return {
        "state": s.state,
        "ui_title": copy.get(f"states.{s.state}.ui_title"),
        "enter_copy": copy.get(f"states.{s.state}.enter"),
        "level": s.mem.get_level(s.user_id),
    }


@app.post("/chat")
def chat(req: ChatReq):
    """非流式：适合文字作答、日志回放。"""
    s = _get(req.user_id)
    res = s.chat(req.text)
    return {**res, "ui_title": copy.get(f"states.{res['state']}.ui_title")}


@app.post("/chat/stream")
def chat_stream_endpoint(req: ChatReq):
    """流式：SSE，前端按 sentence 事件送 TTS，按 delta 事件出字幕。"""
    s = _get(req.user_id)

    def gen():
        s.cancel_event = streaming.controller.begin(req.user_id)
        try:
            for event in streaming.stream_reply(s, req.text):
                yield streaming.sse(event)
        finally:
            streaming.controller.finish(req.user_id)
            s.cancel_event = None

    return StreamingResponse(
        gen(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@app.post("/chat/abort")
def chat_abort(req: StartReq):
    """打断当前生成。前端还应同时断开 /chat/stream 的 HTTP 连接。"""
    ok = streaming.controller.cancel(req.user_id)
    return {"cancelled": ok}


@app.post("/event")
def event(req: EventReq):
    s = _get(req.user_id)
    res = s.event(req.event)
    if not res["ok"]:
        raise HTTPException(status_code=400, detail=res["error"])
    res["ui_title"] = copy.get(f"states.{res['state']}.ui_title")
    res["enter_copy"] = copy.get(f"states.{res['state']}.enter")
    return res


@app.post("/word")
def word(req: WordReq):
    return _get(req.user_id).add_word(req.word, req.meaning, req.pos)


@app.post("/review")
def review(req: ReviewReq):
    if req.rating not in ("hard", "mid", "easy"):
        raise HTTPException(status_code=400, detail="rating 必须为 hard/mid/easy")
    return _get(req.user_id).review_word(req.word, req.rating)


@app.get("/copy")
def get_copy(key: str):
    value = copy.get(key)
    if not value:
        raise HTTPException(status_code=404, detail="未找到该文案 key")
    return {"key": key, "value": value}


@app.get("/state")
def state(user_id: str):
    s = _get(user_id)
    return {
        "state": s.state,
        "level": s.mem.get_level(user_id),
        "top_errors": s.mem.top_errors(user_id),
        "due_words": s.mem.due_words(user_id),
        "new_words": s.new_words,
    }

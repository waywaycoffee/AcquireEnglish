"""Anonymous vendor receipts for the digital tutor. No service dependencies."""
from __future__ import annotations

import asyncio
import hashlib
import logging
import math
import os
import re
import sqlite3
import uuid
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Any, Mapping

CHINA = timezone(timedelta(hours=8))
RATE_DATE = "2026-12-16"
TEACHERS = frozenset(
    "mia leo emma arun olivia luna nora ivy alexander adrian james ryan finley miles ruby sophie".split()
)
# Amounts in billionths of a yuan, including fractional cents. Never sum floats.
SCALE = 1_000_000_000
REALTIME = {"qwen3.8-omni-flash-realtime", "qwen-audio-3.1-realtime-flash"}
_OMNI_RATES = {
    # million input non-audio, audio, million output text, audio
    "cn-beijing": ("1.5", "6", "4.5", "12"),
    "ap-southeast-1": ("1.677", "6.781", "5.104", "13.636"),
}
_TTS_CHARS = {
    "cn-beijing": {"qwen-audio-3.0-tts-flash": "1", "qwen-audio-3.0-tts-plus": "1.4",
                   "qwen-audio-3.1-tts-plus": "1.4"},
    "ap-southeast-1": {"qwen-audio-3.0-tts-flash": "1.12413", "qwen-audio-3.0-tts-plus": "1.49884",
                      "qwen-audio-3.1-tts-plus": "2.19"},
}
_LOG = logging.getLogger(__name__)


def ledger_path() -> Path:
    return Path(os.getenv("AE_COACH_COST_DB") or
                Path.home() / ".local/state/acquireenglish/coach-costs.sqlite3").expanduser()


@contextmanager
def ledger(path=None, *, readonly=False):
    path = Path(path or ledger_path()).expanduser().resolve()
    if readonly:
        db = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=2)
    else:
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.close(os.open(path, os.O_CREAT | os.O_WRONLY, 0o600))
        db = sqlite3.connect(path, timeout=3)
    try:
        db.row_factory = sqlite3.Row
        # Concurrent first writers may race on PRAGMA journal_mode=WAL,
        # which can fail immediately even with a busy timeout. Keep the
        # existing journal mode and serialize only the initial schema setup.
        if not readonly and db.execute("PRAGMA user_version").fetchone()[0] == 0:
            db.executescript("""
                BEGIN IMMEDIATE;
                CREATE TABLE IF NOT EXISTS calls(
                    receipt TEXT PRIMARY KEY, day TEXT NOT NULL, time TEXT NOT NULL,
                    source TEXT, kind TEXT, provider TEXT, model TEXT, region TEXT,
                    teacher TEXT, session TEXT, input_tokens INTEGER, output_tokens INTEGER,
                    input_audio_tokens INTEGER, output_audio_tokens INTEGER,
                    cached_tokens INTEGER, units REAL, unit TEXT, measured INTEGER,
                    price_nano INTEGER, status TEXT, rate TEXT, cancelled INTEGER,
                    first_audio_ms INTEGER
                );
                CREATE INDEX IF NOT EXISTS calls_day ON calls(day);
                CREATE TABLE IF NOT EXISTS bills(
                    day TEXT, provider TEXT, model TEXT, paid_nano INTEGER NOT NULL,
                    PRIMARY KEY(day, provider, model)
                );
                PRAGMA user_version=1;
                COMMIT;
            """)
        with db:
            yield db
    finally:
        db.close()


def _tag(value, default="unknown"):
    value = str(value or "").strip().lower()
    return value if re.fullmatch(r"[a-z0-9][a-z0-9_.:-]{0,95}", value) and not value.startswith(("sk-", "bearer")) else default


def _hash(*parts):
    return hashlib.sha256("|".join(map(str, parts)).encode()).hexdigest()[:32]


def _n(data, *keys):
    for key in keys:
        value = data.get(key)
        if type(value) is int and 0 <= value < 2**60:
            return value
    return None


def _mapping(value):
    return value if isinstance(value, Mapping) else {}


def _tokens(usage, side):
    legacy = "prompt" if side == "input" else "completion"
    total = _n(usage, side + "_tokens", legacy + "_tokens")
    detail = _mapping(usage.get(side + "_tokens_details") or usage.get(legacy + "_tokens_details")
                      or usage.get(side + "_token_details"))
    audio = _n(detail, "audio_tokens", "audio")
    if audio is None:
        audio = _n(usage, side + "_audio_tokens")
    text = _n(detail, "text_tokens", "text")
    if total is None and audio is not None and text is not None:
        total = audio + text + (_n(detail, "image_tokens") or 0) + (_n(detail, "video_tokens") or 0)
    return total, audio


def _price(row, now):
    model, vendor, region = row["model"], row["provider"], row["region"]
    i, o = row["input_tokens"], row["output_tokens"]
    ai, ao = row["input_audio_tokens"], row["output_audio_tokens"]
    cached, units = row["cached_tokens"], row["units"]

    def per_million(*pairs):
        return round(sum(n * Decimal(p) * 1000 for n, p in pairs))

    if vendor == "dashscope" and region in _OMNI_RATES:
        a, b, c, d = _OMNI_RATES[region]
        if model in REALTIME:
            if i == 0 and ai is None:
                ai = 0
            if o == 0 and ao is None:
                ao = 0
            if None in (i, o, ai, ao) or ai > i or ao > o:
                return None, "incomplete"
            return per_million((i - ai, a), (ai, b), (o - ao, c), (ao, d)), "omni"
        if model == "qwen-max" and region == "cn-beijing":
            if i is None or o is None or cached:
                return None, "incomplete"
            return per_million((i, "2.4"), (o, "9.6")), "text"
        if model == "qwen-audio-3.1-tts-flash":
            if i is None or o is None:
                return None, "incomplete"
            return per_million((i, a), (o, d)), "tts-tokens"
        if model in _TTS_CHARS[region]:
            if units is None or row["unit"] != "characters":
                return None, "incomplete"
            return round(Decimal(str(units)) * Decimal(_TTS_CHARS[region][model]) * 100000), "characters"
        if model in {"qwen3-asr-flash", "qwen3-asr-flash-filetrans", "qwen3-asr-flash-realtime"}:
            if units is None or row["unit"] != "seconds":
                return None, "incomplete"
            rate = (330000 if region == "cn-beijing" else 660000) if model.endswith("-realtime") else (
                220000 if region == "cn-beijing" else 260000)
            return round(Decimal(str(units)) * rate), "seconds"
    if vendor == "deepseek" and model in {
        "deepseek-flash", "deepseek-v4-flash", "deepseek-v4-flash-vision-exp",
        "deepseek-v4.1-flash", "deepseek-v4.1-flash-1214", "deepseek-v4-pro", "deepseek-v4-pro-0813"
    }:
        if None in (i, o, cached) or cached > i:
            return None, "incomplete"
        holidays = os.getenv("AE_COACH_HOLIDAYS", "").split(",")
        peak = (now.weekday() < 5 and (9 <= now.hour < 12 or 14 <= now.hour < 18)
                and row["day"] not in holidays)
        hit, miss, out = ("0.15", "4.5", "13.5") if "-pro" in model else ("0.02", "1", "4")
        price = per_million((cached, hit), (i - cached, miss), (o, out))
        return price * (2 if peak else 1), "peak" if peak else "offpeak"
    return None, "unknown_model"


def receipt(*, source, provider, model, usage=None, request_id="", session_id="",
            teacher="", kind="chat", units=None, unit="", measured=True, region="",
            cancelled=False, first_audio_ms=None, now=None):
    now = (now or datetime.now(CHINA)).astimezone(CHINA)
    provider = _tag(provider)
    if provider in {"bailian", "aliyun", "qwen", "aliyun_dashscope"}:
        provider = "dashscope"
    model = _tag(model)
    region = _tag(region or os.getenv("AE_COACH_COST_REGION", "cn-beijing"))
    data = _mapping(usage)
    i, ai = _tokens(data, "input")
    o, ao = _tokens(data, "output")
    cached = _n(data, "prompt_cache_hit_tokens", "cache_read_input_tokens")
    if cached is None:
        cached = _n(_mapping(data.get("prompt_tokens_details") or data.get("input_tokens_details")),
                    "cached_tokens")
    miss = _n(data, "prompt_cache_miss_tokens")
    if i is not None and miss is not None and cached is None and miss <= i:
        cached = i - miss
    if i is None and cached is not None and miss is not None:
        i = cached + miss
    if unit not in {"characters", "seconds"} or type(units) not in (int, float) or not (
            0 <= units < 1e12 and math.isfinite(units)):
        unit, units = "", None
    row = dict(
        receipt=_hash(provider, model, request_id or uuid.uuid4().hex),
        day=now.date().isoformat(), time=now.strftime("%H:%M:%S"),
        source=_tag(source), kind=_tag(kind), provider=provider, model=model, region=region,
        teacher=_tag(teacher) if _tag(teacher) in TEACHERS else "",
        session=_hash(source, session_id)[:16] if session_id else "",
        input_tokens=i, output_tokens=o, input_audio_tokens=ai, output_audio_tokens=ao,
        cached_tokens=cached, units=units, unit=unit, measured=int(bool(measured)),
        cancelled=int(bool(cancelled)),
        first_audio_ms=first_audio_ms if type(first_audio_ms) is int and 0 <= first_audio_ms < 3600000 else None,
    )
    price, basis = _price(row, now)
    if all(x is None for x in (i, o, ai, ao, units)):
        price, basis = None, "missing_usage"
    if provider == "deepseek" and miss is not None and i is not None and cached is not None and miss + cached != i:
        price, basis = None, "incomplete"
    row.update(price_nano=price, status="priced" if price is not None else basis,
               rate=f"{RATE_DATE}/{basis}" if price is not None else "")
    return row


def record_usage(**kwargs):
    """Duplicate response IDs are a no-op. Failure never retries a paid request."""
    if os.getenv("AE_COACH_COST_DB") == "off" or (
        "PYTEST_CURRENT_TEST" in os.environ and not os.getenv("AE_COACH_COST_DB")
    ):
        return False
    try:
        row = receipt(**kwargs)
        with ledger() as db:
            return db.execute(
                "INSERT INTO calls (" + ",".join(row) + ") VALUES (" +
                ",".join(":" + key for key in row) + ") ON CONFLICT(receipt) DO NOTHING", row
            ).rowcount == 1
    except Exception as exc:
        _LOG.warning("Coach usage write failed (%s)", type(exc).__name__)
        return False


async def record_usage_async(**kwargs: Any) -> bool:
    return await asyncio.to_thread(record_usage, **kwargs)


def read_period(start, end, *, path=None, limit=None):
    """Read a consistent, inclusive China-day snapshot. A read cannot create a DB."""
    rows, bills = [], []
    path = Path(path or ledger_path())
    if not path.exists():
        return rows, bills
    with ledger(path, readonly=True) as db:
        db.execute("BEGIN")
        query = "SELECT * FROM calls WHERE day BETWEEN ? AND ? ORDER BY day DESC, time DESC, rowid DESC LIMIT ?"
        for row in db.execute(query, (start, end, limit + 1 if limit else -1)):
            if limit and len(rows) == limit:
                raise OverflowError("记录过多，请缩短日期范围或用命令行导出")
            data = dict(row)
            data.pop("receipt")
            nano = data.pop("price_nano")
            data["price_cny"] = nano / SCALE if nano is not None else None
            rows.append(data)
        for row in db.execute("SELECT * FROM bills WHERE day BETWEEN ? AND ? ORDER BY day DESC", (start, end)):
            data = dict(row)
            data["paid_cny"] = data.pop("paid_nano") / SCALE
            bills.append(data)
    return rows, bills


def period(days=30, day=None):
    from datetime import date
    end = date.fromisoformat(day) if day else datetime.now(CHINA).date()
    start = end if day else end - timedelta(days=days - 1)
    return start.isoformat(), end.isoformat()


def overview(start, end, path=None):
    path = Path(path or ledger_path())
    if not path.exists():
        return {"models": [], "active": False}
    with ledger(path, readonly=True) as db:
        db.execute("BEGIN")
        rows = db.execute("""
            SELECT provider, model, COUNT(*) AS calls,
              SUM(input_tokens) AS input_tokens, SUM(output_tokens) AS output_tokens,
              SUM(price_nano IS NULL) AS missing, SUM(price_nano) AS price,
              SUM(CASE WHEN unit='seconds' THEN units END) AS seconds,
              SUM(CASE WHEN unit='characters' THEN units END) AS characters
            FROM calls WHERE day BETWEEN ? AND ? GROUP BY provider,model ORDER BY price DESC
        """, (start, end))
        models = []
        for row in rows:
            item = dict(row)
            nano = item.pop("price")
            item["price_cny"] = nano / SCALE if nano is not None else None
            models.append(item)
        result = db.execute("SELECT SUM(paid_nano), COUNT(*) FROM bills WHERE day BETWEEN ? AND ?",
                            (start, end)).fetchone()
    return {"models": models, "active": True, "paid_lines": result[1],
            "paid_cny": result[0] / SCALE if result[0] is not None else None}

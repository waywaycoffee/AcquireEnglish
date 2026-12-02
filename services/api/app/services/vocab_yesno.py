"""Yes/No receptive vocabulary test (X-Lex / V_YesNo) — sampling + scoring."""

from __future__ import annotations

import json
import math
import os
import random
import sqlite3
import uuid
from contextlib import closing
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from fastapi import HTTPException

# PRD layers × pool sizes → Est = Σ max(p_h,layer − p_f, 0) × pool_layer
LAYERS: tuple[tuple[str, int, int, int], ...] = (
    ("0-1000", 1, 1000, 1000),
    ("1001-3000", 1001, 3000, 2000),
    ("3001-6000", 3001, 6000, 3000),
    ("6001-10000", 6001, 10000, 4000),
    ("10001-20000", 10001, 20000, 10000),
)
POOL_SIZE = sum(layer[3] for layer in LAYERS)  # 20000

# Cooldown kept short so learners can retest 2–3× and fuse locally/server history.
TEST_SPECS = {
    "standard": {"n_real": 50, "n_pseudo": 25, "cooldown": timedelta(minutes=20)},
    "quick": {"n_real": 20, "n_pseudo": 10, "cooldown": timedelta(minutes=5)},
}

_DATA_DIR = Path(__file__).resolve().parents[2] / "data" / "vocab_test"
_SEED_REAL = _DATA_DIR / "real_words_seed.json"
_SEED_PSEUDO = _DATA_DIR / "pseudowords.json"

# In-memory active sessions (test_id → payload). Survives process for short tests;
# submit also accepts client-echoed items for resilience across workers.
_SESSIONS: dict[str, dict[str, Any]] = {}


@dataclass(frozen=True)
class VocabTestItem:
    word: str
    is_real: bool
    rank: int | None = None
    layer: str | None = None

    def to_public(self) -> dict[str, Any]:
        # rank/layer kept for submit echo across workers; UI must not show them.
        out: dict[str, Any] = {"word": self.word, "is_real": self.is_real}
        if self.is_real:
            out["rank"] = self.rank
            out["layer"] = self.layer
        return out


def _lexicon_path() -> Path:
    return Path(
        os.environ.get(
            "PUBLIC_LEXICON_PATH",
            str(Path(__file__).resolve().parents[2] / "public-lexicon.sqlite3"),
        )
    ).resolve()


def _layer_for_rank(rank: int) -> str | None:
    for key, lo, hi, _ in LAYERS:
        if lo <= rank <= hi:
            return key
    return None


def _load_json(path: Path) -> Any:
    if not path.is_file():
        raise HTTPException(503, f"vocab test data missing: {path.name}")
    return json.loads(path.read_text(encoding="utf-8"))


def load_pseudowords() -> list[str]:
    raw = _load_json(_SEED_PSEUDO)
    if not isinstance(raw, list) or len(raw) < 50:
        raise HTTPException(503, "pseudoword pool unavailable")
    return [str(w).strip().lower() for w in raw if str(w).strip()]


def load_seed_reals() -> list[dict[str, Any]]:
    raw = _load_json(_SEED_REAL)
    if not isinstance(raw, list) or not raw:
        raise HTTPException(503, "real-word seed unavailable")
    out: list[dict[str, Any]] = []
    for row in raw:
        if not isinstance(row, dict):
            continue
        word = str(row.get("word") or "").strip().lower()
        rank = int(row.get("rank") or 0)
        layer = str(row.get("layer") or _layer_for_rank(rank) or "")
        if not word or rank <= 0 or not layer:
            continue
        out.append({"word": word, "rank": rank, "layer": layer})
    if not out:
        raise HTTPException(503, "real-word seed empty")
    return out


def _sample_reals_from_lexicon(
    *, n: int, rng: random.Random
) -> list[dict[str, Any]] | None:
    path = _lexicon_path()
    if not path.is_file() or path.stat().st_size < 1024:
        return None
    try:
        db = sqlite3.connect(f"{path.as_uri()}?mode=ro", uri=True)
    except sqlite3.Error:
        return None
    db.row_factory = sqlite3.Row
    try:
        # Allocate counts proportional to layer pool sizes; ensure ≥1 when n≥5.
        weights = [layer[3] for layer in LAYERS]
        weight_sum = sum(weights)
        counts = [max(1, round(n * w / weight_sum)) for w in weights]
        while sum(counts) > n:
            i = max(range(len(counts)), key=lambda j: counts[j])
            if counts[i] > 1:
                counts[i] -= 1
            else:
                break
        while sum(counts) < n:
            i = max(range(len(weights)), key=lambda j: weights[j] / max(1, counts[j]))
            counts[i] += 1

        picked: list[dict[str, Any]] = []
        used: set[str] = set()
        with closing(db):
            for (key, lo, hi, _), count in zip(LAYERS, counts):
                rows = db.execute(
                    """
                    SELECT word, rank FROM entries
                    WHERE rank BETWEEN ? AND ?
                      AND length(word) BETWEEN 3 AND 14
                      AND word NOT GLOB '*[^a-z]*'
                      AND display_word = word
                    ORDER BY random() LIMIT ?
                    """,
                    (lo, hi, count * 3),
                ).fetchall()
                rng.shuffle(rows)
                got = 0
                for row in rows:
                    word = str(row["word"]).strip().lower()
                    if word in used:
                        continue
                    used.add(word)
                    picked.append(
                        {
                            "word": word,
                            "rank": int(row["rank"]),
                            "layer": key,
                        }
                    )
                    got += 1
                    if got >= count:
                        break
        if len(picked) < max(5, n // 2):
            return None
        # Top up from any remaining layers if short.
        if len(picked) < n:
            seed = load_seed_reals()
            rng.shuffle(seed)
            for row in seed:
                if row["word"] in used:
                    continue
                picked.append(row)
                used.add(row["word"])
                if len(picked) >= n:
                    break
        rng.shuffle(picked)
        return picked[:n]
    except sqlite3.Error:
        return None


def _sample_reals_from_seed(*, n: int, rng: random.Random) -> list[dict[str, Any]]:
    seed = load_seed_reals()
    by_layer: dict[str, list[dict[str, Any]]] = {key: [] for key, *_ in LAYERS}
    for row in seed:
        by_layer.setdefault(row["layer"], []).append(row)

    weights = [layer[3] for layer in LAYERS]
    weight_sum = sum(weights)
    counts = [max(1, round(n * w / weight_sum)) for w in weights]
    while sum(counts) > n:
        i = max(range(len(counts)), key=lambda j: counts[j])
        if counts[i] > 1:
            counts[i] -= 1
        else:
            break
    while sum(counts) < n:
        i = max(range(len(weights)), key=lambda j: weights[j] / max(1, counts[j]))
        counts[i] += 1

    picked: list[dict[str, Any]] = []
    used: set[str] = set()
    for (key, *_), count in zip(LAYERS, counts):
        pool = list(by_layer.get(key) or [])
        rng.shuffle(pool)
        got = 0
        for row in pool:
            if row["word"] in used:
                continue
            used.add(row["word"])
            picked.append(row)
            got += 1
            if got >= count:
                break
    if len(picked) < n:
        rest = [r for r in seed if r["word"] not in used]
        rng.shuffle(rest)
        for row in rest:
            picked.append(row)
            if len(picked) >= n:
                break
    if len(picked) < n:
        raise HTTPException(503, "real-word pool too small for test")
    rng.shuffle(picked)
    return picked[:n]


def sample_real_words(*, n: int, rng: random.Random | None = None) -> list[dict[str, Any]]:
    rng = rng or random.Random()
    from_db = _sample_reals_from_lexicon(n=n, rng=rng)
    if from_db is not None and len(from_db) >= n:
        return from_db[:n]
    return _sample_reals_from_seed(n=n, rng=rng)


def sample_pseudowords(*, n: int, rng: random.Random | None = None) -> list[str]:
    rng = rng or random.Random()
    pool = load_pseudowords()
    if len(pool) < n:
        raise HTTPException(503, "pseudoword pool too small")
    return rng.sample(pool, n)


def build_test_items(
    *, test_type: str, rng: random.Random | None = None
) -> tuple[str, list[VocabTestItem]]:
    spec = TEST_SPECS.get(test_type)
    if spec is None:
        raise HTTPException(400, "test_type must be standard or quick")
    rng = rng or random.Random()
    reals = sample_real_words(n=int(spec["n_real"]), rng=rng)
    pseudos = sample_pseudowords(n=int(spec["n_pseudo"]), rng=rng)
    items: list[VocabTestItem] = [
        VocabTestItem(
            word=row["word"],
            is_real=True,
            rank=int(row["rank"]),
            layer=str(row["layer"]),
        )
        for row in reals
    ]
    items.extend(VocabTestItem(word=w, is_real=False) for w in pseudos)
    rng.shuffle(items)
    test_id = str(uuid.uuid4())
    _SESSIONS[test_id] = {
        "test_id": test_id,
        "test_type": test_type,
        "created_at": datetime.now(timezone.utc).isoformat(),
        "items": [
            {
                "word": it.word,
                "is_real": it.is_real,
                "rank": it.rank,
                "layer": it.layer,
            }
            for it in items
        ],
    }
    return test_id, items


def get_session(test_id: str) -> dict[str, Any] | None:
    return _SESSIONS.get(test_id)


def pop_session(test_id: str) -> dict[str, Any] | None:
    return _SESSIONS.pop(test_id, None)


def cefr_for_estimate(estimate: float) -> str:
    if estimate < 1000:
        return "A1"
    if estimate < 2000:
        return "A2"
    if estimate < 4000:
        return "B1"
    if estimate < 6000:
        return "B2"
    if estimate < 8000:
        return "C1"
    return "C2"


def exam_label_for_cefr(cefr: str) -> str:
    return {
        "A1": "小学 / 入门",
        "A2": "中考基础 / KET",
        "B1": "中考进阶 / PET",
        "B2": "高考 / 四级",
        "C1": "六级 / 雅思准备",
        "C2": "雅思托福冲刺",
    }.get(cefr, "综合英语")


def score_yesno(
    *,
    items: list[dict[str, Any]],
    answers: dict[str, str],
) -> dict[str, Any]:
    """Compute corrected receptive estimate with layer stats + approx 95% CI."""
    real_items = [it for it in items if it.get("is_real")]
    pseudo_items = [it for it in items if not it.get("is_real")]
    if not real_items or not pseudo_items:
        raise HTTPException(400, "test items incomplete")

    def _ans(word: str) -> str:
        raw = answers.get(word) or answers.get(word.lower()) or ""
        return str(raw).strip().lower()

    hit = 0
    false_alarm = 0
    unknown_words: list[str] = []
    known_words: list[str] = []
    layer_hits: dict[str, list[int]] = {key: [] for key, *_ in LAYERS}

    for it in real_items:
        word = str(it["word"]).strip().lower()
        yes = _ans(word) == "yes"
        layer = str(it.get("layer") or _layer_for_rank(int(it.get("rank") or 0)) or "")
        if yes:
            hit += 1
            known_words.append(word)
        else:
            unknown_words.append(word)
        if layer in layer_hits:
            layer_hits[layer].append(1 if yes else 0)

    for it in pseudo_items:
        word = str(it["word"]).strip().lower()
        if _ans(word) == "yes":
            false_alarm += 1

    n_real = len(real_items)
    n_pseudo = len(pseudo_items)
    ph = hit / n_real
    pf = false_alarm / n_pseudo
    p_true_global = max(ph - pf, 0.0)

    layer_stats: dict[str, float] = {}
    estimate = 0.0
    var_sum = 0.0
    for key, _lo, _hi, pool in LAYERS:
        observations = layer_hits.get(key) or []
        if not observations:
            layer_stats[key] = 0.0
            continue
        ph_l = sum(observations) / len(observations)
        p_l = max(ph_l - pf, 0.0)
        layer_stats[key] = round(p_l, 4)
        estimate += p_l * pool
        # Independent-ish variance; shared pf slightly overstates SE (conservative).
        var_ph = ph_l * (1.0 - ph_l) / max(1, len(observations))
        var_pf = pf * (1.0 - pf) / max(1, n_pseudo)
        var_sum += (pool**2) * (var_ph + var_pf)

    if p_true_global <= 0:
        estimate = 0.0
        for key in layer_stats:
            layer_stats[key] = 0.0

    se = math.sqrt(max(0.0, var_sum))
    ci_low = max(0.0, estimate - 1.96 * se)
    ci_high = min(float(POOL_SIZE), estimate + 1.96 * se)
    estimate = float(max(0.0, min(float(POOL_SIZE), estimate)))
    cefr = cefr_for_estimate(estimate)

    return {
        "estimate": int(round(estimate / 10.0) * 10),
        "ci_low": int(round(ci_low / 10.0) * 10),
        "ci_high": int(round(ci_high / 10.0) * 10),
        "pf": round(pf, 4),
        "ph": round(ph, 4),
        "p_true": round(max(p_true_global, 0.0), 4),
        "hit_count": hit,
        "false_alarm_count": false_alarm,
        "n_real": n_real,
        "n_pseudo": n_pseudo,
        "pool_size": POOL_SIZE,
        "layer_stats": layer_stats,
        "unknown_words": unknown_words,
        "known_words": known_words,
        "cefr": cefr,
        "exam_label": exam_label_for_cefr(cefr),
        "reliability": (
            "low" if pf > 0.2 else ("medium" if pf >= 0.1 else "high")
        ),
    }

"""Per-account forest saves. Never used to grant paid credits or membership."""
import json
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import LearningModuleProgress as Row, User

router = APIRouter(prefix="/forest-backup", tags=["forest-backup"])
KIND = "forest"
Count = Annotated[int, Field(ge=0, le=2_000_000_000, strict=True)]
Key = Annotated[str, Field(min_length=1, max_length=128)]
Counts = Annotated[dict[Key, Count], Field(max_length=2000)]


class Card(BaseModel):
    lemma: str = Field(min_length=1, max_length=512)
    gloss: str = Field(max_length=4096)
    count: Count


class Save(BaseModel):
    model_config = ConfigDict(extra="forbid")
    candy: Count = 0
    shards: Count = 0
    lifetimeCandy: Count = 0
    lifetimeShards: Count = 0
    unlockedPets: list[Key] = Field(default=["hamster"], max_length=100)
    equippedPetId: Key = "hamster"
    petMigratedMush: bool = True
    items: Counts = {}
    endlessDay: str = Field(default="", pattern=r"^(?:[0-9]{4}-[0-9]{2}-[0-9]{2})?$")
    endlessBest: Count = 0
    journalDay: str = Field(default="", max_length=16)
    friendship: Counts = {}
    candyEarnedToday: Count = 0
    earnDayKey: str = Field(default="", max_length=16)
    reviewGoodStreak: Count = 0
    petTiers: Counts = {}
    clearedStageIds: list[Key] = Field(default=[], max_length=2000)
    marbles: Count = 0
    boxes: Count = 0
    marblesBoughtToday: Count = 0
    stageStars: Counts = {}
    petStars: Counts = {}
    wordCards: list[Card] = Field(default=[], max_length=20000)


class Change(BaseModel):
    version: Literal[1]
    client: str = Field(pattern=r"^[a-f0-9]{32}$")
    sequence: int = Field(ge=1, le=2_000_000_000)
    base: Save | None
    local: Save


class Upload(BaseModel):
    revision: Count
    state: Change


def merge(remote: Save, change: Change) -> Save:
    local, base = change.local, change.base
    data = remote.model_dump()

    def balance(cloud, now, before):
        # Legacy installations have no common baseline. Never sum their wallets.
        value = max(cloud, now) if base is None else cloud + now - before
        if value < 0:
            raise HTTPException(409, "forest_balance_conflict")
        return value

    previous = base or Save()
    for key in ("candy", "shards", "boxes", "marbles", "lifetimeCandy", "lifetimeShards"):
        data[key] = balance(data[key], getattr(local, key), getattr(previous, key))
    for key in ("items", "friendship"):
        left, right, old = data[key], getattr(local, key), getattr(previous, key)
        for item in right.keys() | old.keys():
            left[item] = balance(left.get(item, 0), right.get(item, 0), old.get(item, 0))
    for key in ("petTiers", "petStars", "stageStars"):
        for item, count in getattr(local, key).items():
            data[key][item] = max(data[key].get(item, 0), count)
    for key in ("unlockedPets", "clearedStageIds"):
        data[key] = list(dict.fromkeys(data[key] + getattr(local, key)))
    if local.equippedPetId != previous.equippedPetId and local.equippedPetId in data["unlockedPets"]:
        data["equippedPetId"] = local.equippedPetId
    if local.reviewGoodStreak != previous.reviewGoodStreak:
        data["reviewGoodStreak"] = local.reviewGoodStreak
    if (local.endlessDay, local.endlessBest) > (remote.endlessDay, remote.endlessBest):
        data["endlessDay"] = local.endlessDay
        data["endlessBest"] = local.endlessBest
    data["journalDay"] = max(local.journalDay, remote.journalDay)
    if local.earnDayKey >= remote.earnDayKey:
        data["earnDayKey"] = local.earnDayKey
        for key in ("candyEarnedToday", "marblesBoughtToday"):
            data[key] = balance(
                data[key] if local.earnDayKey == remote.earnDayKey else 0,
                getattr(local, key),
                getattr(previous, key) if local.earnDayKey == previous.earnDayKey else 0,
            )
    cards = {c.lemma.casefold(): c.model_copy() for c in remote.wordCards}
    old_counts = {c.lemma.casefold(): c.count for c in previous.wordCards}
    for card in local.wordCards:
        key = card.lemma.casefold()
        if key in cards:
            other = cards[key]
            other.count = balance(other.count, card.count, old_counts.get(key, 0))
            other.gloss = other.gloss or card.gloss
        else:
            cards[key] = card
    data["wordCards"] = [card.model_dump() for card in cards.values()]
    return Save.model_validate(data)


@router.get("")
async def read(response: Response, user: User = Depends(get_current_user),
               db: AsyncSession = Depends(get_db)):
    response.headers["Cache-Control"] = "no-store"
    row = await db.get(Row, (user.id, KIND))
    if not row:
        return {"revision": 0, "state": None}
    return {"revision": row.revision, "state": json.loads(row.payload)["save"]}


@router.put("")
async def write(body: Upload, user: User = Depends(get_current_user),
                db: AsyncSession = Depends(get_db)):
    row = await db.get(Row, (user.id, KIND))
    revision = row.revision if row else 0
    saved = json.loads(row.payload) if row else {"clients": {}}
    change = body.state
    seen = saved["clients"].get(change.client, 0)
    if change.sequence == seen:
        return {"revision": revision, "state": saved["save"]}
    if change.sequence != seen + 1:
        raise HTTPException(409, "forest_sequence_conflict")
    if revision != body.revision:
        raise HTTPException(409, "forest_revision_conflict")
    result = merge(Save.model_validate(saved["save"]), change) if row else change.local
    saved["clients"][change.client] = change.sequence
    saved["save"] = result.model_dump()
    payload = json.dumps(saved, ensure_ascii=False)
    if len(payload.encode()) > 4 * 1024 * 1024:
        raise HTTPException(413, "Forest save too large")
    if row:
        changed = await db.execute(update(Row).where(
            Row.user_id == user.id, Row.kind == KIND, Row.revision == revision,
        ).values(revision=revision + 1, payload=payload))
        if changed.rowcount != 1:
            raise HTTPException(409, "forest_revision_conflict")
    else:
        db.add(Row(user_id=user.id, kind=KIND, revision=1, payload=payload))
    try:
        await db.commit()
    except IntegrityError:
        await db.rollback()
        raise HTTPException(409, "forest_revision_conflict")
    return {"revision": revision + 1, "state": saved["save"]}


@router.get("/summary")
async def summary(response: Response, user: User = Depends(get_current_user),
                  db: AsyncSession = Depends(get_db)):
    """Read-only companion surfaces don't need the user's full word cards."""
    response.headers["Cache-Control"] = "no-store"
    row = await db.get(Row, (user.id, KIND))
    if not row:
        return {"revision": 0, "state": None}
    save = json.loads(row.payload)["save"]
    return {"revision": row.revision, "state": {
        "pets": len(save["unlockedPets"]), "stages": len(save["clearedStageIds"]),
        "stars": sum(save["stageStars"].values()), "candy": save["candy"],
        "shards": save["shards"], "cards": len(save["wordCards"]),
    }}

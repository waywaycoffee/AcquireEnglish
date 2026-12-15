"""Versioned backup of learning settings and word-review prefs."""
from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, Field, model_validator
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.document_backup import download_document, upload_document
from app.models import AppSettingsBackup, User

router = APIRouter(prefix="/app-settings-backup", tags=["app-settings-backup"])


_LOCAL_FIELDS = {"bilibilisessdata", "bilibiliuserid", "translationbaseurl", "asrbaseurl",
                 "oralcoachpipelineurl", "livekiturl", "cloudapibaseurl", "voicepracticeserverurl"}


def _scrub(value):
    if isinstance(value, list):
        return [_scrub(item) for item in value]
    if isinstance(value, dict):
        clean = {}
        for key, item in value.items():
            field = key.lower().replace("_", "").replace("-", "")
            if field in _LOCAL_FIELDS or field.endswith((
                "apikey", "secret", "secretid", "secretkey", "accesskey", "accesskeyid",
                "token", "cookie", "sessdata", "password", "authorization", "privatekey",
            )):
                continue
            clean[key] = _scrub(item)
        return clean
    return value


class AppSettingsState(BaseModel):
    version: int = Field(ge=1, le=1)
    learningSettings: dict = Field(default_factory=dict)
    wordReviewPrefs: dict = Field(default_factory=dict)
    examProfile: dict | None = None
    examErrorBook: list[dict] | None = Field(default=None, max_length=500)
    writingDrafts: list[dict] | None = Field(default=None, max_length=80)

    @model_validator(mode="before")
    @classmethod
    def strip_local_credentials(cls, data):
        # Also sanitize old documents on read, without touching their revision.
        return _scrub(data)


class AppSettingsUpload(BaseModel):
    revision: int = Field(ge=0)
    state: AppSettingsState


class AppSettingsDownload(BaseModel):
    revision: int
    state: AppSettingsState | None


@router.get("", response_model=AppSettingsDownload)
async def download(
    response: Response,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> AppSettingsDownload:
    response.headers["Cache-Control"] = "no-store"
    revision, state = await download_document(
        db=db,
        model=AppSettingsBackup,
        user_id=user.id,
        state_cls=AppSettingsState,
    )
    return AppSettingsDownload(revision=revision, state=state)


@router.put("", response_model=AppSettingsDownload)
async def upload(
    payload: AppSettingsUpload,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> AppSettingsDownload:
    # Older clients omit these fields. An explicit empty list still means deletion.
    missing = {"examProfile", "examErrorBook", "writingDrafts"} - payload.state.model_fields_set
    if missing and payload.revision:
        _, previous = await download_document(
            db=db, model=AppSettingsBackup, user_id=user.id, state_cls=AppSettingsState,
        )
        if previous:
            payload.state = payload.state.model_copy(
                update={field: getattr(previous, field) for field in missing}
            )
    revision = await upload_document(
        db=db,
        model=AppSettingsBackup,
        user_id=user.id,
        revision=payload.revision,
        state=payload.state,
        conflict_detail="App settings backup changed; pull it before uploading again",
        too_large_detail="App settings backup is too large",
    )
    return AppSettingsDownload(revision=revision, state=payload.state)

from datetime import datetime, timedelta, timezone

from jose import JWTError, jwt
from passlib.context import CryptContext

from app.config import settings

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
ALGORITHM = "HS256"


def hash_password(password: str) -> str:
    return pwd_context.hash(password)


def verify_password(plain: str, hashed: str) -> bool:
    return pwd_context.verify(plain, hashed)


def create_access_token(subject: str, *, session_id: str | None = None) -> str:
    expire = datetime.now(timezone.utc) + timedelta(minutes=settings.access_token_expire_minutes)
    payload: dict[str, object] = {"sub": subject, "exp": expire}
    if session_id:
        payload["sid"] = session_id
    return jwt.encode(
        payload,
        settings.secret_key,
        algorithm=ALGORITHM,
    )


def decode_access_token(token: str) -> str | None:
    subject, _session_id = decode_access_token_full(token)
    return subject


def decode_access_token_full(token: str) -> tuple[str | None, str | None]:
    """Return (email subject, optional session id)."""
    payload = _decode_payload(token, verify_exp=True)
    if payload is None:
        return (None, None)
    return _subject_and_session(payload)


# Signed tokens stay renewable for half a year after `exp`, so a phone that
# already logged in is not forced through the login screen when the 7-day
# access token lapses.
REFRESH_GRACE = timedelta(days=180)


def decode_access_token_refreshable(token: str) -> tuple[str | None, str | None]:
    """Like decode_access_token_full, but accept tokens expired within REFRESH_GRACE."""
    payload = _decode_payload(token, verify_exp=False)
    if payload is None:
        return (None, None)
    exp = payload.get("exp")
    if isinstance(exp, (int, float)):
        expired_at = datetime.fromtimestamp(float(exp), tz=timezone.utc)
        if datetime.now(timezone.utc) > expired_at + REFRESH_GRACE:
            return (None, None)
    return _subject_and_session(payload)


def _decode_payload(token: str, *, verify_exp: bool) -> dict | None:
    try:
        payload = jwt.decode(
            token,
            settings.secret_key,
            algorithms=[ALGORITHM],
            options={"verify_exp": verify_exp},
        )
    except JWTError:
        return None
    return payload if isinstance(payload, dict) else None


def _subject_and_session(payload: dict) -> tuple[str | None, str | None]:
    sub = payload.get("sub")
    sid = payload.get("sid")
    return (str(sub) if sub else None, str(sid) if sid else None)

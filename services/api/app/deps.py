from fastapi import Depends, Header, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.models import User
from app.security import decode_access_token_full

bearer = HTTPBearer(auto_error=False)


async def get_current_user_optional(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: AsyncSession = Depends(get_db),
) -> User | None:
    if credentials is None or credentials.scheme.lower() != "bearer":
        return None
    email, session_id = decode_access_token_full(credentials.credentials)
    if not email:
        return None
    result = await db.execute(select(User).where(User.email == email))
    user = result.scalar_one_or_none()
    if user is None:
        return None
    if session_id:
        from app.services.auth_sessions import reopen_auth_session, touch_auth_session

        session = await touch_auth_session(
            db, session_id=session_id, user_id=user.id
        )
        if session is None:
            # Missing or cap-revoked row. The JWT is still signed and unexpired
            # for this user, so keep the account signed in.
            await reopen_auth_session(
                db, session_id=session_id, user_id=user.id
            )
    return user


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: AsyncSession = Depends(get_db),
) -> User:
    user = await get_current_user_optional(credentials=credentials, db=db)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated",
        )
    return user


async def get_learning_actor(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: AsyncSession = Depends(get_db),
    x_acquire_user_email: str | None = Header(
        default=None, alias="X-Acquire-User-Email"
    ),
) -> User:
    """JWT user, or GPU agent service token + learner email header."""
    token = ""
    if credentials is not None and credentials.scheme.lower() == "bearer":
        token = (credentials.credentials or "").strip()
    service = settings.learning_service_token.strip()
    if service and token and token == service:
        email = (x_acquire_user_email or "").strip().lower()
        if not email:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="X-Acquire-User-Email required for learning service token",
            )
        result = await db.execute(select(User).where(User.email == email))
        user = result.scalar_one_or_none()
        if user is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="learning actor user not found",
            )
        return user
    return await get_current_user(credentials=credentials, db=db)


def require_media_publisher(user: User = Depends(get_current_user)) -> User:
    allowed = {item.strip() for item in settings.media_publisher_user_ids.split(",")}
    if "*" not in allowed and str(user.id) not in allowed:
        raise HTTPException(403, "需要教材发布权限")
    return user


def can_replace_media(user: User) -> bool:
    return str(user.id) in {item.strip() for item in settings.media_publisher_user_ids.split(",")}

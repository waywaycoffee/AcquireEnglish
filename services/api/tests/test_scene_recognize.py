import asyncio

import pytest
from fastapi import HTTPException
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine


def test_scene_vl_scene_whitelist_normalized():
    from app.services.scene_vl import _normalize_scene, _normalize_items

    assert _normalize_scene('Park') == 'park'
    assert _normalize_scene('car') == ''
    items = _normalize_items([
        {'word': 'cat', 'chinese': '猫', 'scene': 'home'},
        {'word': 'bus', 'chinese': '公交', 'scene': 'street'},
    ])
    assert items[0]['scene'] == 'home'
    assert items[1]['scene'] == 'street'


@pytest.mark.asyncio
async def test_daily_photo_quota_is_atomic_and_retries_are_free(tmp_path):
    from app.config import settings
    from app.database import Base
    from app.models import User, UserEntitlement
    from app.routers.scene_recognize import _reserve_photo_quota

    settings.free_access_mode = False
    engine = create_async_engine(f"sqlite+aiosqlite:///{(tmp_path / 'quota.db').as_posix()}")
    sessions = async_sessionmaker(engine, expire_on_commit=False)
    try:
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)
        async with sessions() as db:
            user = User(email="photo@example.com", hashed_password="test")
            db.add(user)
            await db.commit()
            user_id = user.id

        async def reserve(photo: str) -> int:
            async with sessions() as db:
                try:
                    await _reserve_photo_quota(db, user_id, photo)
                except HTTPException as exc:
                    return exc.status_code
                return 200

        assert await asyncio.gather(reserve("same"), reserve("same")) == [200, 200]
        assert sorted(await asyncio.gather(*(reserve(str(i)) for i in range(5)))) == [
            200, 200, 429, 429, 429
        ]
        assert await reserve("same") == 200
        assert await reserve("another") == 429

        async with sessions() as db:
            db.add(UserEntitlement(user_id=user_id, asset_kind="membership", asset_ref="pro"))
            await db.commit()
        assert await reserve("another") == 200
    finally:
        settings.free_access_mode = True
        await engine.dispose()

import asyncio
import threading
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app.config import settings
from app.database import Base, engine
from app.routers import (
    admin,
    admin_analytics,
    tts_progress,
    app_settings_backup,
    assets,
    auth,
    bilibili_oauth,
    commerce,
    community,
    community_groups,
    community_packs,
    study_desk,
    study_pk,
    study_play,
    season,
    boss_speak,
    community_social,
    exam_assets,
    writing,
    exam_packs,
    exam_generate,
    learning_cards,
    learning_module_progress,
    forest_backup,
    media_identity,
    public_challenges,
    cosmetics,
    courses,
    creators,
    feed,
    feedback,
    diagnostics,
    fingerprint_cache,
    content_courses,
    content_media,
    drama_highlights,
    foundation_media,
    stem_separation,
    syllabus_books,
    imports,
    learning,
    scene_recognize,
    photo_coach,
    corpus,
    exam_bank,
    netdisk_exam,
    livekit,
    oral_match,
    netdisk,
    phrases,
    preferences,
    progress,
    pronunciation_assessment,
    public_lexicon,
    pregen_cache,
    reading_backup,
    read_aloud,
    reading_speech,
    course_quiz,
    exam_reading_parse,
    grammar_analyze,
    grammar_graph,
    podcast,
    story_from_words,
    chunk_practice,
    flashcards,
    serial_chapters,
    shared_vocab_novels,
    digital_human,
    phoneme,
    learn_loop,
    review_cloud,
    review_sync,
    rewards,
    shared_ocr_books,
    shared_subtitles,
    sync_status,
    usage,
    vocab,
    vocab_test,
    curriculum_vocab,
    word_clips,
    wordbook_backup,
    wordbooks,
    reading_companion,
)


@asynccontextmanager
async def lifespan(_: FastAPI):
    from app.database import SessionLocal
    from app.db_migrate import ensure_schema_columns
    from app.services.commerce.catalog import ensure_commerce_skus
    from app.services.fingerprint.queue_worker import (
        start_background_worker,
        stop_background_worker,
    )
    from app.services.user_assets import ensure_default_skus

    settings.validate_auth_configuration()
    try:
        from app.services.fingerprint.runtime_config import load_into_settings

        load_into_settings()
    except Exception:  # noqa: BLE001
        pass
    async def _startup_db() -> None:
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
            await ensure_schema_columns(conn)
        async with SessionLocal() as session:
            await ensure_default_skus(session)
            await ensure_commerce_skus(session)
            from app.services.community_seed import ensure_community_seed
            from app.services.cosmetics_seed import ensure_cosmetics_catalog
            from app.services.owner_pro_seed import ensure_default_pro_users

            await ensure_community_seed(session)
            await ensure_cosmetics_catalog(session)
            await ensure_default_pro_users(session)

    # 多 worker 同时启动会并发建表 / 灌种子，Postgres 上表现为
    # duplicate key（pg_type_typname_nsp_index）或 deadlock，直接让某个 worker 起不来。
    # 用会话级 advisory lock 串行化，后到的 worker 拿到锁时表已存在，走 checkfirst 空跑。
    if engine.dialect.name.startswith("postgres"):
        from sqlalchemy import text

        async with engine.connect() as lock_conn:
            await lock_conn.execute(text("SELECT pg_advisory_lock(918273645)"))
            try:
                await _startup_db()
            finally:
                await lock_conn.execute(text("SELECT pg_advisory_unlock(918273645)"))
    else:
        await _startup_db()
    start_background_worker()
    # CMUdict 首次查询要解压 3.6MB，放后台线程预热，避免第一个音素请求等 1s。
    from app.services import phoneme_hints

    threading.Thread(
        target=phoneme_hints.lexicon.table, name="phoneme-warmup", daemon=True
    ).start()
    try:
        diagnostic_task = asyncio.create_task(diagnostics.cleanup())
        yield
    finally:
        diagnostic_task.cancel()
        await asyncio.gather(diagnostic_task, return_exceptions=True)
        await stop_background_worker()


app = FastAPI(title=settings.app_name, lifespan=lifespan)
app.add_middleware(diagnostics.RequestTrace)
_cors_origins = settings.cors_origin_list
_cors_wildcard = _cors_origins == ["*"]
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"] if _cors_wildcard else _cors_origins,
    # Browsers disallow credentials with wildcard origins.
    allow_credentials=not _cors_wildcard,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth.router, prefix="/api")
app.include_router(bilibili_oauth.router, prefix="/api")
app.include_router(admin.router, prefix="/api")
app.include_router(admin_analytics.router, prefix="/api")
app.include_router(tts_progress.admin_router, prefix="/api")
app.include_router(usage.router, prefix="/api")
app.include_router(courses.router, prefix="/api")
app.include_router(progress.router, prefix="/api")
app.include_router(media_identity.router, prefix="/api")
app.include_router(vocab.router, prefix="/api")
app.include_router(vocab_test.router, prefix="/api")
app.include_router(curriculum_vocab.router, prefix="/api")
app.include_router(word_clips.router, prefix="/api")
app.include_router(phrases.router, prefix="/api")
app.include_router(public_lexicon.router, prefix="/api")
app.include_router(preferences.router, prefix="/api")
app.include_router(creators.router, prefix="/api")
app.include_router(feed.router, prefix="/api")
app.include_router(diagnostics.router, prefix="/api")
app.include_router(diagnostics.admin, prefix="/api")
app.include_router(feedback.router, prefix="/api")
app.include_router(feedback.admin_router, prefix="/api")
app.include_router(community.router, prefix="/api")
app.include_router(community_packs.router, prefix="/api")
app.include_router(community_groups.router, prefix="/api")
app.include_router(study_desk.router, prefix="/api")
app.include_router(study_pk.router, prefix="/api")
app.include_router(season.router, prefix="/api")
app.include_router(boss_speak.router, prefix="/api")
app.include_router(study_play.router, prefix="/api")
app.include_router(community_social.router, prefix="/api")
app.include_router(exam_assets.router, prefix="/api")
app.include_router(exam_assets.admin_router, prefix="/api")
app.include_router(writing.router, prefix="/api")
app.include_router(exam_packs.router, prefix="/api")
app.include_router(exam_generate.router, prefix="/api")
app.include_router(learning_cards.router, prefix="/api")
app.include_router(public_challenges.router, prefix="/api")
app.include_router(imports.router, prefix="/api")
app.include_router(learning.router, prefix="/api")
app.include_router(course_quiz.router, prefix="/api")
app.include_router(exam_reading_parse.router, prefix="/api")
app.include_router(grammar_analyze.router, prefix="/api")
app.include_router(grammar_graph.router, prefix="/api")

# 语法闯关（多邻国式路径 + 关卡判题 + 作文批改）
from app.grammar_level.router import router as grammar_level_router  # noqa: E402
from app.grammar_level.router import writing_router as grammar_writing_router  # noqa: E402

app.include_router(grammar_level_router, prefix="/api")
app.include_router(grammar_writing_router, prefix="/api")
app.include_router(podcast.router, prefix="/api")
app.include_router(story_from_words.router, prefix="/api")
app.include_router(chunk_practice.router, prefix="/api")
app.include_router(flashcards.router, prefix="/api")
app.include_router(serial_chapters.router, prefix="/api")
app.include_router(shared_vocab_novels.router, prefix="/api")
app.include_router(scene_recognize.router, prefix="/api")
app.include_router(photo_coach.router, prefix="/api")
app.include_router(corpus.router, prefix="/api")
app.include_router(exam_bank.router, prefix="/api")
app.include_router(netdisk_exam.router, prefix="/api")
app.include_router(livekit.router, prefix="/api")
app.include_router(oral_match.router, prefix="/api")
app.include_router(pronunciation_assessment.router, prefix="/api")
app.include_router(digital_human.router, prefix="/api")
app.include_router(phoneme.router, prefix="/api")
app.include_router(learn_loop.router, prefix="/api")
app.include_router(assets.router, prefix="/api")
app.include_router(commerce.router, prefix="/api")
app.include_router(netdisk.router, prefix="/api")
app.include_router(shared_subtitles.router, prefix="/api")
app.include_router(shared_ocr_books.router, prefix="/api")
app.include_router(fingerprint_cache.router, prefix="/api")
app.include_router(fingerprint_cache.admin_router, prefix="/api")
app.include_router(rewards.router, prefix="/api")
app.include_router(cosmetics.router, prefix="/api")
app.include_router(review_cloud.router, prefix="/api")
app.include_router(review_sync.router, prefix="/api")
app.include_router(read_aloud.router, prefix="/api")
app.include_router(reading_backup.router, prefix="/api")
app.include_router(wordbook_backup.router, prefix="/api")
app.include_router(app_settings_backup.router, prefix="/api")
app.include_router(sync_status.router, prefix="/api")
app.include_router(learning_module_progress.router, prefix="/api")
app.include_router(forest_backup.router, prefix="/api")
app.include_router(foundation_media.router, prefix="/api")
app.include_router(stem_separation.router, prefix="/api")
app.include_router(content_media.router, prefix="/api")
app.include_router(drama_highlights.router, prefix="/api")
app.include_router(content_courses.router, prefix="/api")
app.include_router(syllabus_books.router, prefix="/api")
app.include_router(wordbooks.router, prefix="/api")
app.include_router(reading_speech.router, prefix="/api")
app.include_router(reading_speech.voices_router, prefix="/api")
app.include_router(reading_companion.router, prefix="/api")
app.include_router(pregen_cache.router, prefix="/api")

# Audio/video served from ECS disk only — never bundled into the mobile APK.
# Namespaces: foundation | reading | oral | course | misc | exam
from app.services.content_media import ALLOWED_NAMESPACES

_media_root = Path(settings.media_cache_dir).expanduser()
_media_root.mkdir(parents=True, exist_ok=True)
for _ns in sorted(ALLOWED_NAMESPACES):
    _ns_dir = _media_root / _ns
    _ns_dir.mkdir(parents=True, exist_ok=True)
    app.mount(
        f"/media/{_ns}",
        StaticFiles(directory=str(_ns_dir)),
        name=f"content_media_{_ns}",
    )


@app.get("/api/health")
async def health() -> dict[str, str]:
    from sqlalchemy import func, select, text

    from app.database import SessionLocal
    from app.models import SharedBilibiliSubtitle
    from app.services.email_auth import email_mock_enabled, email_provider
    from app.services.livekit_tokens import livekit_configured
    from app.services.oss_storage import oss_configured
    from app.services.phone_auth import sms_mock_enabled, sms_provider

    shared_count = "unset"
    personal_bili_en = "unset"
    try:
        async with SessionLocal() as db:
            shared_count = str(
                (
                    await db.execute(select(func.count()).select_from(SharedBilibiliSubtitle))
                ).scalar()
                or 0
            )
            personal_bili_en = str(
                (
                    await db.execute(
                        text(
                            "SELECT COUNT(*) FROM user_link_courses "
                            "WHERE source='bilibili' "
                            "AND subtitle_en_srt IS NOT NULL "
                            "AND TRIM(subtitle_en_srt) != ''"
                        )
                    )
                ).scalar()
                or 0
            )
    except Exception:
        shared_count = "error"
        personal_bili_en = "error"
    return {
        "status": "ok",
        "auth_sms_mock": str(sms_mock_enabled()).lower(),
        "auth_sms_provider": sms_provider(),
        "auth_email_mock": str(email_mock_enabled()).lower(),
        "auth_email_provider": email_provider(),
        "auth_wechat_mock": str(settings.wechat_mock_enabled).lower(),
        "auth_wechat_configured": str(settings.wechat_configured).lower(),
        "wechat_pay_configured": str(settings.wechat_pay_configured).lower(),
        "shared_bilibili_subtitles": shared_count,
        "personal_bilibili_en": personal_bili_en,
        "oral_coach": "https://acquireenglish.curlhairai.com/coach",
        "livekit": (
            (settings.livekit_url or "").strip()
            if livekit_configured()
            else "unset"
        ),
        "user_assets": "/api/assets",
        "admin": "/admin/",
        "openlist": "configured" if settings.openlist_configured else "unset",
        "netdisk": "/api/netdisk",
        "oss": "configured" if oss_configured() else "unset",
        "oss_bucket": (settings.oss_bucket or "").strip() or "unset",
        "scene_vl_model": (settings.scene_vl_model or "qwen3-vl-plus").strip()
        or "qwen3-vl-plus",
        "scene_vl": (
            "configured"
            if (settings.dashscope_api_key or "").strip()
            else "unset"
        ),
    }

# Ops console (also deployed to /opt/acquireenglish/www/admin for nginx).
_admin_web = Path(__file__).resolve().parent / "admin_web"
if _admin_web.is_dir():
    app.mount(
        "/admin",
        StaticFiles(directory=str(_admin_web), html=True),
        name="admin_web",
    )

# Public reading catalogs are cached by ECS for reliable domestic downloads.
from app.routers import reading_ebooks
from app.routers import reading_nce_player
from app.routers import reading_source
from app.routers import reading_tapbooks
from app.routers import reading_textbooks
app.include_router(reading_ebooks.router, prefix="/api")
app.include_router(reading_source.router, prefix="/api")
app.include_router(reading_textbooks.router, prefix="/api")
app.include_router(reading_tapbooks.router, prefix="/api")
app.include_router(reading_nce_player.router, prefix="/api")

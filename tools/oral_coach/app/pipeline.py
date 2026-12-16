from __future__ import annotations

import asyncio
import logging
import uuid
from dataclasses import asdict, dataclass, field
from pathlib import Path
from tempfile import TemporaryDirectory

from .aikua_prompts import filter_stream_chunk
from .config import Settings
from .provider_usage import usage_session
from .providers import (
    build_asr,
    build_avatar,
    build_llm,
    build_pronunciation,
    build_tts,
)
from .providers.base import VideoContext

_tts_usage = logging.getLogger('uvicorn.coach_tts')
_Speech = tuple[str | None, str | None]


@dataclass
class CoachSession:
    id: str
    context: VideoContext
    history: list[dict[str, str]] = field(default_factory=list)
    difficulty: str = 'B1'
    drafts: dict[str, dict] = field(default_factory=dict)
    digital_human_id: str = 'mia'
    tts_voice: str = ''
    reply_language: str = 'en'


@dataclass
class DraftResult:
    session_id: str
    draft_id: str
    transcript: str
    pronunciation: dict
    providers: dict
    audio_path: str


@dataclass
class TurnResult:
    session_id: str
    transcript: str
    pronunciation: dict
    coach_text: str
    corrections: list[str]
    difficulty: str
    tts_url: str | None
    avatar: dict
    providers: dict
    diagnosis: dict[str, str] | None = None
    scaffold_hints: list[str] | None = None
    reference_answer: str = ''


class OralCoachPipeline:
    def __init__(self, settings: Settings | None = None):
        self.settings = settings or Settings.from_env()
        self.asr = build_asr(self.settings)
        self.pron = build_pronunciation(self.settings)
        self.llm = build_llm(self.settings)
        self.tts = build_tts(self.settings)
        self.avatar = build_avatar(self.settings)
        self.sessions: dict[str, CoachSession] = {}
        self._pending_speech: dict[str, asyncio.Task[_Speech]] = {}

    def provider_map(self) -> dict[str, str]:
        return {
            'asr': getattr(self.asr, 'name', self.settings.asr_provider),
            'pronunciation': getattr(self.pron, 'name', self.settings.pron_provider),
            'llm': getattr(self.llm, 'name', self.settings.llm_provider),
            'tts': getattr(self.tts, 'name', self.settings.tts_provider),
            'avatar': getattr(self.avatar, 'name', self.settings.avatar_provider),
        }

    def create_session(
        self,
        context: VideoContext,
        *,
        digital_human_id: str = 'mia',
        tts_voice: str = '',
        reply_language: str = 'en',
    ) -> CoachSession:
        sid = uuid.uuid4().hex
        session = CoachSession(
            id=sid,
            context=context,
            difficulty=context.difficulty or 'B1',
            digital_human_id=(digital_human_id or 'mia').strip().lower() or 'mia',
            tts_voice=(tts_voice or '').strip(),
            reply_language=(reply_language or 'en').strip().lower() or 'en',
        )
        self.sessions[sid] = session
        return session

    async def synthesize_speech(
        self,
        text: str,
        *,
        digital_human_id: str | None = None,
        tts_voice: str | None = None,
        language: str | None = None,
    ) -> str | None:
        url, _ = await self.synthesize_speech_with_provider(
            text, digital_human_id=digital_human_id, tts_voice=tts_voice, language=language,
        )
        return url

    @staticmethod
    def _tts_cache_key(
        text: str,
        *,
        digital_human_id: str | None,
        tts_voice: str | None,
        language: str | None,
    ) -> str:
        import hashlib

        persona = (digital_human_id or 'mia').strip().lower() or 'mia'
        voice = (tts_voice or '').strip().lower()
        lang = (language or 'en').strip().lower() or 'en'
        payload = f'{persona}|{voice}|{lang}|{text.strip()}'
        if persona == 'mia' and not voice:
            payload = 'mia-default-plus31|' + payload
        elif persona == 'mia':
            # Previous cache entries may contain Edge fallback or the old speaker.
            payload = 'mia-preview-v2|' + payload
        elif voice and not voice.endswith('neural'):
            payload = 'selected-speaker-v1|' + payload
        return hashlib.sha256(payload.encode('utf-8')).hexdigest()[:40]

    async def synthesize_speech_with_provider(
        self,
        text: str,
        *,
        digital_human_id: str | None = None,
        tts_voice: str | None = None,
        language: str | None = None,
    ) -> tuple[str | None, str | None]:
        """Return the audio URL and the provider that actually produced it.

        Same text+voice+language reuses a content-addressed file under
        ``data_dir/tts/cache/`` so reading continuous TTS and greetings do not
        re-bill DashScope CosyVoice on every tap.
        """
        spoken = (text or '').strip()
        if not spoken:
            return None, None
        cache_key = self._tts_cache_key(
            spoken,
            digital_human_id=digital_human_id,
            tts_voice=tts_voice,
            language=language,
        )
        cache_dir = self.settings.data_dir / 'tts' / 'cache'
        cache_dir.mkdir(parents=True, exist_ok=True)
        tts_name = f'{cache_key}.mp3'
        tts_path = cache_dir / tts_name
        if tts_path.is_file() and tts_path.stat().st_size > 64:
            return f'/api/tts/cache/{tts_name}', 'cache'

        # The coach runs one pipeline per worker. Register before the first
        # await so simultaneous requests for this exact recording share it.
        task = self._pending_speech.get(cache_key)
        if task is None:
            task = asyncio.create_task(self._render_speech(
                spoken, tts_path, digital_human_id=digital_human_id,
                tts_voice=tts_voice, language=language,
            ))
            self._pending_speech[cache_key] = task

            def finished(done: asyncio.Task[_Speech]) -> None:
                self._pending_speech.pop(cache_key, None)
                # The phone can time out before the provider. Retrieve failures
                # even if every waiting request has already disconnected.
                if not done.cancelled():
                    done.exception()

            task.add_done_callback(finished)
        return await asyncio.shield(task)

    async def _render_speech(
        self, spoken: str, destination: Path, *,
        digital_human_id: str | None, tts_voice: str | None, language: str | None,
    ) -> _Speech:
        # Stage on the same filesystem, outside the flat /tts/cache/{name}
        # route. Only a complete recording may become visible to readers.
        with TemporaryDirectory(dir=destination.parent) as folder:
            clip = Path(folder) / 'speech.mp3'
            status = 'failed'
            try:
                result = await self.tts.synthesize(
                    spoken, str(clip), voice=tts_voice,
                    digital_human_id=digital_human_id, language=language,
                )
                if not result.audio_path or not clip.is_file() or clip.stat().st_size <= 64:
                    status = 'empty'
                    return None, None
                clip.replace(destination)
                status = 'ok'
                return f'/api/tts/cache/{destination.name}', result.provider
            except asyncio.CancelledError:
                status = 'cancelled'
                raise
            finally:
                _tts_usage.info('coach_tts calls=1 status=%s chars=%d', status, len(spoken))

    def get(self, sid: str) -> CoachSession | None:
        return self.sessions.get(sid)

    async def ensure_talk_topics(
        self,
        session: CoachSession,
        *,
        count: int = 8,
        force: bool = False,
    ) -> list[str]:
        """Pre-read transcript and fill session.context.talk_topics."""
        existing = [
            str(t).strip()
            for t in (session.context.talk_topics or [])
            if str(t).strip()
        ]
        if existing and not force:
            return existing[:count]
        from .providers.llm import generate_talk_topics

        with usage_session(session.id, session.digital_human_id):
            topics = await generate_talk_topics(self.llm, session.context, count=count)
        session.context.talk_topics = topics
        return topics

    async def create_draft(
        self,
        session: CoachSession,
        audio_path: str,
        *,
        reference_override: str | None = None,
    ) -> DraftResult:
        """ASR + pronunciation only — no LLM until confirm."""
        # Free topic talk often has no drill line — score softly vs transcript.
        reference = (reference_override or session.context.current_english or '').strip()
        with usage_session(session.id, session.digital_human_id):
            asr = await self.asr.transcribe(audio_path, language='auto')
        transcript = asr.transcript.strip()
        if not reference:
            reference = transcript
        pron = await self.pron.score(audio_path, reference, transcript)
        draft_id = uuid.uuid4().hex
        session.drafts[draft_id] = {
            'audio_path': audio_path,
            'transcript': transcript,
            'reference': reference,
            'pronunciation': {
                'overall': pron.overall,
                'notes': pron.notes,
                'provider': pron.provider,
                'word_scores': pron.word_scores,
                'phonemes': pron.phonemes,
            },
        }
        return DraftResult(
            session_id=session.id,
            draft_id=draft_id,
            transcript=transcript,
            pronunciation=session.drafts[draft_id]['pronunciation'],
            providers=self.provider_map(),
            audio_path=audio_path,
        )

    async def confirm_draft(
        self,
        session: CoachSession,
        draft_id: str,
        *,
        confirmed_text: str | None = None,
        tts_voice: str | None = None,
        digital_human_id: str | None = None,
        reply_language: str | None = None,
        text_only: bool = False,
    ) -> TurnResult:
        draft = session.drafts.pop(draft_id, None)
        if draft is None:
            raise KeyError('draft not found or already used')
        transcript = (confirmed_text or draft['transcript'] or '').strip()
        if not transcript:
            raise ValueError('confirmed transcript is empty')
        # Re-score lightly against confirmed text for notes consistency.
        from .providers.pronunciation import _blend_score

        overall, missing, extra, f1, seq = _blend_score(
            draft.get('reference') or '', transcript
        )
        pron_dict = dict(draft['pronunciation'])
        pron_dict['overall'] = round(overall, 4)
        notes = [f'overlap={f1:.2f}', f'sequence={seq:.2f}']
        if missing:
            notes.append('Missing: ' + ', '.join(list(missing)[:8]))
        if extra:
            notes.append('Extra: ' + ', '.join(list(extra)[:8]))
        pron_dict['notes'] = '; '.join(notes)

        from .providers.base import PronunciationResult

        pron = PronunciationResult(
            overall=float(pron_dict['overall']),
            provider=str(pron_dict.get('provider') or 'simple'),
            notes=str(pron_dict.get('notes') or ''),
            word_scores=list(pron_dict.get('word_scores') or []),
            phonemes=list(pron_dict.get('phonemes') or []),
        )
        session.context.difficulty = session.difficulty
        # Hot path: never block confirm/turn on another LLM call for topics.
        # Prefer existing topics; otherwise fill heuristics synchronously.
        if not session.context.talk_topics:
            try:
                from .providers.llm import heuristic_talk_topics

                session.context.talk_topics = heuristic_talk_topics(
                    session.context, count=8
                )
            except Exception:
                session.context.talk_topics = []
        try:
            with usage_session(session.id, digital_human_id or session.digital_human_id):
                reply = await asyncio.wait_for(
                    self.llm.coach_turn(
                        context=session.context,
                        learner_text=transcript,
                        pronunciation=pron,
                        history=session.history,
                    ),
                    timeout=self.settings.llm_turn_timeout_seconds,
                )
        except TimeoutError:
            # Conversation continuity beats a perfect answer. Return the local,
            # topic-grounded fallback instead of leaving the learner waiting on
            # a slow provider; avatar/TTS remain optional enhancement layers.
            from .providers.llm import _guided_fallback

            reply = _guided_fallback(session.context, transcript)
        session.difficulty = reply.difficulty or session.difficulty
        session.context.difficulty = session.difficulty
        session.history.append({'role': 'user', 'content': transcript})
        session.history.append({'role': 'assistant', 'content': reply.text})

        if (digital_human_id or '').strip():
            session.digital_human_id = digital_human_id.strip().lower()
        if (tts_voice or '').strip():
            session.tts_voice = tts_voice.strip()
        if (reply_language or '').strip():
            session.reply_language = reply_language.strip().lower()

        # Fullduplex stream filter: emotion → avatar channel; clean text → TTS.
        filtered = filter_stream_chunk(reply.text, mode='fullduplex', for_tts=True)
        spoken = filtered.tts_text or reply.text

        tts_url = None
        avatar: dict = {}
        if not text_only:
            with usage_session(session.id, session.digital_human_id):
                tts_url = await self.synthesize_speech(
                    spoken,
                    digital_human_id=session.digital_human_id or digital_human_id,
                    tts_voice=session.tts_voice or tts_voice,
                    language=session.reply_language or reply_language or 'en',
                )
            avatar = asdict(await self.avatar.cue(spoken))
            avatar['emotion'] = filtered.emotion
            if filtered.emotions:
                avatar['emotions'] = list(filtered.emotions)

        return TurnResult(
            session_id=session.id,
            transcript=transcript,
            pronunciation=pron_dict,
            coach_text=spoken,
            corrections=reply.corrections,
            difficulty=session.difficulty,
            tts_url=tts_url,
            avatar=avatar,
            providers=self.provider_map(),
            diagnosis=reply.diagnosis,
            scaffold_hints=list(reply.scaffold_hints or []) or None,
            reference_answer=(reply.reference_answer or '').strip(),
        )

    async def request_hint(
        self,
        session: CoachSession,
        *,
        digital_human_id: str | None = None,
        tts_voice: str | None = None,
        reply_language: str | None = None,
        text_only: bool = True,
    ) -> TurnResult:
        """卡壳脚手架：不替用户开口，只给渐进提示 + 可选参考句。"""
        session.context.hint_enable = True
        draft_id = uuid.uuid4().hex
        session.drafts[draft_id] = {
            'audio_path': '',
            'transcript': "I don't know",
            'reference': (session.context.current_english or '').strip(),
            'pronunciation': {
                'overall': 0.0,
                'notes': 'hint_request',
                'provider': 'hint',
                'word_scores': [],
                'phonemes': [],
            },
        }
        return await self.confirm_draft(
            session,
            draft_id,
            confirmed_text="I don't know",
            digital_human_id=digital_human_id,
            tts_voice=tts_voice,
            reply_language=reply_language,
            text_only=text_only,
        )

    async def run_turn(
        self,
        session: CoachSession,
        audio_path: str,
        *,
        reference_override: str | None = None,
        confirmed_text: str | None = None,
        skip_confirm: bool = False,
        digital_human_id: str | None = None,
        tts_voice: str | None = None,
        reply_language: str | None = None,
        text_only: bool = True,
    ) -> TurnResult:
        """One-shot ASR + LLM (optional TTS). Prefer this over draft+confirm RTTs."""
        del skip_confirm  # kept for API compatibility with older clients
        draft = await self.create_draft(
            session, audio_path, reference_override=reference_override
        )
        text = confirmed_text if confirmed_text is not None else draft.transcript
        return await self.confirm_draft(
            session,
            draft.draft_id,
            confirmed_text=text,
            digital_human_id=digital_human_id,
            tts_voice=tts_voice,
            reply_language=reply_language,
            text_only=text_only,
        )

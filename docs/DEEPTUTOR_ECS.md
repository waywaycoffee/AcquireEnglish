# DeepTutor on ECS (orchestration only)

Production **vendor / model keys** for DeepTutor live on the **5060 Ti sidecar** (`tools/deeptutor/.env`), not in the App or git.

## Wiring

| Layer | Responsibility |
|-------|----------------|
| Flutter App | `LearnLoopClient.askTutor` → ECS only |
| Guangzhou ECS API | `services/api/app/services/deeptutor.py` WebSocket client |
| 5060 Ti | `deeptutor serve` (`tools/deeptutor/start.ps1`) |

```env
# services/api/.env
DEEPTUTOR_WS_URL=ws://100.115.252.55:8765/ws
```

Tailscale/LAN must allow ECS → GPU box on the chosen port.

## AI 私教 / basic lesson content (K12 replay tabs)

`POST /api/learn-loop/lessons/basic` (`material_type=private_tutor` / `today_journey` / …) builds a lesson via:

1. **DeepTutor** (`DEEPTUTOR_WS_URL` → `basic_lesson._generate_via_deeptutor`) when the GPU sidecar is up  
2. else local Ollama (`TUTOR_OLLAMA_BASE_URL`)  
3. else ECS **DeepSeek**  
4. template fallback only for non-strict types (never for `private_tutor`)

DeepTutor **does** produce: lesson title/goal, `scene_list` (lecture / spoken quiz / summary), optional `vocab` + `notes`, board bullets, demo sentences. ECS then maps scenes → digital-human script + optional DashScope TTS on OSS.

DeepTutor **does not** produce: slide PNGs, live avatar video, lexicon IPA (App `WordLookupService` / 爱快词库), or student PiP (device camera).

Response extras for the Flutter K12 replay UI: `replay` / `vocab` / `notes` from `basic_lesson.build_replay_pack` (always filled, derived from scenes if the model omitted them).

## Behaviour

- **Ask**: protocol `2.0`, `start_turn`, capability `chat` or `immersive_reading` when passage/subtitle context is sent.
- **Quiz**: `POST /api/learn-loop/tutor/quiz/generate` → `ask_questions`, items saved via existing quiz-items store.
- **Mastery path**: `POST /api/learn-loop/tutor/mastery-path` → `mastery_path` (syllabus book id or `vocab_sample`).
- **Oral line**: `POST /api/learn-loop/tutor/oral-practice` → practice sentence; App scores via `/api/pronunciation/evaluate`.
- **Audio overview**: `POST /api/learn-loop/tutor/audio-overview` → DeepTutor outline + DashScope TTS → OSS `misc/tutor_overview/…` (`audio_url` in response; text-only if TTS fails).
- **Hold-to-talk voice tutor** (`/tutor/asr` → `/tutor/ask`): half-duplex only; `with_tts` uses DashScope **CosyVoice** bilingual ids (`TUTOR_TTS_VOICE_CN` default `longanfengyue`, `TUTOR_TTS_VOICE_NATIVE` default `longxiaocheng_v3.1`) so one utterance can mix Chinese explanation + English examples. Persona: `tutor_voice_style` `cn_teacher` (课堂中教腔) or `native_teacher` (英文为主、不懂时中文补充). Fast path returns `audio_base64` + async OSS upload (`voice_fast`).
- **Memory**: tutor start/ask/quiz/mark-hard push+pull DeepTutor L2/chat (`DEEPTUTOR_HTTP_URL` or WS host); excerpt in `start_turn` + cached in `tutor_sessions.meta_json`.
- **Listening evidence**: App `meaningful_listen` events → `user_levels.listening` (viz still off).
- **FSRS**: `tutor_word_marked` / `tutor_quiz_answered` events only — App FSRS scheduler unchanged.
- **Fallback**: no `DEEPTUTOR_WS_URL` → ask uses ECS DeepSeek; quiz route returns 503.
- **Level probe** (`POST /api/learn-loop/assessment/*`): rubric-driven six-dimension probe → `user_levels` via `level_probe` events (`viz_allowed` stays false). **No DeepSeek fallback** — unset URL returns 503 so levels are not faked.

Rubric file: `services/api/data/level_rubric_v1.json`. App entry: AI 导师 home ›「六维水平探针（内测）」.

See `tools/deeptutor/README.md` for local install and smoke tests.
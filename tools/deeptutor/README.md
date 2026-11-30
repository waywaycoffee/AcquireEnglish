# DeepTutor sidecar (5060 Ti)

Headless **HKUDS DeepTutor** turn engine for ECS `POST /api/learn-loop/tutor/*`. The Flutter App never connects here directly.

## Quick start (this PC)

```powershell
cd D:\AcquireEnglish\tools\deeptutor
.\start.ps1
```

1. Install once: `pip install deeptutor` (heavy; use a dedicated venv).
2. Copy `.env.example` → `.env` and set **local** LLM keys (DeepSeek / Ollama / etc.).
3. Note the printed `ws://…/ws` URL.

## ECS

In `/opt/acquireenglish/services/api/.env`:

```env
DEEPTUTOR_WS_URL=ws://100.115.252.55:8765/ws
```

Use your Tailscale IP (same pattern as `OPENMAIC_URL`). Restart the API service after change.

Unset `DEEPTUTOR_WS_URL` → tutor **ask** falls back to ECS DeepSeek; **quiz/generate** returns 503 with a clear message.

## Capabilities used by AcquireEnglish

| Route | DeepTutor capability |
|-------|---------------------|
| `POST …/tutor/ask` | `chat` or `immersive_reading` (+ `session_id` continuity) |
| `POST …/tutor/quiz/generate` | `ask_questions` (optional `words[]`) |
| `POST …/tutor/mastery-path` | `mastery_path` |
| `POST …/tutor/oral-practice` | `chat` + `oral_shadow` workspace (SOE still ECS) |
| `POST …/tutor/audio-overview` | `audio_overview` + ECS TTS → OSS `misc/tutor_overview/` |
| `POST …/assessment/start|turn|finish` | `ask_questions` + rubric `data/level_rubric_v1.json` → `level_probe` events |

AE maps `learn-loop` tutor `session_id` → DeepTutor upstream `session_id` in `tutor_sessions.meta_json`.

## Knowledge base sync (text only)

Export syllabus / NCE lesson text into a DeepTutor KB folder on this PC:

```powershell
cd D:\AcquireEnglish
python tools\deeptutor\sync_kb.py --out-dir D:\deeptutor-data\kb\ae_corpus
```

Then on the sidecar (venv with `deeptutor` installed):

```powershell
deeptutor kb ingest --path D:\deeptutor-data\kb\ae_corpus
deeptutor kb status
```

Optional HTTP for Memory (parallel to FSRS): set `DEEPTUTOR_HTTP_URL=http://<tailscale-ip>:8765` on ECS if not inferrable from `DEEPTUTOR_WS_URL`. No media blobs are exported from `sync_kb.py`.

## Smoke

Local sidecar only (needs `.env` keys):

```powershell
cd D:\AcquireEnglish\tools\deeptutor
.\start.ps1
# Expect: "DeepTutor listen http://0.0.0.0:8765"
```

API unit tests (no live WS required for mocks):

```powershell
python -m pytest services/api/tests/test_deeptutor.py services/api/tests/test_level_probe.py -q
```

With sidecar running, hit ECS (auth required):

```bash
curl -sS -X POST "$API/api/learn-loop/tutor/ask" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"message":"explain turn out","material_id":"it_turns_out","material_type":"chunk"}'
```
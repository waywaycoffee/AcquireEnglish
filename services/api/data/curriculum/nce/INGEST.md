# NCE Books 1–4 — authorized content ingest

**Licensing assumption (user-asserted 2026-11-29 Asia/Shanghai):** product owner states AcquireEnglish is authorized to package full New Concept English Books 1–4 lesson text (+ audio when provided). Do **not** scrape pirate GitHub mirrors.

**Status (2026-11-29):** authorized local drop under `docs/教材/新概念` was extracted into
`services/api/data/curriculum/nce/book{1,2,4}/` (Book 3 source missing from the drop).
Re-run: `python tools/nce_curriculum/extract_licensed_drop.py --drop "docs/教材/新概念"`.
Gap fill: `python tools/nce_curriculum/fill_gaps_from_drop.py --drop "docs/教材/新概念"`.

**Audio (2026-11-29):** the same drop still has **no mp3/wav/lrc**. Inventory + wire + OSS stage:

```powershell
python tools/nce_curriculum/ingest_audio.py --drop "docs/教材/新概念" --dry-run
# when licensed audio arrives (layout A/B below):
python tools/nce_curriculum/ingest_audio.py --drop "path\to\audio" --stage tmp/nce_audio_stage --apply
python tools/nce_curriculum/ingest_audio.py --stage tmp/nce_audio_stage --upload
```

OSS keys: `media/reading/nce/nce-book{N}/audio/{lesson:03d}.mp3` (Range-friendly progressive MP3; never in APK).
点读 is **live** only with audio + sentence timings; whole-lesson audio alone is **play_only**.

## Do not put media in the APK

Audio/PDF stay on **OSS / ECS** under `media/reading/nce/…` (same rule as K12). Git may hold **text JSON only** under `services/api/data/curriculum/nce/lessons/` if the license allows shipping text in the API tree; otherwise keep text on ECS too.

## Preferred drop layouts (pick one)

### A) Sentence packs (best for nce-player)

```text
# Staging (gitignored or private ops drop) — example
docs/教材/新概念英语/
  book1/
    lessons/
      001.json
      002.json
      …
    audio/                 # optional
      001.mp3              # whole-lesson timeline
      # or 001/0.mp3 …     # per-sentence segments
  book2/ …
  book3/ …
  book4/ …
```

Each `NNN.json` must match [`lesson.schema.json`](lesson.schema.json):

```json
{
  "schemaVersion": 1,
  "book": 1,
  "lesson": 1,
  "title": "Excuse Me!",
  "titleZh": "对不起！",
  "mode": "timeline",
  "audioRel": "audio/001.mp3",
  "langMode": "bi",
  "sentences": [
    { "id": "0", "en": "Excuse me!", "cn": "对不起！", "start": 0.0, "end": 1.2 }
  ]
}
```

- `mode=timeline`: one `audioRel` (or later OSS URL) + per-sentence `start`/`end` seconds.
- `mode=segments`: each sentence has `audioRel` / later `audioUrl`.
- Lesson counts expected: Book1 **144**, Book2 **96**, Book3 **60**, Book4 **48**.

### B) LRC + MP3 pairs (EchoFlow-style)

```text
docs/教材/新概念英语/book1/
  001.mp3
  001.lrc
  002.mp3
  002.lrc
  …
```

LRC lines should carry EN (and optional `|zh` or a paired `.zh.lrc`). Ingest will convert to schema A.

### C) Plain bilingual text (audio later)

```text
docs/教材/新概念英语/book1/lessons/001.txt
```

UTF-8, either:

```text
Excuse me!
对不起！

Is this your handbag?
这是您的手提包吗？
```

or JSON lines `{"en":"…","cn":"…"}`. Audio can be filled later via CosyVoice / licensed MP3.

## ECS / OSS target after ingest

```text
media/reading/nce/
  catalog.json              # merged into /api/reading/textbooks?grade_id=nce
  nce-book1/
    book.json               # lesson index (seq, title, unit, audio keys)
    lessons/001.json        # full sentence manifest
    audio/001.mp3           # if provided
    cover.jpg               # optional jacket
  nce-book2/ …
  nce-book3/ …
  nce-book4/ …
```

Aligns with K12 packaging (`tools/k12_textbooks/`) and nce-player manifests (`docs/NCE_PLAYER.md`).

## What to hand the agent

1. Private path or archive of authorized Book 1–4 packs in layout **A, B, or C** above.
2. Confirmation whether text may live in git (`services/api/data/curriculum/nce/lessons/`) or **ECS-only**.
3. Optional covers (`cover.jpg` per book).

Once dropped, packaging will: fill lesson titles/bodies, remove placeholder/demo copyright UX, wire lesson taps → real nce-player manifests, set `has_media=true` when audio exists.

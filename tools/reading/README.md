# Reading TTS worker (5060 Ti → ECS)

## Classic book covers

Featured Standard Ebooks jackets are resolved via Open Library and stored on
ECS under `media/reading/covers/`. Guangzhou ECS often cannot reach
openlibrary.org — seed from this PC:

```powershell
python tools/reading/seed_book_covers.py --upload
```

App shelf calls `POST /api/reading/covers/ensure` in the background and shows
the ECS URL (cloth hardcover fallback if missing).

## Chapter illustrations (公版插图)

Licensed chapter art only — **no** random image search / fan art.

1. **Preferred**: Project Gutenberg illustrated HTML (extracted when this PC can
   reach gutenberg.org).
2. **Fallback**: curated Wikimedia Commons file titles in
   `tools/reading/illustrations_catalog.json` (Denslow / Tenniel for 绿野仙踪 & 爱丽丝).
3. **Manual**: optional `illustrations_manual.json` beside the seed script.

Seed + upload (same host as covers):

```powershell
python tools/reading/seed_chapter_illustrations.py --upload
```

Assets land at `media/reading/illustrations/{slug}/manifest.json` + `chNN.jpg|png`.
App: `GET /api/reading/illustrations/manifest?doc_id=` — reader shows a chapter
header illustration on the first page of each chapter (graceful skip if missing).

Proof books today: `se:l-frank-baum/the-wonderful-wizard-of-oz`,
`se:lewis-carroll/alices-adventures-in-wonderland`.

## Long novels (绿野仙踪 class)

App shelves the book → `POST /api/reading/speech/book-pregen` splits the whole
text into pages and queues **both emotional CosyVoice packs** (女声
`longanfengyue` + 男声 `longze_v3.1`) for the 5060 Ti worker / ECS. The tile
shows combined progress; **opening is blocked until both voices are `ready`**.

- Prefer GPU worker only (`process_on_ecs: false`, App never kicks ECS drain)
- ECS DashScope drain is **off by default** — set `READING_ALLOW_ECS_TTS_DRAIN=1`
  on the API box only when the 5060 Ti worker is down and cloud spend is OK
- Status: `GET /api/reading/speech/book-pregen?doc_id=&voice=` (aggregates pair)
- Voice catalog: `GET /api/reading/voices` → `default_female` / `default_male` / `book_pair`

**Cost note:** CosyVoice itself is still DashScope (cloud). The 5060 Ti only runs
the queue worker; it does not replace CosyVoice weights. Saving money means
stopping **duplicate** ECS drains and keeping one worker claiming jobs.

## Single page (short articles / while reading)

`POST /api/reading/speech/pregen` queues the **current page**.
This worker (or ECS background filler) synthesizes sentence MP3s into the shared
cache `media/reading/tts/` and writes pack JSON:

- Shared: `media/reading/packs/{doc}/{voice}/page-{n}.json`
- Personal: `media/reading/personal/{user_id}/packs/...`

Next open / continuous play hits cached URLs — no phone-side synth storm.

## Tap-to-read picture books (TapBook)

PDF → word hotspots + local TTS → `media/reading/tapbooks/`. See **[TAPBOOK.md](TAPBOOK.md)**.

## On the 5060 Ti box

默认 CosyVoice 走 **DashScope 云端 API**。可选本机 **Qwen3-TTS**（权重在 `tools/qwen3_tts/models/`，见该目录 README）：

```powershell
$env:READING_TTS_PROVIDER = "qwen3_local"
python tools\reading\tts_worker.py
```

否则本机跑的是 **worker 排队 + 代合成 + 写回 ECS 缓存**（云端或 `DASHSCOPE_API_KEY` 本机调 API）。

一次性注册登录自启：

```powershell
cd D:\AcquireEnglish
powershell -ExecutionPolicy Bypass -File .\tools\reading\install_tts_worker.ps1
```

前台调试：

```powershell
cd D:\AcquireEnglish
python tools\reading\tts_worker.py
```

Optional local DashScope key（有则本机调 CosyVoice；无则走 ECS RPC，ECS 上已有 `DASHSCOPE_API_KEY`）：

```powershell
$env:DASHSCOPE_API_KEY="sk-..."
python tools\reading\tts_worker.py
```

SSH host defaults to `acquireenglish`（与字幕 GPU worker 相同）。

## Authorized open sources → shared ECS ebooks

Fetch Lit2Go / News in Levels / Free Kids Books / OneStop / SE classics on this
PC (China copyright filter applied for SE), write `series.json` + `book.txt`,
upload to `media/reading/ebooks/`. Logged-in App cold-start syncs them via
`/api/reading/ebooks`.

```powershell
python tools/reading/ingest_authorized_sources.py --upload
```

## Local EPUB → shelf + book TTS

Harry Potter CEFR bands in `import_local_epubs.py` follow Lexile progression
(~880L→1030L): books 1–2 **B1**, 3–5 **B2**, 6–7 **C1** (Chinese extensive-reading UX).

Import personal novels (e.g. Harry Potter series) without putting EPUB binaries in git:

```powershell
python tools/reading/import_local_epubs.py --upload --seed-backup `
  "D:\AcquireEnglish\docs\书籍\哈利波特\*.epub"
```

- Text corpus: `media/reading/personal/{user_id}/ebooks/{series}/`
- Shelf: merges into `/api/reading-backup` (owner sync)
- Queue TTS (no ECS drain — local worker fills):

```powershell
python tools/reading/enqueue_book_tts.py --doc-id ebook-harry-potter-01 --index 1
python tools/reading/tts_worker.py
```

Packs land at `media/reading/packs/{doc_id}/{voice}/page-*.json` and sentence MP3s under `media/reading/tts/`.

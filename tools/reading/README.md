# Reading TTS worker (5060 Ti → ECS)

## Classic book covers

Featured Standard Ebooks jackets are pictorial Open Library covers (not blank
cloth bindings) stored on ECS / OSS under `media/reading/covers/`. Keys use
the `p:` title hash. Guangzhou ECS often cannot reach openlibrary.org — seed
from this PC:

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

Shelf docs store `catalog_<sha1(se:author/slug)[:16]>` (`stableDocId`), not the
`se:` id. The API maps that hash, a `se-new:` hash, `title` / `title_zh`, or a
`source_path` that contains the Standard Ebooks path back to the package.
Optional query: `title`, `title_zh`, `source_path`, `source_label`.

Proof books today: `se:l-frank-baum/the-wonderful-wizard-of-oz` (绿野仙踪,
`catalog_00e44c299d02edf8`), `se:lewis-carroll/alices-adventures-in-wonderland`
(爱丽丝漫游奇境, `catalog_8d5085e17de88ad3`).

EPUB import still drops `<img>` via `parseEpubImport`; chapter banners for these
two books come from the seeded package, not from the EPUB itself.

## Long novels (绿野仙踪 class)

App shelves the book → `POST /api/reading/speech/book-pregen` splits the whole
text into pages and queues **both emotional packs** (女声 `longanfengyue` + 男声
`longze_v3.1`) for the 5060 Ti worker. App voice ids are unchanged; production
synthesis uses **Qwen3-TTS** on GPU (Serena / Ryan mapping). The tile shows
combined progress; **opening is blocked until both voices are `ready`**.

- GPU worker only (`process_on_ecs: false`, App never kicks ECS drain)
- ECS DashScope drain is **off by default** — do **not** set
  `READING_ALLOW_ECS_TTS_DRAIN=1` unless the 5060 Ti worker is down and cloud
  spend is OK
- Status: `GET /api/reading/speech/book-pregen?doc_id=&voice=` (aggregates pair)
- Voice catalog: `GET /api/reading/voices` → `default_female` / `default_male` / `book_pair`

**Ops note:** Shared packs on ECS (`media/reading/tts/` + `packs/`) are the same
for every user — one worker fills the queue; new sentences use whichever provider
the worker runs (default `qwen3_local`).

## Single page (short articles / while reading)

`POST /api/reading/speech/pregen` queues the **current page**.
This worker (or ECS background filler) synthesizes sentence MP3s into the shared
cache `media/reading/tts/` and writes pack JSON:

- Shared: `media/reading/packs/{doc}/{voice}/page-{n}.json`
- Personal: `media/reading/personal/{user_id}/packs/...`

Next open / continuous play hits cached URLs — no phone-side synth storm.

## Tap-to-read picture books (TapBook)

PDF → word hotspots + local TTS → `media/reading/tapbooks/`. See **[TAPBOOK.md](TAPBOOK.md)**.

## Sentence tap-to-read (nce-flow / EchoFlow)

课文/短文句子点读（与 TapBook **并存**）：[`docs/NCE_PLAYER.md`](../../docs/NCE_PLAYER.md)、[`tools/nce_flow/`](../nce_flow/)。

## On the 5060 Ti box

**Production default:** `READING_TTS_PROVIDER=qwen3_local` — local **Qwen3-TTS**
（权重 `tools/qwen3_tts/models/`，见该目录 README）。`install_tts_worker.ps1` 会写入用户环境变量并自启 worker。

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\reading\install_tts_worker.ps1
```

**DashScope CosyVoice 回退**（云端 API，需 `DASHSCOPE_API_KEY`）：

```powershell
$env:READING_TTS_PROVIDER = "dashscope"
powershell -ExecutionPolicy Bypass -File .\tools\reading\start_tts_worker_once.ps1 -Foreground
```

Worker 流程：SSH claim ECS 队列 → GPU 合成 → 上传共享 `media/reading/tts/` → 写 pack JSON。

## 单 worker（禁止双实例抢队列）

只保留 **一个** `tools/reading/tts_worker.py` 进程 claim ECS 队列。登录自启和计划任务都走
`start_tts_worker_once.ps1`（已运行则不再 `start` 第二个）。

**正式安装（登录自启 + 单实例）：**

```powershell
cd D:\AcquireEnglish
powershell -ExecutionPolicy Bypass -File .\tools\reading\install_tts_worker.ps1
```

**手动启动（同样单实例，最小化 + 日志到 `tmp/reading_tts_worker*.log`）：**

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\reading\start_tts_worker_once.ps1
```

**前台调试（会再起一个进程，先关掉自启 worker）：**

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\reading\start_tts_worker_once.ps1 -Foreground
# 或
cd D:\AcquireEnglish
python tools\reading\tts_worker.py
```

**已弃用（勿用于自启）：** `tmp/run_tts_worker.py`（DashScope 包装器，易与官方 worker 叠成两个
claimer）、`LiveTalking\.venv` 直启 `tts_worker.py` 的旧 Startup `.cmd`。

卸载自启：`install_tts_worker.ps1 -Unregister`

Only when `READING_TTS_PROVIDER=dashscope`：本机 `DASHSCOPE_API_KEY` 或 ECS RPC（需
`READING_ALLOW_CLOUD_TTS=1`，默认关闭）。

SSH host defaults to `acquireenglish`（与字幕 GPU worker 相同）。

## Authorized open sources → shared ECS ebooks

Fetch Lit2Go / News in Levels / Free Kids Books / OneStop / SE classics on this
PC (China copyright filter applied for SE), write `series.json` + `book.txt`,
upload to `media/reading/ebooks/`. Logged-in App cold-start syncs them via
`/api/reading/ebooks`.

```powershell
python tools/reading/ingest_authorized_sources.py --upload
```

## book-to-skill → 伴读 / 语料草稿

Project skill: `.agents/skills/book-to-skill/`（playbook：`docs/skills/BOOK_TO_SKILL_COMPANION.md`）。

After `/book-to-skill` extraction (`full_text.txt` in the run workdir):

```bash
# 数字人伴读教案草稿
python tools/reading/book_to_skill_to_seeds.py \
  --workdir "$BOOK_SKILL_WORKDIR" --mode companion \
  --title "Oz" --cefr A2 -o /tmp/oz_companion_plan.json

# 阅读文稿草稿（纯文本；音频另传 OSS reading/）
python tools/reading/book_to_skill_to_seeds.py \
  --workdir "$BOOK_SKILL_WORKDIR" --mode reading \
  --title "Oz" --cefr A2 -o /tmp/oz_reading_draft.json

# 主库句子候选（需再补 bind_object）
python tools/reading/book_to_skill_to_seeds.py \
  --text "$BOOK_SKILL_WORKDIR/full_text.txt" --mode corpus \
  --cefr A2 -o /tmp/oz_corpus_candidates.jsonl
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

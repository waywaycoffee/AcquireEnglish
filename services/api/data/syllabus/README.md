# First-party syllabus JSON (served by API)

App downloads via `GET /api/syllabus/catalog` and `GET /api/syllabus/books/{id}`.
Do not embed these media-heavy or large word-book dumps in the mobile APK.

## Word books

Regenerate frequency-band word books (PEP/课标/高频/中高考/留学等 **适配带**):

```bash
python3 tools/syllabus/build_word_books.py
```

Sources: HermitDave FrequencyWords (MIT) + ECDICT glosses under
`apps/mobile/assets/dictionary/`. Disclaimers in each JSON state these are
self-curated study bands, not MoE / PEP / exam-board verbatim dumps.

English Vocabulary Vault (`lilinji/English`, CC BY-NC-SA 4.0) word books
are preloaded so each file is its own shelf row. Regenerate with:

```bash
python tools/syllabus/import_lilinji_k12.py
```

Ids are `lilinji_` + SHA-1 of the upstream path, matching the in-app vault
download. Vocab files are xlsx / xls / txt / csv / tsv across the repo.
Markdown, PDF, images, and docx lesson notes are skipped. `examTag` places
KET / PET / FCE / 雅思 / 托福 on 国际语言测评, and `8.国际英语` (Side by Side,
剑桥国际英语教程) plus Think / Power Up / 国家地理 titles on 原版教材.
Publisher lists stay on 小学 / 初中 / 高中; 高考 lists use `GK`.

## Other JSON

`foundation_*` / `chunks_*` / `daily_patterns.json` are hand-maintained or
built by sibling tools under `tools/syllabus/`.

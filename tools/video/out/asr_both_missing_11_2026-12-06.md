# ASR follow-up · 11 both-missing (2026-12-06)

After softsub KEEP pass (`a0c46004`), 11 BVs still had no Bilibili softsub.

## Result

| Status | Count | BVs |
|--------|------:|-----|
| EN ASR + OSS + DeepSeek ZH | **7** | BV1HQDwYCEab, BV1p7CAz6EVV, BV1uhkCzFEtF, BV1hUkHzME1q, BV1deCNziEDh, BV1nd1pzAErH, BV1NzkCz9Eb9 |
| Skipped (anthology / too long) | **4** | BV1gMLnzYE8a (200P), BV1Zf4y1i7c5 (45集), BV1sJ4m1t7wg (~81m), BV1T2421T7D5 (~96m) |

## Notes

- Path: Mac CPU `faster-whisper small.en` via `backfill_loose_en_asr.py` (no NVIDIA on this Mac; 5060 Ti not available here).
- Bilibili CDN hard-caps some streams: BV1hUkHzME1q / BV1deCNziEDh ≈120s, BV1nd1pzAErH ≈180s despite longer catalog duration — EN is partial for those three.
- skill-analyze on the 7: keep 5 · review 2 (BV1HQDwYCEab, BV1hUkHzME1q conf&lt;0.7). Catalog fields updated; prior 137-item confirm list left intact.


## Follow-up (anthology DROP)

Removed from catalog (ASR skipped / learning-fit):
- `loose-bilibili-workplace-BV1gMLnzYE8a`
- `loose-bilibili-campus-BV1Zf4y1i7c5`
- `loose-bilibili-film-BV1sJ4m1t7wg`
- `loose-bilibili-film-BV1T2421T7D5`

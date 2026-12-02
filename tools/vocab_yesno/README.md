# Yes/No 接受性词汇量测试

对应 PRD：`VOCAB_YESNO_PRD.md` / `docs/新功能/vocabtest.md`

## 后端

- 路由：`POST /api/vocab-test/start` · `POST /api/vocab-test/submit` · `GET /api/vocab-test/history`
- 实现：`services/api/app/services/vocab_yesno.py` · `routers/vocab_test.py`
- 数据：`services/api/data/vocab_test/{real_words_seed,pseudowords}.json`
- 再生假词/种子：`python3 tools/vocab_yesno/gen_pools.py`（需能访问生产 lexicon）

## App

- 屏：`VocabularyPlacementScreen`（引导 → 认识/不认识 → 置信区间结果）
- 离线兜底：本地资产出题 + `scoreVocabYesNo`
- 入口：`?mode=quick`（首页/首启）· `?mode=standard`（复习/诊断）

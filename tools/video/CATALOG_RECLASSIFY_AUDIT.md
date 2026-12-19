# 目录精准分类实测与重标（2026-12-19）

## 做了什么

1. **按真实英文字幕重测等级**（`tools/video/measure_catalog_subs.py`，在 ECS 上经 OSS 拉取 `subtitles/bilibili/<BV>/en.srt`）：
   363 条挂英文字幕的条目 → 346 条可测、9 条 OSS 读取失败（`missing:RequestError/ConnectionError`）、8 条字幕词数 <20（`too_few_words`）。
   算法沿用 `ingest_bilibili_beginner.measure()/a0_ok()`（top-3000 覆盖率 + 平均词长 + 稀有词型率；A0 结构规则），并加两条校正：
   - 总时长 ≤30s 时语速记为 0，**不再把未知语速当慢速放行 A0**（`a0_ok` 要求 `0 < wpm ≤ 100`）；
   - **短片（<300 词）按结构定档**（覆盖率 ≥0.86 A1 / ≥0.70 A2 / ≥0.55 B1 / 其余 B2，最高 B1），避免反复念几个生词把覆盖率压低后误判 C1/C2；
   - 结构钳制：短句（≤5 词/句）+ 慢速（≤135 wpm）+ 覆盖率 ≥0.65 的片最高 A2。
2. **重标题材 / 技能标签**（`tools/video/reclassify_catalog.py`，离线、可复跑）：
   - `topic_tags` 以标题强词为准（中英词表，强词优先于弱词，只有强词跨两个题材才给两个标签），无命中落 `daily_life`；
     修复的历史错标：`hotel` 命中把恐怖游戏片标成 travel、`英语课` 把 Minecraft 教学标成 campus、`movie/cutscene` 把 Zelda 过场片标成 film、
     `englishpod/听写/早教/启蒙` 落错栏目、`初中级` 误命中「初中」等。
   - 自动拼标题候选行（author=`B站英语候选/B站候选/B站英语游戏`，共 36 条）的模板词不作证据：只用字幕 top_tokens 的题材词证据，否则保留模板主题材并删除多余标签。
   - `skill_tag` 只按标题明确字眼（跟读/影子 → shadowing，单词/短语 → chunks，音标/语法/讲解/TED → listening_explain）改，删除了会误伤对话片的「语速/疑问句」推断。
   - 系列条目（`series_id/package_id` 或 `bob:`/`volka:` 等无标题集）不动题材，只更新实测等级。
3. **写回 `services/api/data/video_classified_catalog.json`**，每条新增 `level_status`（`measured` / `unmeasured`）、`level_reasons`、`topic_source`、`topic_reasons`，便于以后核对。
   已同步到 ECS 并重启 `acquireenglish-api`（`/api/health`、`/openapi.json` 200）。
4. `ingest_video.py add` 新入库条目写 `level_status=unmeasured`；`topup_topics_to_20.py` / `execute_audit_swaps.py` 的配平等级加注释标明「占位、非实测」。

## 改前 / 改后（371 条）

| 指标 | 改前 | 改后 |
|---|---|---|
| 等级为实测 | 0 | 335 |
| level 发生变化的条目 | — | 220（实测条目里 66% 与原 level 不一致） |
| 多题材标签条目（>1 个 tag） | 129 | 3 |
| 题材标签发生变化 | — | 141 |

等级分布：

| A0 | A1 | A2 | B1 | B2 | C1 | C2 |
|---|---|---|---|---|---|---|
| 21 → 55 | 50 → 28 | 179 → 101 | 24 → 56 | 19 → 62 | 78 → 49 | 0 → 20 |

散片可播供给（`video_pipeline_status.py` 口径）：

| 题材 | 改前 | 改后 | 门槛 20 |
|---|---|---|---|
| travel | 50 | 19 | 缺 1 |
| film | 87 | 9 | 缺 11 |
| gaming | 72 | 40 | ok |
| campus | 43 | 22 | thin |
| workplace | 50 | 17 | 缺 3 |
| tech | 39 | 13 | 缺 7 |
| daily_life | 57 | 80 | ok |

改前多数题材「够 20 条」是靠多标签并发撑起来的；收紧后 travel/film/workplace/tech 出现真实缺口。
`video_pipeline_status.py --strict` 另有两条分层断言失败：A1 散片 14/15、A2 散片 40/60（改前 A2 179 条是虚的）。

## 没解决的

- 9 条 OSS 字幕读取超时/连接失败、8 条字幕 <20 词 → 仍为 `level_status=unmeasured`，等级保留原值。
- 仅 20 条左右的自动拼标题候选行（模板题材 + 少数有字幕词证据）仍缺人工抽检；索引里 `catalog_ready` 未改。
- 上述四个题材缺口的补片需要按 `search_watch_categories.py`（click+totalrank 合并）→ 门禁 → 字幕实测 → 写回 的链路补，而不是再写占位 level。
- 覆盖率算法对长片母语快速内容（电影/播客）仍偏严（部分判到 C1/C2），C1+C2 共 69 条（19%），可按需再校阈值。

## 复跑

```
# ECS：拉字幕实测
cd /opt/acquireenglish/services/api && ./.venv/bin/python /tmp/measure_catalog_subs.py \
  --catalog /opt/acquireenglish/services/api/data/video_classified_catalog.json --out /tmp/measured_levels.json
# 本机：生成对照并写回
python3 tools/video/reclassify_catalog.py --measured /tmp/measured_levels.json --out tools/video/out/reclassify_plan.json
python3 tools/video/reclassify_catalog.py --measured /tmp/measured_levels.json --apply
python3 tools/video/video_pipeline_status.py
# 规则回归
python3 services/api/tests/test_video_reclassify.py
```
## 豆包复核（2026-12-19 追加）

- 火山方舟账号（ARK_API_KEY）的对话模型当前均为 `ModelNotOpen`（seed-2-1-pro/turbo/lite、deepseek-v4 等探测返回 404），仅图像模型可用；`tools/video/doubao_review.py` 已写好（走 Ark chat/completions，输出 JSON 复核结果），待方舟控制台开通任一对话模型后可直接跑全量散片（200 条）。
- 本轮改由豆包 Agent 直接复核规则弱证据的 69 条（`topic_source=fallback` 19、`template` 30、`level_status=unmeasured` 20），证据为标题/UP主/时长/字幕高频词/实测指标，结果存 `tools/video/data/doubao_review_20261219.json`：
  - 11 条题材纠正（`topic_source=doubao_review`）：如 Figures of Speech Grade-5、English File 教材、English Pronunciation in Use、ou 读法讲解 → campus；Minecraft/原神前瞻/玩原神 → gaming；字母表 → campus。
  - 13 条噪声标记（不改目录字段，仅记录）：合集 5 条、字幕与内容不符 2 条、非英语口播 3 条、过短/资料推介等 3 条。
  - 5 条存疑未动：lpl/through/year 高频词的 4 条疑似电竞赛事串源、博德之门3 游戏+词源讲解保留 gaming。
- 复核后散片供给：travel 15、film 7、gaming 43、campus 30、workplace 17、tech 13、daily_life 75（travel/film/workplace/tech 缺口扩大，按需补片）。

## 少分类补片（2026-12-19 追加）

针对重标后缺口最大的 travel/film/workplace/tech，用 `tools/video/crawl_thin_topics.py` 从 B 站搜索接口抓候选（click 排序，匿名 buvid cookie，每题材 10 组关键词），详情校验 pages≤12、时长 60–1800s、播放≥1500 后留 75 条候选，写入 `tools/video/data/thin_topic_candidates_20261219.json`。

本轮人工筛选英语口播候选 42 条，经 `ingest_video.py add` 写入目录：

| 分类 | 补前 | 新增 | 补后 | 目标门槛 20 / 30 |
|---|---|---|---|---|
| film | 7 | 13 | 20 | 过门槛 / 差 10 |
| tech | 13 | 13 | 26 | 过门槛 / 差 4 |
| travel | 15 | 8 | 23 | 过门槛 / 差 7 |
| workplace | 17 | 8 | 25 | 过门槛 / 差 5 |

- 新增条目 `level_status=unmeasured`，level 为临时配平值（film/tech/workplace B1、travel A2），字幕未挂（`en_status/zh_status=pending`），纯英可播仍 359 条；需按先分析后补字幕流程：拉软字幕或 ASR → 上传 OSS → `measure_catalog_subs.py` → `reclassify_catalog.py` 实测重标。
- 补片后目录共 413 条（可播 403，散片 240，系列/课程 163，演示 8）；兴趣供给 travel 23 / film 20 / gaming 43 / campus 30 / workplace 25 / tech 26 / daily_life 75，四个题材均过 20 门槛，仍低于 30 目标。
- 完整可读列表见 `tools/video/CATALOG_LIST.md`（由 `tools/video/gen_catalog_list.py` 重新生成）。
- 待办：ECS（ssh acquireenglish-ts / 100.91.187.101）本轮操作期间自 14:01 起 API 与 SSH 均不可达，新增 42 条尚未同步 ECS、未入字幕队列；恢复后需同步 catalog、补字幕并回测 level/题材。

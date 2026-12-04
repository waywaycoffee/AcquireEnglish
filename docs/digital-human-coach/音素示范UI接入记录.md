# 音素示范 UI 接入记录

记录 `WordPhonemeHint` 在三处学习界面的落地位置、选词规则与验证方式。

## 1. 三个接入点

| 界面 | 文件 | 位置 | 形态 |
| --- | --- | --- | --- |
| 词详情 | `word_detail_screen.dart` | `_WordHeader` 之后 | 完整卡（音标 + 口型 + 例词 + 提示） |
| 精讲层 | `guided_lesson_layer.dart` | `_LessonSceneCard` 内，heroBoard/focusWord 之后、narration 之前 | `compact: true`，44/52 卡 |
| 口语对练 | `peer_oral_practice_screen.dart` | 诊断气泡（`OralDiagnosisCard`）下方 | `compact: true`，52 卡 |

三处都带 `surface` 标记（`word_detail` / `guided_lesson` / `peer_oral`），暴露与点击事件进 `PhonemeHintTelemetry` 环形日志，后续可直接按 surface 分组统计曝光与点击率。

## 2. 精讲层的词从哪来

```dart
final String phonemeWord =
    clipWord.trim().isNotEmpty ? clipWord.trim() : focusWord;
```

优先用当前场景卡的 `clipWord`（正在播放的句子/短语里的目标词），没有时回落到 `focusWord`。两者都为空则不渲染，不占位、不留空卡。

## 3. 口语对练为什么需要"挑词"

口语对练的产物是整句诊断（`idiomaticEn` 改写句），没有词级对象。直接拿整句喂 `WordPhonemeHint` 不行——它按单词查表。因此新增 `demoWordForSentence()`：

1. 用正则切出句内英文词，过滤长度 < 3 的词；
2. 过滤 `_demoSkipWords`（the / this / with 这类只有语法功能的词，示范价值低且会挤压真正值得看的词）；
3. 对剩余词调 `phonemesForWord()` 拿到提示音列表，按 `_demoPriority` 打分：
   `/θ/ /ð/ /ʃ/ /tʃ/` → `/f/ /v/ /r/ /l/` → `/æ/ /iː/ /uː/ /w/`；
4. 取分数最高（即数组下标最小）的词，同分保留靠前的；命中 `/θ/` 直接提前结束。

`_demoPriority` 与 `tools/gen_word_phonemes.py` 的 `PRIORITY` 保持同序，避免"静态表认为最该示范的音"和"运行时选出的词"打架。

实测：

| 句子 | 选中 | 提示音 |
| --- | --- | --- |
| I really want to think about it. | think | /θ/ |
| The weather is absolutely beautiful today. | weather | /ð/ /w/ |
| Her brother thought it was fine. | thought | /θ/ |
| This is a book. | （空） | — |

最后一行是有意为之：整句只有功能词和 `book`（规则与词典都判不出高价值音）时不显示卡，避免为凑数演示一个没有教学意义的音。挑不到就整块不渲染。

## 4. 词典缺失时的行为

`WordPhonemeHint` 先查本地 `PhonemeLexicon`（2217 条），未命中再走 `PhonemeHintClient` 在线补查一次，结果（含空结果负缓存）写回 `PhonemeLexicon.remember()`。在线补查依赖 `learningSettingsState.resolvedCloudApiBaseUrl`，未配置或请求失败时静默回落本地规则结果，不阻塞、不弹错。

## 5. 验证

- `flutter analyze --no-pub`：除基线已知的 `word_pronunciation_service_test.dart:129` 一条历史 error 外无新增。
- `demoWordForSentence` 两组单测进 `phoneme_hint_for_word_test.dart`（优先选高价值音、纯功能词返回空）。
- 纯 Dart 断言 66 条全过（`/tmp/phcheck/check.dart`）。
- 服务端一致性：重算本地 2217 条，与服务端 `hints_for_word()` 0 差异。

## 6. 埋点上报（已接后端）

App 侧：`PhonemeHintTelemetry.reporter` 在 `MyApp` 首帧后由 `_attachPhonemeHintReporter()` 挂到 `PhonemeHintEventQueue.add`。队列是纯 Dart 类，与 provider 分文件，便于单测：

- 攒到 20 条或 5 秒无新增就发一次；失败整批退回队首，下一轮重试，不做指数退避（埋点丢几条不影响功能）；
- 待发上限 60 条，超出丢最旧的，离线久了不会无限占内存；
- 每条补 `kind`（`exposure` / `tap`），其余字段沿用 `PhonemeHintEvent.toJson()`。

服务端：`POST /api/phoneme/hints/events`，一次最多 100 条，落 `learn_events`（`module=digital_human`，`event_type=phoneme_hint_exposure|phoneme_hint_tap`），复用现成的 `(user_id, created_at)` 索引，不新建表。event_id 由服务端生成，客户端重发会重复计数——埋点可接受，换取实现简单。

匿名请求返回 `{"accepted": 0, "skipped": n, "reason": "anonymous"}` 且 HTTP 200，App 端不需要为未登录特判 401。

按 surface 查曝光/点击：

```sql
select json_extract(payload_json, '$.surface') as surface,
       event_type,
       count(*) as n
from learn_events
where module = 'digital_human' and created_at >= date('now', '-7 day')
group by 1, 2 order by n desc;
```

（生产是 PostgreSQL，函数换成 `payload_json::json->>'surface'`。）

验证：服务端 9 条 pytest 全过（含匿名跳过、超 100 条 422、kind 白名单）；队列 4 组纯 Dart 断言 10 项全过（满批、定时、失败重投、容量上限）。

## 7. 部署记录（2026-12-04，广州 ECS）

已上线并通过线上验证：

| 检查项 | 结果 |
| --- | --- |
| `GET /api/health`（本机 + 公网） | 200 |
| `POST /api/phoneme/hints` | `father → /ð/ /f/`、`thought → /θ/`、生词进 `missing` |
| `POST /api/phoneme/hints/events`（匿名） | `{"accepted":0,"skipped":1,"reason":"anonymous"}` |
| `learn_events` 表结构 | 列齐全，`module=digital_human` 现有 0 行 |

**部署事故与修复**：首次跑 `deploy.sh` 后整站 502，`uvicorn` 报 `ModuleNotFoundError: No module named 'aikua_photo_learning'`。原因是 `app/services/photo_coach.py` 会把仓库根 `shared/` 插进 `sys.path`，而 `deploy.sh` 只同步 `app/`，从未同步过 `shared/`；远端那份是旧的、缺 `aikua_photo_learning.py` 与 `photo_learning_corpus.py`。补齐 `shared/` 后服务恢复，并已把这一步写进 `deploy.sh`，避免下次重复。

另外 `services/api/data/cmudict.dict.gz` 也不在 `deploy.sh` 的同步清单里，本次是手动 rsync 的。它只影响在线补查（本地表覆盖 79.3%），后续改词典仍需单独同步。

## 8. 待办

- `learn_events` 目前没有清理策略，量上来后需要加定期归档或按 module 分区。
- `cmudict.dict.gz` 的同步未纳入 `deploy.sh`，如频繁改词典建议一并加进去。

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

## 6. 待办

- `services/api` 的 `5df86a20` 尚未在 ECS 部署，在线补查要等服务器拉代码重启后才真正可用；本地表已覆盖 79.3%，部署前后用户可见行为差异集中在剩余 20.7% 的词。
- 埋点目前只落内存环形日志（200 条），未接后端上报；接入后可按 surface 看三处卡片的曝光/点击，判断哪个位置值得保留。

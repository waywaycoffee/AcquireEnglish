# 自然拼读 / 音节划分

规范与参考实现见：

- `英语自然拼读与音节划分规则规范.md`
- `音节划分规则表.json`
- `syllabify.py`（Python 参考，CLI：`python syllabify.py --selftest`）
- App 实现：`apps/mobile/lib/features/words/domain/english_syllabify.dart`

App 侧用同一套规则做：

1. 教学音节切分（词卡 / 拼写 / 自然拼读面板）
2. 音节 TTS 改写（`tion→shun`、`ble→bull`、开音节长音等），避免引擎把字块念成错音

词典层（CMUdict）与同形异读消歧仍按规范后续叠加；当前为例外表 + 形态学 + 正字法规则。

# 丰富单词磁卡 · 设计稿

Pencil 源文件：`apps/mobile/design/word_card_rich.pen`（5 帧：精讲 / 例句影视 / 词根联想 / 拼读 / 片段播放中）。

导出预览（实现标准；Flutter 已按 01 壳层 + 各帧内容区落地）：

| 文件 | 说明 |
|------|------|
| `01_tab_jingjiang.png` | 默认「精讲」：插画 + 记忆精讲 + FSRS 底栏 |
| `02_tab_examples_clip.png` | 「例句/影视」：主打片段 + 词典例句 + 更多场景 |
| `03_tab_roots.png` | 「词根联想」：词根树 + 同源词网格 + 串记 |
| `04_tab_phonics.png` | 「拼读」：音节、自然拼读、跟读打分 |
| `05_clip_playing.png` | 卡片内播放状态（不挡 FSRS） |

品牌文案仅 **爱快英语** / **插画词书**；无第三方词书品牌名。

## Flutter 落点（复习 + 背词）

| 场景 | 文件 |
|------|------|
| 到期复习认读 | `daily_review_screen.dart` |
| 词书新学刷词（`learn=1`） | `new_word_session.dart` |
| 单词本详情 | `word_detail_screen.dart` |
| 共用 UI | `rich_word_card_panel.dart`（4 Tab：精讲｜例句/影视｜词根联想｜拼读） |
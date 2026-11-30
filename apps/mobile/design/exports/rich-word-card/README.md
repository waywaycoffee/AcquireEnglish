# 富信息单词卡 · 设计确认稿

**签核**：用户已于 **2026-11-30** 确认合并 `word_card_rich` 高保真视觉 + 本稿 6 Tab IA（认读 → 揭晓 → 讲解｜影视｜例句｜拼读｜词根｜联想）。

**品牌**：爱快英语（插画词书 / 情景词命名）。不使用「词光 / 时光 / Word Atlas」等产品外名称。

**源稿**：`apps/mobile/design/rich_word_card.pen`（8 帧，390×844，暗色 AppDesignTokens）

## 预览图

| 文件 | 说明 |
|------|------|
| `01_recognition_front.png` | **认读正面** — 插画优先，英文隐藏，页签锁定/ teaser |
| `02_reveal_gloss_tab.png` | **揭晓 + 讲解** — 词 / IPA / 中文压在图上；默认「讲解」页签 |
| `03_tab_video_scene.png` | **影视** — 5–10s strip +「看情景片段」 |
| `04_tab_examples.png` | **例句** — 1–2 句 + 朗读图标 |
| `05_tab_phonics.png` | **拼读** — 音节块 + 重音提示 |
| `06_tab_roots.png` | **词根** — 词根词缀 + 同根 chips |
| `07_tab_associations.png` | **联想** — 同根 / 近义 / 主题词 |
| `08_tab_bar_detail.png` | （可选）页签条特写 |

## 页签结构（一屏）

`讲解 | 影视 | 例句 | 拼读 | 词根 | 联想` — 共 6 个紧凑 Tab；底部固定 FSRS：**忘记 / 模糊 / 记得 / 掌握**。

认读态：Tab 可见但锁定；主 CTA「揭晓答案」。揭晓后默认落在「讲解」，可切换其他页签。

## 实现备注

1. Flutter 落点：`daily_review_screen.dart` + `widgets/rich_word_card_panel.dart`（认读模式、非挖空/听音/看图阶段）。
2. 数据：`ReviewSource` 义项 / 例句 / 场景剪辑；拼读与词根接本地 morphology + 词根库，无则 Tab 内降级文案。
3. 主题：深色默认，`AppDesignTokens.softWhite` 画布 + `appWhite` 卡片 + `brandGreen` 强调。
4. 再导出 PNG：`python apps/mobile/design/rich_word_card_render.py`（可选用 `tmp/wordcard-ui-preview/atlas-motivate.webp` 贴图）。
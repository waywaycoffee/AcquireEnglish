# AcquireEnglish 设计总汇

**以后设计沟通默认在本对话继续**（出稿必须贴图确认，见 `.cursor/rules/design-image-confirm.mdc`）。  
源文件在仓库；本页是索引，不以文字描述代替视觉签核。

## Pencil 源稿（`.pen`）

| 模块 | 源文件 | 主要导出 / 确认图 |
|------|--------|-------------------|
| Logo / App 图标 | `apps/mobile/design/acquire_english_logo.pen` | `exports/app_icon_28.png` · `exports/app_icon_108.png` |
| 引导 / 登录 | `apps/mobile/design/onboarding_auth_guide.pen` | `exports/onboarding-auth/` · `onboarding_step*.png` |
| 学习首页 | （多轮导出） | `exports/learning-home-preview/` · `home-v3/` · `home-themes/` · `home-neutral/` · `learning-home-polished/` |
| 词书封面 | `apps/mobile/design/home_vocab_book_covers.pen` | `exports/vocab-book-covers/` |
| 词书库 | `apps/mobile/design/word_book_library.pen` | （打开中 / 待导出确认） |
| 收藏词本 / 情景记忆 | `apps/mobile/design/favorite_word_book.pen` · `favorite_word_book_light.pen` | `*_preview.svg` · `exports/scene-memory/01_list_dark.jpg` · `02_detail_dark.jpg`（收藏页签整页） |
| 复习中心 | `apps/mobile/design/community_review_redesign.pen` | `exports/review_home/` … `review_rules/` · `review-hub-entry/` · `review-design/` |
| 考试备考 | `apps/mobile/design/exam_prep_redesign.pen` | `exports/exam_prep_01_home.png` … `exam_prep_04_report.png` |
| 阅读书架 | `apps/mobile/design/reading_bookshelf.pen` | `exports/reading_bookshelf/` |
| 电子书阅读 | `apps/mobile/design/reading-ebook.pen` | `exports/reading/reading-preview.png` · `exports/reading-overview*` |
| 练口语打卡 | `apps/mobile/design/study_play_checkin_redesign.pen` | `exports/study_play_checkin_*.png/jpg` |
| AI 语法分析 | `apps/mobile/design/ai_grammar_analysis.pen` | `exports/ai-grammar/` |
| 磨耳朵 CD 球 | `apps/mobile/design/ear_polish_cd_ball.pen` | `exports/ear-polish-cd-ball/` |
| 横屏跟读 / TV | `apps/mobile/design/tv_study_landscape.pen` | `exports/tv-study/landscape-player.png` |
| 视频模块 | `design/video-module/video-module-confirm.pen` | 近期对话「数字人导师 PRD」已按此开工 |
| 英语之旅下一步 | — | `exports/english-journey-next/` |
| 成长页可视化 | （本对话确认稿） | `exports/growth/01_hub_dark.jpg` · 投入轨迹 / 偏好 / 勋章 / 坚持等级副条 |
| 成长勋章系统 | （本对话确认稿） | `exports/growth/02_badge_wall_dark.jpg` · `03_badge_unlock_dark.jpg` · `04_badge_progress_toast_dark.jpg` |
| 朋友圈分享 | — | `exports/moments-share/` |
| 社区 / 一起学 | — | `exports/community-design/` · `together-*/` |
| 数字人 / 形象 | — | `exports/cartoon-avatar-library/` · `app-avatar-assets/` · `avatar-shop/` · `avatar-templates/` |
| 语音答疑（导师） | （本对话确认稿） | 数字人单工轮流提问：`tutor_qa` · 入口 `/digital-human?scenario=tutor_qa` · `/ai-tutor` 主 CTA |

## 仓库外相关设计对话（历史）

| 对话 | 内容 |
|------|------|
| [数字人导师 PRD](eca3291a-4c0b-4e64-9186-844b297f9f16) | 视频模块 Pencil → 已开工 |
| [AcquireEnglish project sync](d7d7e504-e282-4bb8-90b7-8d671ac72046) | 产品/同步杂项 |
| Logo 相关本地会话 | AcQ + 爱可儿英语图标 |

## 协作约定

1. 新设计：Pencil 出稿 → **导出 PNG/JPG 贴在本对话** → 等「可以 / 按这个做」再大改 Flutter。
2. 改旧模块：先贴对应 `exports/` 确认图 + 说明差异，再动代码。
3. 索引与源文件冲突时，以 **本对话最新贴图 + 用户口头确认** 为准，并回写本文件路径。

# AcquireEnglish 设计总汇

**以后设计沟通默认在本对话继续**（出稿必须贴图确认，见 `.cursor/rules/design-image-confirm.mdc`）。  
源文件在仓库；本页是索引，不以文字描述代替视觉签核。

## Pencil 源稿（`.pen`）

| 模块 | 源文件 | 主要导出 / 确认图 |
|------|--------|-------------------|
| Logo / App 图标 | `apps/mobile/design/acquire_english_logo.pen` | `exports/app_icon_28.png` · `exports/app_icon_108.png` |
| 引导 / 登录 | `apps/mobile/design/onboarding_auth_guide.pen` | `exports/onboarding-auth/` · `onboarding_step*.png` · **已落地** first_open + auth-guide |
| 学习首页 | （多轮导出） | `exports/learning-home-preview/` · `home-v3/` · `home-themes/` · `home-neutral/` · `learning-home-polished/` · **已落地** polished 层级 |
| 词书封面 | `apps/mobile/design/home_vocab_book_covers.pen` | `exports/vocab-book-covers/` |
| 词书库 | `apps/mobile/design/word_book_library.pen` | frame 01/02 · **已落地** `/words/syllabus` 书架 + 云端/开源入口（暗亮 WordBookLibraryTheme） |
| 收藏词本 / 情景记忆 | `apps/mobile/design/favorite_word_book.pen` · `favorite_word_book_light.pen` | `*_preview.svg` · `exports/scene-memory/` · **已落地** `/phrases` + Pad 详情 |
| 单词闪卡 · 收集式抽卡 | `apps/mobile/design/word_flashcard_draw.pen` | `exports/flashcard-draw/01–06` 深色 + `01b` 浅色 · **已签核 2026-12-06** 轻视觉已落地（抽卡/词袋/开包动效/稀有度）；玩法二期 PRD `docs/product/word-flashcard-gacha-prd.md`（暂不开发） |
| 富信息单词卡（复习） | `apps/mobile/design/rich_word_card.pen` | `exports/rich-word-card/01–08` · **已签核 2026-11-30** · 已落地 `daily_review_screen` |
| 复习中心 | `apps/mobile/design/community_review_redesign.pen` | `exports/review_home/` … · **核心已落地** `/review` + R06 边界态 |
| 考试备考 | `apps/mobile/design/exam_prep_redesign.pen` | `exports/exam_prep_01–04` · **核心已落地** 目标英雄 / 今日备考 / 2×2 |
| 点读绘本分类 | `apps/mobile/design/tapbook_shelf_categories.pen` | `exports/tapbook-shelf/01–03` · **待确认** 深色系列筛选 + 科普六类 2 列 + 平板系列侧栏3列 |
| 阅读书架 | `apps/mobile/design/reading_bookshelf.pen` | `exports/reading_bookshelf/` · **核心已落地** 橡木贴图书架 |
| 电子书阅读 | `apps/mobile/design/reading-ebook.pen` | `exports/reading/` · **核心已落地** Pad chrome |
| 阅读 · 日更切片 | PRD：`docs/product/reading-daily-slices.md` · 稿 `design/reading/daily-slices/15–16` | **v1 已落地（本地切分）** 长篇 ≥1200 词自动切 400–800 词/片 · 阅读器片内顶栏 `标题 · N/M` · 片尾练习 3 题（`/reading/slice-practice`）· 今日片卡（首页今日学习 + 发现）· 木纹书架 `N/M` 角标 · 读完记今日阅读词数；**未做**：ECS 切分/跨设备同步进度、片尾生词进 FSRS/跟读、连续 2 天弃读救援的缩档推荐、全书完成证书/社区分享；「再读一片」超额仅会员软 CTA 占位 |
| 阅读 · 发现栏目 | PRD：`docs/product/reading-home-categories.md` | **v1 已落地** 阅读顶 `书架｜发现`（默认书架）· 发现按 刚好 i+1 / 今日片 / 每日一文 / 名著精读 / 故事 / 新闻 / 考试阅读 / 有声 / K12 映射现有片源；**未做**：社区热读、i+1 日更重算与 AI 审校、考试阅读栏目内嵌文章（现为入口卡） |
| 练口语打卡 | `apps/mobile/design/study_play_checkin_redesign.pen` | `exports/study_play_checkin_*` · **核心已落地** `/study-play` 打卡板 |
| AI 语法分析 | `apps/mobile/design/ai_grammar_analysis.pen` | `exports/ai-grammar/` · **核心已落地** 暗色 token + `/grammar/analyze` |
| 语法板块（脚手架 / 图谱） | PRD：`docs/product/grammar-hub-prd.md` · `docs/grammar_knowledge.json` · ECS 按需 API | `grammar_graph_03–04` · `grammar_catalog_01–02` · **已落地** 左侧导航「语法」+ 知识点/图谱 |
| 词汇知识图谱 | 考试档 KET/PET/中考/高考/雅思/托福 · 词根/场景词/语块三主干 | **已落地** `/vocab` · 目标词表自动下载 · 水平测试先点亮已掌握 · 复习失败熄灭 · 语块「已掌握」指示 |
| 磨耳朵 CD 球 | `apps/mobile/design/ear_polish_cd_ball.pen` | `exports/ear-polish-cd-ball/` · **核心已落地** hub/player + CdBallWidget |
| 横屏跟读 / TV | `apps/mobile/design/tv_study_landscape.pen` | `exports/tv-study/` · **已落地** tvMode dark chrome |
| 视频模块 | `design/video-module/video-module-confirm.pen` | `confirm/01–02` · 归档 `final-script-book/vocab-freq/export-pdf` · **已落地**：01 精选主页（VIP 磨耳朵条 / 搜索+本地文件 / 2 列缩略图标题压图 / 双语·仅英角标 / TED·演讲）· 02 `/library/local-files`（存储进度条 `df` 实测、Tab 计数、导入外部资源、大小·时间）· 04 台词本（搜索台词 / 时间戳 / 逐句听写·练习 / 绿「字幕词汇」红「导出 PDF」）· 05 `/subtitle-vocab` 字幕词汇（词频·估算考级·按水平置顶生词·导出 CSV）· 06 PDF 预览（附录·字幕词汇、确认导出 PDF、PDF 内中文走内置 ZCOOL 字体）· 03 播放器仅「更多 › 台词本」轻改。**未完成**：考级标签为词频带估算（无官方 CET/IELTS 词表）；逐句「练习」进跟读但不跳到该句录音；本地文件行「⋮」菜单与分辨率未做 |
| 视频学习路径（竞品对照） | PRD：`docs/product/competitor-feature-comparison.md` · `docs/product/video-learning-path-prd.md` | **M1 已开工**：看→跟读→开口（按住单工）→进复习无断路径；复读/AB 一键、跳过空白、仅收藏句、字幕搜索循环命中；复习卡「跟读这句」 |
| 英语之旅下一步 | — | `exports/english-journey-next/` · **已落地** TodayActivity「下一步」面板 |
| 成长页可视化 | （本对话确认稿） | `exports/growth/01_*` · **已落地** |
| 成长勋章系统 | （本对话确认稿） | `exports/growth/02–04_*` · **已落地** |
| 朋友圈分享 | — | `exports/moments-share/` · **已落地** `/share/moments` |
| 社区 / 一起学 | — | `exports/community-design/` · **已落地** 冒险英雄条 + tab 视觉 |
| 数字人 / 形象 | — | `exports/avatar-templates/` · **已落地** `/avatar/shop` 模板墙（占位格，未打媒体进 APK） |
| 语音答疑（导师） | （本对话确认稿） | **已落地** `tutor_qa` · `/ai-tutor` |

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

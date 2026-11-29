# 数字人引导式讲解与 AI 导师融合（PRD 摘要）

来源：内部评审稿 V1.7（2026-11-29）。完整 Word 文档见产品部原稿。

## 已落地（本仓库 M1–M5 骨架）

### M1 / M2 数字人改造
- 数字人改为**内容页唤起层**（`GuidedLessonLayer`），一级导航不再放置「口语」入口。
- 后端 `/api/digital-human/*`：脚本下发、会话、节点完成、受限双工分类。
- 权益计次：`dh_guided_lesson`（免费日 2 次 / 口语探索日 20 次）；402 友好文案。
- 预生成命中 / 实时 URL / **文字板书降级**（`playback_mode`）。
- 示例脚本：语块 `it_turns_out` / `as_a_result`、单词 `library`、阅读 `generic`（按类型回退）。
- 预生成 OSS 约定：`dh_video/{material_type}/{material_id}/v{version}.mp4`。
- 入口：短语卡、阅读悬浮球、单词详情。

### M3 导师上线（一期壳）
- **AI 导师** 侧栏入口（`/ai-tutor`），WebView + JS 桥；DeepTutor 静态包可替换 harness。
- `/api/learn-loop/tutor/sessions` 计次入库；桥事件 `quizGenerated` / `wordMarked` / `noteSaved` → 学习事件 / 题目表。

### M4 闭环
- 统一事件：`POST /api/learn-loop/events`（`ik_learn_event`）。
- 跟读记录：`dh_read_records`；题目：`quiz_items`。
- 六维水平：`GET /api/learn-loop/levels`（仅内部选材；`viz_allowed=false`）。
- 今日完成度：`GET /api/learn-loop/today`；App `oralTrackDone`。
- FSRS：事件响应附带 `fsrs_hint`，客户端可 upsert 复习。

### M5 目标与灰度可视化
- 目标设定页 `/learning-goal`（考试目标映射雷达目标层，不自动推定）。
- 水平数值 / 雷达由 `learnerLevelVizEnabled` 控制（默认关，灰度达标后再开）。

## 后续迭代
- 替换 DeepTutor 正式静态包与托管 CDN。
- 更多素材脚本产能与预生成视频产线。
- 六维置信度校准达标后打开 `learnerLevelVizEnabled`。

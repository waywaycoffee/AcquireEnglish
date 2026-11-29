# 数字人引导式讲解与 AI 导师融合（PRD 摘要）

来源：内部评审稿 V1.7（2026-11-29）。完整 Word 文档见产品部原稿。

## 已落地（本仓库 M1/M2 起步）

- 数字人改为**内容页唤起层**（`GuidedLessonLayer`），一级导航不再放置「口语」入口。
- 新增 **AI 导师** 侧栏入口（`/ai-tutor`），一期 WebView + JS 桥协议骨架。
- 后端 `/api/digital-human/*`：脚本下发、会话、节点完成、受限双工分类。
- 示例脚本：`services/api/data/dh_scripts/chunk_it_turns_out.json`。
- 预生成 OSS 约定：`dh_video/{material_type}/{material_id}/v{version}.mp4`。
- 短语卡「数字人精讲」入口。

## 后续里程碑（未完）

- M2：预生成音视频命中/实时兜底、降级链路、权益计次、更多素材脚本产能。
- M3：替换 DeepTutor 静态包、题目入库、精读引导完整流。
- M4：统一学习事件 → FSRS / 今日完成度 / 六维水平（仅内部选材）。
- M5：水平可视化与商业化配置对外。

# 数字人精讲 / learn-loop / AI 导师 · MVP 现状

## 已可走通（MVP）

1. **入口**：阅读页数字人球 / 词卡「AI 导师」/ 首页学习轨 → `/digital-human` 或 `/ai-tutor`
2. **精讲会话**：`POST /api/digital-human/sessions/start`（需登录）→ 种子脚本 `reading_generic_v1` 等 → 节点讲解 / 跟读 / 轻提问
3. **降级**：无预生成数字人视频时 `playback_mode=degraded`，仍可用旁白文本 + TTS/跟读
4. **AI 导师**：文字答疑走 `POST /api/learn-loop/tutor/ask`（密钥仅在 ECS DeepSeek）；**语音答疑**走数字人单工：`/digital-human?scenario=tutor_qa`（按住说话 → ASR → 外教回复 → TTS），回合计入 learn-loop tutor session
5. **闭环**：节点完成事件进 learn-loop；今日完成度 `GET /api/learn-loop/today`（注意 SQLite naive UTC 已归一）

## 刻意延后（非本周 MVP）

| 项 | 说明 |
|---|---|
| 全双工音素纠错 | LiveTalking / 音素级反馈链路 |
| 话题地图 Topic Map | PRD 长线内容图 |
| 全量素材预生成口播视频 | `dh_video/...` OSS 批量产线 |
| 同学对练完整匹配 | peer oral 可进，匹配策略未产品化 |

## 运维提示

- 脚本：`services/api/data/dh_scripts/*.json`（`status=published`）
- 配额：`dh_guided_lesson` 用尽时 App 文案「评测服务暂未开通或今日次数已用完」
- 密钥：DeepSeek / DashScope 只在 ECS `.env`

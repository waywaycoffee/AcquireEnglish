# 数字人精讲 · 对话课堂（Canonical = 仅 2 帧）

用户已确认：**课程界面设计只保留以下两个布局**；右侧人物形象不得拉伸变形。

**布局**：左 = 对话 / 问答主轴（配图嵌在气泡流）；右上数字人 · 右下摄像头。

## Canonical 帧（正式导出）

源：`apps/mobile/design/ai_course_liveclass.pen`  · 渲染：`ai_course_papermorph_render.py`

| # | 文件 | 说明 |
|---|------|------|
| 1 | `02_explain_film.png` | 01 影视精讲 · 对话+截图穿插 |
| 2 | `02b_explain_novel.png` | 02 小说精讲 · 对话+插图穿插 |

## 右侧人物 · 禁止拉伸（实现契约）

| 区域 | 视口 | 贴图规则 | Flutter 对照 |
|------|------|----------|--------------|
| 数字人 · 小爱 | **1:1 正方形 → 圆形裁切**（直径固定） | 等比缩放后 `cover` 填满圆，绝不按椭圆轴拉伸 | `SizedBox.square` → `ClipOval` → `Image(fit: BoxFit.cover)` |
| 我 · 摄像头 | **固定 3:4 竖框**（宽=高×3/4） | 等比 `BoxFit.cover`（或 contain+letterbox），圆角裁切 | `AspectRatio(aspectRatio: 3/4)` → `ClipRRect` → `CameraPreview` / `Image(fit: BoxFit.cover)` |

- 渲染脚本辅助：`paste_cover_contain` / `draw_dh_avatar_circle` / `draw_cam_portrait_frame`。
- 设计色跟随 dark-first `AppDesignTokens`（`softWhite` 画布、`appWhite` 卡片、coral 主 CTA）。

## 设计原则

- **左边不是课程大屏仪表盘**：聊天气泡 + 问答为主。
- **配图是对话里的板书卡片**：影视截图 / 小说插图缩小嵌入流中。
- **拍照识景**不再作为独立主课堂 chrome；若需要，以后折进同一「对话+配图」模式。

## Deprecated（已移出 canonical，不再导出）

以下旧帧 **不再属于正式课程 UI 集**（历史 PNG 会在重新渲染时删除）：

- `01_lobby.png` — 进房三卡预览
- `02c_explain_photo.png` — 拍照识景独立讲解帧
- `03_shadow_live.png` / `04_quiz_live.png` / `05_summary_live.png` — 跟读/练习/小结独立帧
- `06_phone_rotate.png` — 竖屏提示

**请用户确认这两张 canonical 图后再改 Flutter。**

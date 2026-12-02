# 伴学课程 / 互动识词课 · 清洁底图确认稿（已批准实现）

**底图未重绘**：用户夜空插画，仅去水印并加上爱快英语 logo。

- 清洁底图：`bg_companion_clean.jpg`（设计源）
- 用户源副本：`bg_companion_user.jpg`
- 已去「AI生成」「千问」；保留底栏 Acquire English；左上 爱快英语 logo
- 仅叠 UI（标题/卡片/按钮/收藏 ★）；钩子：从这棵树说起

源：`apps/mobile/design/photo_tutor_course.pen`  
渲染：`photo_tutor_course_render.py`

## Runtime media（禁止打进 APK）

| 项 | 值 |
|---|---|
| ECS / nginx | `https://acquireenglish.curlhairai.com/media/misc/companion/bg_companion_clean.jpg` |
| OSS key | `media/misc/companion/bg_companion_clean.jpg` |
| App 常量 | `CompanionCourseMedia.scenicBackgroundUrl` |
| 大小 | ~108KB JPEG 491×1024 |

Flutter 通过 `Image.network` 拉取；失败时回退夜空渐变，不内嵌 JPG。

## 确认稿 PNG

- **00 伴学课程 · 清洁底图视觉板**: `00_styleboard.png`
- **01 互动识词课 · 开课大厅**: `01_lobby.png`
- **02 讲解舞台 · 收藏（从这棵树说起）**: `02_teach.png`
- **03 打分半屏**: `03_score.png`
- **04 得星鼓励弹窗**: `04_celebrate.png`

用户确认：2026-12-02「好的，设计没问题。」

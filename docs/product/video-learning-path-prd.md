# 视频学习路径改进 PRD · 无断闭环 + 播放器 80%

> 版本：V1.0（2026-11-29）  
> 状态：已开工  
> 对照：`competitor-feature-comparison.md`  
> 约束：密钥只走 ECS；媒体走 OSS；UI dark-first；数字人默认按住单工（非全双工）

## 1. 一句话

让用户在竖屏播放器里完成「看一句 → 跟读打分 → 按住开口巩固 → 进今日复习」，且循环/字幕等基础操作不输小鹦常用体验。

## 2. 问题（代码审计）

| 断点 | 现象 | 目标 |
|------|------|------|
| 跟读 → 开口 | 「升格对话」切到空的 `StudyModeTab.coach` | 打开数字人按住说话（`video_line`） |
| 计划「复习」 | 只进本集词卡 Tab | 进 `DailyReviewScreen`，带 `sourceEpisode` |
| 跟读后无 CTA | 弱分入队后用户不知下一步 | 跟读区提供「进复习 / 开口巩固」 |
| 复读 / AB | 芯片都打开设置 Sheet | 一键单句循环；AB 点 A→点 B |
| 跳过空白 / 仅收藏 | UI 开关无效果 | 跳过句间静音；下一句只落收藏句 |
| 字幕搜索 | 只跳第一条 | 显示命中数并可循环跳转 |

不在本轮：无级变速滑杆、OCR 字幕、landscape 完整跟读 Tab、磨耳朵后台队列。

## 3. 用户路径（验收）

```text
打开剧集（竖屏）
  → 看 / 精听（字幕 Tab）
  → 点「跟读」：单句停顿 + 按住评测
  → 弱分自动进 FSRS；按钮「进复习」可进到期队列（本集过滤）
  → 「升格对话」打开数字人，按住单工就当前句开口
  → 计划条「复习」或跟读 CTA → DailyReview；卡上可回原片句循环
```

成功标准：从跟读到开口再到复习，**不出现空白 Tab、不要求用户自己找复习入口**。

## 4. 播放器 80%（相对小鹦常用）

| 能力 | 本轮达标 |
|------|----------|
| 单句循环 | 工具条「复读」一键开关 |
| A-B 循环 | 工具条「AB」：首次 A、再次 B、再按关闭；长按/设置仍进完整 Sheet |
| 变速 | 保持现有多档 0.5–2.0（已覆盖常用） |
| 字幕模式 | 中/英/双/隐保持 |
| 上一句/下一句 | 保持；「仅收藏」时只跳收藏句 |
| 跳过空白 | 开启后句末静音 gap>800ms 直接跳下一句头 |
| 点词 / 生词 / 收藏句 | 保持 |
| 字幕搜索 | 提示「共 N 处」并循环下一条命中 |

## 5. 非目标

- 不做全双工默认；LiveKit 仍开发者可选。
- 不跟每日听力拼内容库。
- 不把媒体打进 APK。
- 不要求用户在设置填腾讯云/DeepSeek 密钥。

## 6. 实现切片

### M1（本迭代）

1. 修复 `onUpgradeToCoach` → `_openOralCoach`；coach Tab 不再空白。
2. `StudyPlanStep.review` → `SGRoute.reviewSession?due=1&sourceEpisode=…`。
3. 跟读 Tab：`进复习` CTA + 升格对话修复。
4. `onToggleRepeat` / `onToggleAbLoop` 真正一键；`onOpenSettings` 仍打开 Sheet。
5. `_skipSilenceOn` / `_favoritesOnly` 接到进度与上一句/下一句。
6. 搜索命中计数 + 循环跳转。

### M2（随后）

- 复习片片段 Sheet「跟读这句」回播放器 shadowing。
- landscape/TV 跟读 → `ingestShadowingFail`。
- 字幕搜索命中列表 UI。

## 7. 埋点（可选）

`player_path_step`：`watch | shadow | coach | review`；`player_loop_toggle`：`sentence | ab_a | ab_b | ab_off`；`player_skip_silence` / `player_favorites_only`。

## 8. 验收清单

- [ ] 跟读「升格对话」弹出数字人，按住可说，松手评测/回复
- [ ] 计划「复习」进入统一复习且可按本集过滤
- [ ] 跟读弱分后「进复习」可到达同一队列
- [ ] 「复读」一键开关单句循环；「AB」两步设段
- [ ] 「跳过空白」句间长静音被跳过
- [ ] 「仅收藏」时上下句只落收藏句
- [ ] 字幕搜索提示命中数并可连按找下一条

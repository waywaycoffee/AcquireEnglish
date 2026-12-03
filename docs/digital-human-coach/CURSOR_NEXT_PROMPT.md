# 交给 Cursor 的接续任务（数字人动态表情）

把下面整段作为提示词粘给 Cursor。

---

## 背景（已完成，别重做）

仓库：`acquireEnglish`（Flutter 主工程在 `apps/mobile`，包名 `com.acquire.english`）。

16 个真人数字人角色的网格资产已经全部落库并通过校验，**不要重新生成、不要覆盖**：

- 路径 `apps/mobile/assets/img/digital_human/<char>/`，16 个角色：emma / adrian / alexander / arun / finley / ivy / james / leo / luna / mia / miles / nora / olivia / ruby / ryan / sophie
- 每角色 53 个文件：24 张 `face_<expr>_mouth<0|1|2>.webp`（720×720）+ 8 张 `blink_<expr>.webp` + 19 张 `face_<expr>_mouth<L>_mid.webp`（480px 光流过渡帧）+ `idle_neutral.gif` + `manifest.json`
- `manifest.json` 里每个非 neutral 表情多出 `mid0/mid1/mid2` 三个字段，指向上面的过渡帧；端上读不到就回落到两帧淡入
- `manifest.json` 字段：`expressions[expr].mouth0/1/2`、`blink`、`idle_gif`（仅 neutral 非空）、`bg: [237,233,228]`
- 全部 512 帧底色统一为 `#EDE9E4`，切 mouth0/1/2 不会闪色
- `pubspec.yaml` 已登记 16 行子目录（Flutter 不递归打包，别删）

表情顺序常量（与资产、Python 侧一致）：

```
neutral, praise, correct, think, expect, demo, aha, empathy
```

已有 Dart 代码（`flutter analyze` 已通过，0 issues）：

| 文件 | 内容 |
|---|---|
| `lib/features/digital_human/data/face_grid_manifest.dart` | 读角色 manifest，缓存 `bg` 与哪些表情有 `blink`；读不到按无眨眼处理 |
| `lib/features/digital_human/domain/face_grid_expression.dart` | `FaceExpression`、`faceGridAssetPath()`、`faceBlinkAssetPath()`、`faceIdleAssetPath()`、`faceExpressionFor(motion)`、`faceMouthLevel(viseme)` |
| `lib/features/digital_human/presentation/widgets/face_grid_avatar.dart` | `FaceGridAvatar`（StatefulWidget）：按 (表情,口型档) 切静帧；口型 60ms / 表情 220ms 淡入，档位最短停留 100ms；内置随机眨眼（3.5–6.5s、闭眼 120ms、14% 连眨）与三层微动作（呼吸 4.6s / 轻摆 9.4s / 点头）；`cacheWidth: 480` + 预加载当前角色全部帧；缺帧回落 `fallbackAsset`。新参数 `motionEnabled`（默认 true） |
| `lib/features/digital_human/domain/coach_animation_timeline.dart` | `CoachAnimationTimeline.estimate()` 改为**音节包络**：词内换档、词尾 ~70–110ms 短闭口、标点后更长停顿、中文 2 字一词；两处 `_mouthTicker` 已从 160ms 降到 80ms 并允许 `closed` 透传 |

## 要做的事

### 1. 把 `FaceGridAvatar` 接进舞台（当前 0 引用）

`lib/features/digital_human/presentation/widgets/coach_avatar_stage.dart` 现在仍走 `CartoonCoachSprite` 的 3×3 图集格。目标：舞台在有网格资产的角色上改用 `FaceGridAvatar`，没有的角色保持原图集渲染。

要求：

- 保留现有对外接口与调用方（欢迎页、伴读、口语页都引用 `CoachAvatarStage`），不破坏编译。
- 降级策略：网格资产缺失 → `FaceGridAvatar` 内部 errorBuilder 已回落到 `fallbackAsset`，传入 `{id}-live.webp`；再缺 → 现有 `ColoredBox`。
- `CoachMotion` / `CoachViseme` 直接透传，不要新造一套状态机；表情映射已写在 `faceExpressionFor` / `faceMouthLevel`。
- 呼吸微动保留：静息（`motion == idle`）可继续用 `AnimatedScale`，别把现有动画节奏改掉。

### 2. 验证

```
cd apps/mobile
flutter analyze --no-pub          # 期望：0 error（仓库现有 info/warning 属历史存量，不要顺手改无关文件）
flutter build apk --release --flavor prod --no-pub
```

- release 签名走 `apps/mobile/android/key.properties` → `keystore/acquireenglish-upload.jks`；缺文件应构建失败，**不要回退 debug 签**，也不要改包名。
- 手机已授权且在线时，用 `adb install -r` 覆盖安装（保留数据），不要卸载。
- 真机验收点：
  1. 8 表情能切（listening→expect、thinking→think、encouraging→empathy、celebrating→praise、speaking→neutral）
  2. 说话时 mouth0/1/2 切档，画面底色不跳、人脸不闪
  3. 静息时 3.5–6.5 秒随机眨一次眼，约 120ms，不抽帧、不糊
  4. 切到没有 blink 帧的表情不会卡住（应跳过这一拍）
  5. 退到后台再回来，眨眼仍在跑，内存无增长

### 3. 提交

- 只提交本任务改动（舞台接入涉及的 `coach_avatar_stage.dart` 等），保留仓库里其它未完成改动。
- 不提交密钥、缓存、`build/`、`.dart_tool/`。
- 提交信息用中文或英文均可，说明「接入网格数字人舞台 + release 验证」。

## 环境说明

- 本机已装 Flutter 3.50.1 stable 在 `/Users/way/development/flutter`，可用：
  `export PATH=/Users/way/development/flutter/bin:$PATH`
- 项目原本用 fvm，但 `.fvm/flutter_sdk` 不存在；不要新建 fvm 配置。
- 未验证项：Android 构建需要 JDK 与 Gradle 首次下载依赖，若报 JDK 缺失，用 Android Studio 自带 JBR（`/Applications/Android Studio.app/Contents/jbr/Contents/Home`）临时指过去，别改仓库配置。

## 边界（不要做）

- 不要重新生成或"优化"任何 `assets/img/digital_human/**` 资产；要改资产必须先改 `tools/digital_human_coach/scripts/build_face_assets.py` / `matte_assets.py` 并单独评审。
- 不要把语音、视频文件打进 `apps/mobile/assets`（项目规则：音视频只走 OSS / API）。
- 不要引入 HeyGen、LiveTalking 之类外部服务。
- 不要删除 `manifest.json` 或把它改成代码常量。

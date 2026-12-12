# 项目协作规则

用户已授权：每次完成修改并通过相关验证后，检查手机连接状态。如果存在已授权且在线的 Android 手机，自动构建与手机现有安装相同 applicationId 的 APK，使用覆盖安装保留应用数据，并自动提交、推送本次任务的改动到 GitHub，不重复询问。

- 当前正式包名为 `com.acquire.english`，**以后装机一律打 release 包**：`flutter build apk --release --flavor prod --no-pub`，避免安装 `.dev` 导致重复图标，也避免 debug 签与手机上的 upload 签冲突。
- 构建必须带 `--target-platform android-arm64`：`flutter build apk --release --flavor prod --no-pub --target-platform android-arm64`。`livekit_ffi 0.15.0` 只提供 arm64 的 `liblivekit_ffi.so`，默认同时产出 armv7 时会在 native assets hook 阶段报 "built for arm64, but the target architecture is arm" 并构建失败。
- Release 签名走 `apps/mobile/android/key.properties` → `keystore/acquireenglish-upload.jks`（gitignored）。缺 `key.properties` / upload jks 时构建应失败，勿静默回退到 debug 签或本机 `~/.android/debug.keystore`。
- `team-debug.keystore` 仅留作本地 debug 调试，**不再用于覆盖安装到已装正式包的手机**。
- 仅提交当前任务的改动，保留其他未完成改动，不提交密钥、缓存或生成文件。
- 多台设备且无法确定目标时再询问；未连接或未授权时说明原因，不声称安装成功。
- 安装或推送失败时继续排查并明确报告结果；不要强推远端或通过卸载清除用户数据。

## 版本号与并行构建（多会话同时开发时必读）

- **构建号（versionCode）唯一权威是 `apps/mobile/version_code.txt`**，由 `scripts/dev/next_version_code.sh` 分配：`next = max(仓库计数, 手机已装 versionCode) + 1`，写回文件并改 `pubspec.yaml` 的 `version: <semver>+<number>`。
- 禁止手写构建号，禁止用 `9.9.999`、`99999` 这类虚高号强推覆盖别人的安装。版本名（semver）照常小步递增，构建号只由脚本给。
- **构建并装机一律走 `scripts/dev/apk_build_queue.sh [semver]`**：它取顺序锁 → 等别的会话的 `flutter build apk` 跑完 → 取号 → 构建 → 把产物复制到 `~/acquireenglish-builds/` → 装机并回读设备 versionCode 确认。产物共用目录 `build/app/outputs/flutter-apk/` 会被并行会话覆盖，不要再从这个路径直接取包。
- 装机后发现设备版本不是本次产物，视为被并行会话覆盖：明确报告，不要反复重装抢号。
- 性能评测包、演示包必须加 `EXTRA_ARGS="--dart-define=APP_UPDATE_OFF=true"`（可叠加 `--dart-define=PERF_LOG=true`）：本包跳过应用内更新检查与安装。注意它挡不住并行会话在测试机上装包，跑测前需确认设备 `versionCode` 与本次产物一致。
- **性能测试机为独占资源**：`b1481470`（小米 23127PN0CC）跑测期间用 `scripts/dev/perf_device_lock.sh start "<场景>"` 占住、测完 `stop`。占用期间 `apk_build_queue.sh` 会在构建前就退出（退出码 3），不会抢掉正在测的包；本人确需装机时显式 `ALLOW_DURING_PERF=1`。

## 音视频只走 OSS / API（禁止打进 APK）

- **禁止**把语音、视频文件打进 App（勿放入 `apps/mobile/assets` 或任何随 APK 发布的资源目录）。
- 主存储为阿里云 OSS（`OSS_*`）；ECS `{media_cache_dir}/{namespace}/` 可作迁移期缓存。经 `OSS_PUBLIC_BASE` 或 `/media/{namespace}/…` 与 `/api/content/media/*` 按需读取。
- 文本语料可按需下载缓存；若文章有配套朗读/视频，须先上传到 OSS/`reading` 等命名空间后再播放。详见 `docs/MEDIA_ECS.md`。

## 云端 AI 密钥只放 ECS

- DeepSeek / DashScope / 腾讯 SOE 等 vendor 密钥配置在 ECS `services/api/.env`，App 走 `/api/*` 代理。
- **禁止**要求正式用户在设置里填写这些密钥；开发者模式 BYOK 仅作调试兜底。
- 设置云同步（`toSyncJson`）不得上传 API Key / Secret。

## GPU 写死（禁止 CosyVoice；推理+配音都用 5060 Ti）

- **禁止**阿里云 CosyVoice / 百炼语音合成（含 `ae-tts-runner`、`ecs_tts_runner`、`tts_batch=dashscope`、杂志 CosyVoice）。
- **配音 / TTS**：仅 **RTX 5060 Ti** + `qwen3_local`（`tools/reading/tts_worker.py`）。
- **LLM 推理**：仅 **RTX 5060 Ti** 本机端点（Ollama/CUDA）；勿默认百炼/DeepSeek 批跑顶替本机。
- 详见 `.cursor/rules/gpu-split-no-cosyvoice.mdc`。

# Sentry 崩溃与报错上报（免费档）

App 已接入 `sentry_flutter` 10.x，只上报崩溃与 Dart/原生错误，不开性能追踪和截图，避免消耗免费档事件额度（每月约 5,000 条，以控制台为准）。

## 1. 创建项目并填 DSN

1. 在 https://sentry.io 注册并新建项目，平台选 **Flutter**（免费 Developer 档即可）。
2. 项目 Settings → Client Keys (DSN) 复制 DSN，填到 `apps/mobile/lib/constants/sentry_config.dart` 的 `dsn` 默认值（或构建时传 `--dart-define=SENTRY_DSN=...`）。
3. DSN 是客户端写入地址，可以随安装包分发；**不要**把 Auth Token 写进代码或仓库。

DSN 为空时 `startWithSentry` 直接跳过初始化，本地调试、单测、未配置的构建都不受影响。

## 2. 符号上传（混淆包还原堆栈必需）

正式构建使用 `--obfuscate --split-debug-info`，所以需要在构建时把 Dart 符号和 R8 mapping 上传到 Sentry，否则 Sentry 里看到的函数名是混淆后的。构建脚本 `scripts/dev/apk_build_queue.sh` 已内置这一步，只需在构建环境设置：

```bash
export SENTRY_AUTH_TOKEN=...   # sentry.io → Settings → Auth Tokens，勾 project:releases / project:write
export SENTRY_ORG=<org slug>
export SENTRY_PROJECT=<project slug>
```

上传使用的 release 名与 App 内一致：`com.acquire.english@<versionName>+<versionCode>`，dist 为 `<versionCode>`（与手机 `dumpsys package` 里看到的一致）。未设置变量时脚本会跳过上传；上传失败只记日志，不阻塞装机，日志在 `~/.acquireenglish-symbols/android/<version>/sentry-upload.log`。

## 3. 上报内容与隐私

- 带上：异常类型、堆栈、App 版本（release/dist）、设备型号/系统、环境（prod/staging/dev）。
- 脱敏（`scrubSentryPii`）：上报前清空 `user`，并移除请求头中的 `Authorization`、`Cookie`、`Set-Cookie`、`X-Api-Key` 及 `cookies` 字段；`sendDefaultPii = false`。
- 隐私政策中需写明会采集崩溃诊断信息（设备型号、系统版本、应用版本、错误堆栈）。

## 4. 已有内测诊断

`diagnostics.dart`（内测主动诊断上报到自有 ECS）与 Sentry 并存，互不替代。

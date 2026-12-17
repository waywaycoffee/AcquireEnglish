import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../constants/sentry_config.dart';
import '../../flavors/app_flavor.dart';

/// 启动 Sentry 错误上报（免费档：只收 error / crash，不开性能追踪与截图）。
///
/// 没配 DSN 时直接执行 [runApp]，本地调试、单测和未配置的构建都不受影响。
Future<void> startWithSentry(Future<void> Function() runApp) async {
  final String dsn = SentryConfig.dsn.trim();
  if (dsn.isEmpty) {
    await runApp();
    return;
  }

  String? release;
  String? dist;
  try {
    final PackageInfo info = await PackageInfo.fromPlatform();
    dist = info.buildNumber;
    release = '${info.packageName}@${info.version}+${info.buildNumber}';
  } catch (_) {}

  await SentryFlutter.init(
    (SentryFlutterOptions options) {
      options
        ..dsn = dsn
        ..environment = FlavorConfig.flavorName
        ..sendDefaultPii = false
        // 免费档只报错误：不开 txn 追踪、不附截图，避免消耗事件额度。
        ..tracesSampleRate = 0.0
        ..attachScreenshot = false
        ..maxBreadcrumbs = 50
        ..beforeSend = scrubSentryPii;
      if (release != null) options.release = release;
      if (dist != null) options.dist = dist;
    },
    appRunner: runApp,
  );
}

const Set<String> _sensitiveHeaders = <String>{
  'authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
};

/// 上报前去掉用户身份和鉴权信息：定位崩溃不需要邮箱、用户名、Token、Cookie。
SentryEvent? scrubSentryPii(SentryEvent event, Hint hint) {
  event.user = null;
  final SentryRequest? request = event.request;
  if (request != null) {
    request.cookies = null;
    request.headers = <String, String>{
      for (final MapEntry<String, String> entry in request.headers.entries)
        if (!_sensitiveHeaders.contains(entry.key.toLowerCase()))
          entry.key: entry.value,
    };
  }
  return event;
}

import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../constants/sentry_config.dart';
import '../../diagnostics.dart';
import '../../flavors/app_flavor.dart';

/// 启动 Sentry 错误上报（仅允许当前授权会话主动创建的事件）。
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

  await SentryFlutter.init((SentryFlutterOptions options) {
    options
      ..dsn = dsn
      ..environment = FlavorConfig.flavorName
      ..sendDefaultPii = false
      ..autoInitializeNativeSdk = false
      ..enableNativeCrashHandling = false
      ..enableAutoSessionTracking = false
      ..enableAutoPerformanceTracing = false
      ..maxBreadcrumbs = 0
      ..tracesSampler = ((context) =>
          diagnostics.allowed &&
              context.transactionContext.operation == 'diagnostic.http'
          ? 0.01
          : 0.0)
      ..beforeSendTransaction = (transaction, hint) {
        if (!diagnostics.allowed ||
            transaction.tags?['diagnostic_session'] != diagnostics.sessionId)
          return null;
        transaction.user = null;
        transaction.request = null;
        transaction.breadcrumbs = null;
        return transaction;
      }
      ..beforeSend = authorizedEvent;
    if (release != null) options.release = release;
    if (dist != null) options.dist = dist;
  }, appRunner: runApp);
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
  for (final SentryException ex in event.exceptions ?? <SentryException>[]) {
    ex.value = 'redacted';
    ex.mechanism = null;
    final SentryStackTrace? stack = ex.stackTrace;
    if (stack != null) {
      ex.stackTrace = SentryStackTrace(
        frames: stack.frames
            .map(
              (SentryStackFrame f) => SentryStackFrame(
                fileName: f.fileName?.split('/').last.split('?').first,
                function: f.function,
                package: f.package,
                inApp: f.inApp,
                lineNo: f.lineNo,
                colNo: f.colNo,
                instructionAddr: f.instructionAddr,
                imageAddr: f.imageAddr,
                platform: f.platform,
                absPath: f.absPath?.startsWith('package:') == true
                    ? f.absPath
                    : null,
              ),
            )
            .toList(),
      );
    }
  }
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

SentryEvent? authorizedEvent(SentryEvent event, Hint hint) {
  if (!diagnostics.allowed ||
      event.tags?['diagnostic_session'] != diagnostics.sessionId ||
      event.tags?['diagnostic_event'] != event.eventId.toString())
    return null;
  final SentryEvent? clean = scrubSentryPii(event, hint);
  if (clean == null) return null;
  diagnostics.attachSdkFrames(clean);
  return SentryEvent(
    eventId: clean.eventId,
    timestamp: clean.timestamp,
    exceptions: clean.exceptions,
    level: clean.level,
    platform: clean.platform,
    tags: clean.tags,
    release: clean.release,
    dist: clean.dist,
    environment: clean.environment,
    debugMeta: clean.debugMeta,
    sdk: clean.sdk,
  );
}

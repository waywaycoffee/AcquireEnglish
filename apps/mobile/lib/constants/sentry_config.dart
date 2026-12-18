/// Sentry 项目配置。
///
/// DSN 是客户端写入用地址，官方允许打进客户端；不要在这里放 Auth Token 等私密凭据。
/// 默认为空表示不上报；也可以用 `--dart-define=SENTRY_DSN=https://...` 覆盖。
class SentryConfig {
  SentryConfig._();

  static const String dsn = String.fromEnvironment(
    'SENTRY_DSN',
    defaultValue:
        'https://96eab5732df6b483f8ffb8f42998378c@o4512619815043072.ingest.us.sentry.io/4512619827822592',
  );

  static bool get enabled => dsn.trim().isNotEmpty;
}

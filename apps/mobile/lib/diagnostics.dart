import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'constants/endpoints.dart';

typedef EventData = Map<String, dynamic>;

final BetaDiagnostics diagnostics = BetaDiagnostics();

String diagnosticArea(String path) {
  final String first =
      Uri.tryParse(path)?.path
          .split('/')
          .firstWhere(
            (String s) => s.isNotEmpty && s != 'api',
            orElse: () => '',
          ) ??
      '';
  return const <String>{
        'home',
        'reading',
        'player',
        'audio',
        'video',
        'words',
        'sync',
        'community',
        'auth',
        'settings',
        'ai',
        'speech',
        'feedback',
        'media',
        'learning',
      }.contains(first)
      ? first
      : 'other';
}

List<String> sourceLocations(StackTrace stack) =>
    RegExp(
          r'package:common_learn_english/([A-Za-z0-9_/.-]{1,140}\.dart:\d{1,7}:\d{1,6})'
          r'|\b(virt [a-fA-F0-9]{4,16})\b',
        )
        .allMatches(stack.toString())
        .take(10)
        .map((Match m) => m.group(1) ?? m.group(2)!)
        .toList();

class BetaDiagnostics {
  final List<EventData> _events = <EventData>[];
  final Random _random = Random.secure();
  String sessionId = '';
  int _worst = 0;
  String _id() => SentryId.newId().toString();
  bool get allowed => ready && auto;
  String _key = '';
  String _token = '';
  String _area = 'app';
  SharedPreferences? _prefs;
  Dio? _client;
  Timer? _timer;
  bool auto = false;
  int _until = 0;
  int _frames = 0;
  int _slow = 0;
  int _last = 0;
  int _ticks = 0;
  int get _now => DateTime.now().millisecondsSinceEpoch;
  bool get active => _until > _now;
  bool get ready => _key.isNotEmpty && _prefs != null;

  void install() {
    final void Function(FlutterErrorDetails)? previous = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails d) {
      previous?.call(d);
      _error('flutter', d.exception, d.stack ?? StackTrace.empty);
    };
    final ErrorCallback? old = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object e, StackTrace s) {
      _error('uncaught', e, s);
      return old?.call(e, s) ?? false;
    };
    WidgetsBinding.instance.addTimingsCallback((List<FrameTiming> timings) {
      if (!auto && !active) return;
      for (final FrameTiming frame in timings) {
        _worst = max(_worst, frame.totalSpan.inMilliseconds.clamp(0, 3600000));
      }
      _frames += timings.length;
      _slow += timings
          .where((FrameTiming t) => t.totalSpan.inMilliseconds > 32)
          .length;
    });
  }

  void bind(String email, String token) {
    if (token == _token) return;
    _token = token;
    _client?.close(force: true);
    _client = null;
    if (token.isNotEmpty) {
      _client = Dio(
        BaseOptions(
          baseUrl: Endpoints.baseUrl,
          headers: <String, dynamic>{
            'Authorization': 'Bearer $token',
            if (Endpoints.apiKey.isNotEmpty) 'x-api-key': Endpoints.apiKey,
          },
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );
    }
    final String key = token.isEmpty || email.isEmpty
        ? ''
        : 'diagnostics.${sha256.convert(utf8.encode(email))}';
    if (key == _key) return;
    _key = key;
    sessionId = key.isEmpty ? '' : _id();
    _worst = 0;
    _timer?.cancel();
    _events.clear();
    _area = 'app';
    _until = _frames = _slow = _ticks = _last = 0;
    auto = false;
    _prefs = null;
    if (key.isNotEmpty) unawaited(_restore(key));
  }

  Future<void> _restore(String key) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (key != _key) return;
      _prefs = prefs;
      auto = prefs.getBool(key) ?? false;
      _until = prefs.getInt('$key.until') ?? 0;
      _timer = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
      if (auto) await _retry();
    } catch (_) {}
  }

  Future<void> setAuto(bool value) async {
    if (!ready) return;
    auto = value;
    final String key = _key;
    if (!value) {
      _frames = _slow = 0;
      await _prefs?.remove('$key.pending');
    }
    if (key == _key) await _prefs?.setBool(key, value);
  }

  Future<String> session(String action) async {
    if (!ready) return '请登录后重试';
    final String key = _key;
    if (action == 'stop') {
      _until = 0;
      await _prefs?.remove('$key.until');
    }
    if (key != _key) return '账号已切换';
    try {
      final Response<dynamic>? res = await _client?.post(
        'api/diagnostics/session/$action',
      );
      if (key != _key) return '账号已切换';
      final EventData data = res!.data as EventData;
      if (data['state'] == 'active') {
        if (action != 'accept' && !active) return '该账号已有诊断，本机未开启';
        if (!active) {
          _events.clear();
          _frames = _slow = 0;
        }
        final int seconds = data['seconds'] as int;
        _until = _now + seconds * 1000;
        await _prefs?.setInt('$key.until', _until);
        return '诊断中，剩余 ${(seconds / 60).ceil()} 分钟';
      }
      _until = 0;
      await _prefs?.remove('$key.until');
      return data['state'] == 'pending' ? '有诊断邀请' : '暂无邀请';
    } catch (_) {
      return '连接失败，请重试';
    }
  }

  void _tick() {
    _ticks++;
    if (auto) unawaited(_retry());
    if (active) {
      _record('frames', fields: <String, dynamic>{'ms': _worst});
      unawaited(_send('remote'));
    } else if (auto && _ticks % 5 == 0 && _frames > 0) {
      _record('frames', fields: <String, dynamic>{'ms': _worst});
      unawaited(_send('performance'));
    } else {
      return;
    }
    _worst = _frames = _slow = 0;
  }

  void playback({required bool video, bool failed = false}) {
    _record(
      'action',
      fields: <String, dynamic>{
        'area': video ? 'video' : 'audio',
        'error': failed ? 'PlaybackFailed' : 'PlaybackStart',
      },
    );
    if (failed && auto && _now - _last > 60000) {
      _last = _now;
      unawaited(_send('action'));
    }
  }

  void route(String path) {
    _area = diagnosticArea(path);
    _record('route');
  }

  void _record(String kind, {EventData? fields}) {
    if (_key.isEmpty) return;
    _events.add(<String, dynamic>{
      'kind': kind,
      'at': _now,
      'area': _area,
      ...?fields,
    });
    _events.removeWhere((EventData e) => _now - (e['at'] as int) > 900000);
    if (_events.length > 120) _events.removeAt(0);
  }

  final Map<String, Completer<EventData>> _waiting =
      <String, Completer<EventData>>{};
  void attachSdkFrames(SentryEvent event) {
    final Completer<EventData>? pending = _waiting[event.eventId.toString()];
    if (pending == null || pending.isCompleted) return;
    final List<SentryStackFrame> frames =
        event.exceptions?.lastOrNull?.stackTrace?.frames ??
        <SentryStackFrame>[];
    final List<String> locations = <String>[];
    for (final SentryStackFrame f in frames.reversed) {
      final String location = '${f.fileName}:${f.lineNo ?? 0}:${f.colNo ?? 0}';
      if (RegExp(
        r'^[A-Za-z0-9_.-]{1,100}\.dart:\d{1,7}:\d{1,6}$',
      ).hasMatch(location))
        locations.add(location);
      if (locations.length >= 8) break;
    }
    pending.complete(<String, dynamic>{
      'sdk_depth': frames.length.clamp(0, 9999),
      'sdk_frames': locations,
    });
  }

  void _error(String kind, Object e, StackTrace s) {
    if (!ready) return;
    final String name = e.runtimeType.toString().replaceAll(
      RegExp('[^a-zA-Z0-9_]'),
      '',
    );
    _record(
      kind,
      fields: <String, dynamic>{
        'error': RegExp(r'^[a-zA-Z_]\w{0,59}$').hasMatch(name) ? name : 'Error',
        'stack': sourceLocations(s),
      },
    );
    if (allowed) {
      final String id = _id();
      _events.last['event_id'] = id;
      _waiting[id] = Completer<EventData>();
      unawaited(_send(kind, persist: true));
      unawaited(
        Sentry.captureEvent(
          SentryEvent(
            eventId: SentryId.fromId(id),
            throwable: e,
            level: SentryLevel.error,
            tags: <String, String>{
              'diagnostic_session': sessionId,
              'diagnostic_event': id,
              'area': _area,
            },
          ),
          stackTrace: s,
        ),
      );
    }
  }

  Interceptor get interceptor => InterceptorsWrapper(
    onRequest: (RequestOptions o, RequestInterceptorHandler h) {
      if (_key.isNotEmpty && o.uri.host == Uri.parse(Endpoints.baseUrl).host) {
        final String id = List<String>.generate(
          16,
          (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        o.headers['X-Diagnostic-Id'] = id;
        o.extra['diagStart'] = _now;
        o.extra['diagOwner'] = _key;
      }
      h.next(o);
    },
    onResponse: (Response<dynamic> r, ResponseInterceptorHandler h) {
      _http(r.requestOptions, r.statusCode ?? 0);
      h.next(r);
    },
    onError: (DioException e, ErrorInterceptorHandler h) {
      if (e.type != DioExceptionType.cancel) {
        _http(e.requestOptions, e.response?.statusCode ?? 0);
      }
      h.next(e);
    },
  );
  void _http(RequestOptions o, int code) {
    if (o.extra['diagOwner'] != _key) return;
    _record(
      'http',
      fields: <String, dynamic>{
        'area': diagnosticArea(o.uri.path),
        'code': code,
        'ms': (_now - (o.extra['diagStart'] as int)).clamp(0, 3600000),
        'trace': o.headers['X-Diagnostic-Id'],
      },
    );
    if (allowed && Sentry.isEnabled) {
      final ISentrySpan span = Sentry.startTransaction(
        'api.${diagnosticArea(o.uri.path)}',
        'diagnostic.http',
        startTimestamp: DateTime.fromMillisecondsSinceEpoch(
          o.extra['diagStart'] as int,
          isUtc: true,
        ),
      );
      span.setTag('diagnostic_session', sessionId);
      span.setTag('diagnostic_request', o.headers['X-Diagnostic-Id'] as String);
      span.setTag('status', code.toString());
      unawaited(span.finish());
    }
    if (auto && (code >= 400 || code == 0) && _now - _last > 60000) {
      _last = _now;
      unawaited(_send('http'));
    }
  }

  Future<bool> feedback(int id) {
    _record('action', fields: <String, dynamic>{'area': 'feedback'});
    return _send('feedback', feedback: id);
  }

  Future<bool> _send(String kind, {int? feedback, bool persist = false}) async {
    if (!ready || _events.isEmpty) return false;
    final String key = _key;
    final EventData body = <String, dynamic>{
      'kind': kind,
      'session_id': sessionId,
      if (feedback != null) 'feedback': feedback,
      'events': _events.reversed
          .take(kind == 'remote' ? 120 : 60)
          .toList()
          .reversed
          .toList(),
      if (kind == 'remote' || kind == 'performance') ...<String, dynamic>{
        'frames': _frames,
        'slow': _slow,
      },
    };
    final List<EventData> events = body['events'] as List<EventData>;
    while (events.length > 1 && utf8.encode(jsonEncode(body)).length > 55000) {
      events.removeRange(0, events.length ~/ 2);
    }
    try {
      if (persist) {
        await _prefs?.setString('$key.pending', jsonEncode(body));
        final String id = events.last['event_id'] as String;
        final Completer<EventData>? pending = _waiting[id];
        if (pending != null) {
          final EventData snapshot = await pending.future.timeout(
            const Duration(seconds: 2),
            onTimeout: () => <String, dynamic>{},
          );
          _waiting.remove(id);
          if (key != _key || !auto) return false;
          events.last.addAll(snapshot);
          if (_prefs?.getString('$key.pending')?.contains(id) == true)
            await _prefs?.setString('$key.pending', jsonEncode(body));
        }
        if (key == _key && auto) await _retry();
        return true;
      }
      return await _post(key, body);
    } catch (_) {
      return false;
    }
  }

  bool _retrying = false;
  Future<void> _retry() async {
    final String key = _key;
    final String? pending = _prefs?.getString('$key.pending');
    if (_retrying || pending == null) return;
    _retrying = true;
    try {
      final EventData body = jsonDecode(pending) as EventData;
      final int at =
          ((body['events'] as List<dynamic>).last as EventData)['at'] as int;
      if (_now - at > 86400000 || await _post(key, body)) {
        if (key == _key && pending == _prefs?.getString('$key.pending')) {
          await _prefs?.remove('$key.pending');
        }
      }
    } catch (_) {
    } finally {
      _retrying = false;
    }
  }

  Future<bool> _post(String key, EventData body) async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    body['version'] = '${info.version}+${info.buildNumber}';
    if (Platform.isAndroid) {
      final AndroidDeviceInfo device = await DeviceInfoPlugin().androidInfo;
      body['model'] = device.model
          .replaceAll(RegExp('[^a-zA-Z0-9 .()+-]'), '')
          .split('')
          .take(60)
          .join();
      body['sdk'] = device.version.sdkInt;
    }
    if (key != _key ||
        (body['kind'] == 'remote'
            ? !active
            : body['kind'] != 'feedback' && !auto)) {
      return false;
    }
    return (await _client?.post<dynamic>(
          'api/diagnostics',
          data: body,
        ))?.statusCode ==
        200;
  }
}

class DiagnosticSettings extends StatefulWidget {
  const DiagnosticSettings({super.key});
  @override
  State<DiagnosticSettings> createState() => _DiagnosticSettingsState();
}

class _DiagnosticSettingsState extends State<DiagnosticSettings> {
  String status = '';
  Future<void> check(String action) async {
    final String value = await diagnostics.session(action);
    if (mounted) setState(() => status = value);
  }

  @override
  void initState() {
    super.initState();
    unawaited(check('check'));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('问题诊断')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: <Widget>[
        const Text(
          '用于排查故障。上传账号关联的版本、机型、系统版本、页面类别、接口状态与耗时、请求编号、慢帧统计和异常代码位置。管理员可查看并使用云端 AI 分析脱敏事件。报告保留 14 天。不含聊天正文、录音或密码。',
        ),
        SwitchListTile(
          title: const Text('自动上报异常与性能'),
          subtitle: const Text(
            '开启后同时向 Sentry 发送脱敏错误栈、随机关联编号和约 1% 的接口性能样本。关闭后停止新上报。',
          ),
          value: diagnostics.auto,
          onChanged: !diagnostics.ready
              ? null
              : (bool v) {
                  unawaited(diagnostics.setAuto(v));
                  setState(() {});
                },
        ),
        const Divider(),
        const Text('远程诊断仅在你同意后每分钟上传近期事件，最长 30 分钟，可随时停止。收到客服通知后，请刷新邀请。'),
        Text(status),
        TextButton(onPressed: () => check('check'), child: const Text('刷新邀请')),
        if (status == '有诊断邀请')
          FilledButton(
            onPressed: () => check('accept'),
            child: const Text('同意诊断 30 分钟'),
          ),
        if (diagnostics.active || status == '有诊断邀请')
          TextButton(
            onPressed: () => check('stop'),
            child: const Text('拒绝或停止诊断'),
          ),
      ],
    ),
  );
}

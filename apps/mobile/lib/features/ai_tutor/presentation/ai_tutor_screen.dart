import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Phase-1 DeepTutor shell: WebView + JS bridge (PRD §7.2 / §7.3).
///
/// Until DeepTutor static assets are hosted, loads an on-device bridge harness
/// that exercises initContext / openMaterial / requestDigitalHuman.
class AiTutorScreen extends ConsumerStatefulWidget {
  const AiTutorScreen({
    this.materialId = '',
    this.materialType = '',
    super.key,
  });

  final String materialId;
  final String materialType;

  @override
  ConsumerState<AiTutorScreen> createState() => _AiTutorScreenState();
}

class _AiTutorScreenState extends ConsumerState<AiTutorScreen> {
  late final WebViewController _controller;
  bool _ready = false;
  String _status = '正在加载 AI 导师…';
  String? _tutorSessionId;

  LearnLoopClient _loop() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppDesignTokens.softWhite)
      ..addJavaScriptChannel(
        'AcquireTutorBridge',
        onMessageReceived: (JavaScriptMessage message) {
          unawaited(_onBridgeMessage(message.message));
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            unawaited(_injectContext());
            unawaited(_ensureTutorSession());
            if (mounted) {
              setState(() {
                _ready = true;
                _status = 'AI 导师已就绪';
              });
            }
          },
        ),
      )
      ..loadHtmlString(_harnessHtml);
  }

  Future<void> _ensureTutorSession() async {
    if (_tutorSessionId != null) return;
    try {
      final Map<String, dynamic> started = await _loop().startTutorSession(
        materialId: widget.materialId,
        intent: widget.materialType.isEmpty ? 'general' : widget.materialType,
      );
      _tutorSessionId = '${started['session_id'] ?? ''}';
    } catch (_) {
      // Quota / offline: harness still usable locally.
    }
  }

  Future<void> _injectContext() async {
    final AuthSessionState auth = ref.read(authSessionProvider);
    final String apiBase =
        ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl;
    final Map<String, Object?> payload = <String, Object?>{
      'event': 'initContext',
      'user_id': auth.memberNo.isNotEmpty ? auth.memberNo : auth.email,
      'stage': '',
      'weak_list': <String>[],
      'material_id': widget.materialId,
      'material_type': widget.materialType,
      'api_base': apiBase,
    };
    await _controller.runJavaScript(
      'window.__acquireOnNative && window.__acquireOnNative(${jsonEncode(payload)});',
    );
    if (widget.materialId.isNotEmpty) {
      final Map<String, Object?> open = <String, Object?>{
        'event': 'openMaterial',
        'material_type': widget.materialType,
        'material_id': widget.materialId,
        'content': '',
      };
      await _controller.runJavaScript(
        'window.__acquireOnNative && window.__acquireOnNative(${jsonEncode(open)});',
      );
    }
  }

  Future<void> _onBridgeMessage(String raw) async {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
      final String event = '${map['event'] ?? ''}'.trim();
      if (event == 'requestDigitalHuman') {
        final String materialId =
            '${map['material_id'] ?? widget.materialId}'.trim();
        final String materialType =
            '${map['material_type'] ?? widget.materialType}'.trim();
        if (!mounted || materialId.isEmpty) return;
        await showGuidedLessonLayer(
          context,
          materialType: materialType.isEmpty ? 'chunk' : materialType,
          materialId: materialId,
        );
        return;
      }
      if (event == 'quizGenerated' ||
          event == 'wordMarked' ||
          event == 'noteSaved') {
        unawaited(_persistBridgeEvent(event, map));
        if (!mounted) return;
        setState(() => _status = '已同步：$event');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已写入学习事件：$event')),
        );
      }
    } catch (_) {
      // Ignore malformed bridge payloads.
    }
  }

  Future<void> _persistBridgeEvent(
    String event,
    Map<String, dynamic> map,
  ) async {
    final LearnLoopClient client = _loop();
    final String materialId =
        '${map['material_id'] ?? widget.materialId}'.trim();
    try {
      if (event == 'quizGenerated') {
        final Object? items = map['items'];
        final Map<String, dynamic>? first = items is List && items.isNotEmpty
            ? (items.first is Map
                ? Map<String, dynamic>.from(items.first as Map)
                : null)
            : null;
        await client.saveQuizItem(
          sourceMaterialId: materialId,
          stem: '${first?['stem'] ?? map['stem'] ?? 'tutor quiz'}',
          answer: '${first?['answer'] ?? map['answer'] ?? ''}',
        );
        return;
      }
      final String type = switch (event) {
        'wordMarked' => 'tutor_word_marked',
        'noteSaved' => 'tutor_note_saved',
        _ => 'tutor_event',
      };
      await client.postEvent(
        module: 'tutor',
        eventType: type,
        payload: <String, Object?>{
          'material_id': materialId,
          'word': '${map['word'] ?? ''}',
          'session_id': _tutorSessionId ?? '',
        },
      );
    } catch (_) {
      // Best-effort sync.
    }
  }

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      topBar: PadTopBar(
        title: 'AI 导师',
        subtitle: _status,
      ),
      body: Column(
        children: <Widget>[
          if (!_ready)
            LinearProgressIndicator(
              minHeight: 2,
              color: AppDesignTokens.brandGreen,
              backgroundColor: AppDesignTokens.softGray,
            ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}

const String _harnessHtml = '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>AI 导师</title>
<style>
  :root { color-scheme: dark light; }
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    margin: 0; padding: 20px; background: #1A1C20; color: #F3F4F6; }
  h1 { font-size: 22px; margin: 0 0 8px; }
  p { color: #9AA0AE; line-height: 1.5; }
  .card { background: #22252E; border-radius: 14px; padding: 16px; margin: 14px 0; }
  button { background: #58CC02; color: #fff; border: 0; border-radius: 12px;
    padding: 12px 16px; font-weight: 700; margin: 6px 6px 0 0; }
  button.secondary { background: #343845; }
  #log { white-space: pre-wrap; font-size: 12px; color: #9AA0AE; }
</style>
</head>
<body>
  <h1>AI 导师 · DeepTutor</h1>
  <p>一期 WebView 壳。后续替换为 DeepTutor 静态资源；JS 桥协议已接通。</p>
  <div class="card">
    <div id="ctx">等待 initContext…</div>
  </div>
  <div class="card">
    <button onclick="markWord()">标记生词</button>
    <button onclick="genQuiz()">生成题目</button>
    <button class="secondary" onclick="askDh()">让数字人领读这段</button>
  </div>
  <div class="card"><div id="log"></div></div>
<script>
  function post(payload) {
    try {
      AcquireTutorBridge.postMessage(JSON.stringify(payload));
      log('→ ' + payload.event);
    } catch (e) { log('bridge error: ' + e); }
  }
  function log(msg) {
    var el = document.getElementById('log');
    el.textContent = (new Date().toLocaleTimeString()) + ' ' + msg + '\\n' + el.textContent;
  }
  window.__acquireOnNative = function (payload) {
    log('← ' + (payload && payload.event));
    if (payload && payload.event === 'initContext') {
      document.getElementById('ctx').textContent =
        '用户 ' + (payload.user_id || '-') +
        ' · 素材 ' + (payload.material_id || '（通用答疑）');
    }
    if (payload && payload.event === 'openMaterial') {
      window.__mid = payload.material_id || '';
      document.getElementById('ctx').textContent +=
        '\\n打开素材：' + payload.material_type + '/' + payload.material_id;
    }
    if (payload && payload.material_id) {
      window.__mid = payload.material_id;
    }
  };
  function markWord() {
    post({ event: 'wordMarked', word: 'turns out', context: 'it turns out', material_id: window.__mid || '' });
  }
  function genQuiz() {
    post({ event: 'quizGenerated', material_id: window.__mid || '', items: [{ stem: 'demo', answer: 'A' }] });
  }
  function askDh() {
    post({ event: 'requestDigitalHuman', material_id: window.__mid || 'it_turns_out', material_type: 'chunk', segment: 'demo1' });
  }
</script>
</body>
</html>
''';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';

/// Args for paid Papermorph WebBook playback (from 每天一节课 generation).
class TutorPapermorphArgs {
  const TutorPapermorphArgs({
    this.lessonId = '',
    this.lesson,
    this.debugSample = false,
  });

  final String lessonId;
  /// `{title, scenes:[{kind,title,narration,demo_text}]}` already shaped.
  final Map<String, dynamic>? lesson;
  final bool debugSample;
}

/// Papermorph player: injects generated lesson JSON into the WebBook engine.
class TutorPapermorphScreen extends ConsumerStatefulWidget {
  const TutorPapermorphScreen({
    this.args = const TutorPapermorphArgs(debugSample: true),
    super.key,
  });

  final TutorPapermorphArgs args;

  static const String playerAsset =
      'assets/webview/tutor_papermorph/player.html';
  static const String sampleAsset =
      'assets/webview/tutor_papermorph/index.html';

  @override
  ConsumerState<TutorPapermorphScreen> createState() =>
      _TutorPapermorphScreenState();
}

class _TutorPapermorphScreenState extends ConsumerState<TutorPapermorphScreen>
    with WidgetsBindingObserver {
  late final WebViewController _controller;
  bool _ready = false;
  bool _loading = true;
  String? _error;
  String _title = '伴学课件';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final bool sampleOnly = widget.args.debugSample &&
        widget.args.lesson == null &&
        widget.args.lessonId.trim().isEmpty;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppDesignTokens.softWhite)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _ready = true);
            if (sampleOnly) {
              setState(() => _loading = false);
            } else {
              unawaited(_injectLesson());
            }
          },
        ),
      );
    if (sampleOnly) {
      _loading = false;
      _controller.loadFlutterAsset(TutorPapermorphScreen.sampleAsset);
    } else {
      _controller.loadFlutterAsset(TutorPapermorphScreen.playerAsset);
    }
  }

  Future<void> _runPapermorphJs(String call) async {
    try {
      await _controller.runJavaScript(
        'window.AcquirePapermorph && window.AcquirePapermorph.$call;',
      );
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        unawaited(_runPapermorphJs('pause()'));
      case AppLifecycleState.resumed:
        unawaited(_runPapermorphJs('resume()'));
      case AppLifecycleState.detached:
        unawaited(_runPapermorphJs('dispose()'));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_runPapermorphJs('dispose()'));
    super.dispose();
  }

  LearnLoopClient _loop() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  Future<void> _injectLesson() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      Map<String, dynamic>? lesson = widget.args.lesson == null
          ? null
          : Map<String, dynamic>.from(widget.args.lesson!);
      final String lessonId = widget.args.lessonId.trim();
      if (lessonId.isNotEmpty) {
        // Play endpoint consumes dh_guided_lesson quota (paid course surface).
        final Map<String, dynamic> played =
            await _loop().playBasicLessonPapermorph(lessonId: lessonId);
        final Object? pm = played['papermorph'];
        if (pm is Map) {
          lesson = Map<String, dynamic>.from(pm);
        }
      } else if (lesson != null && lesson['scenes'] is List) {
        // Local preview without lesson id — no quota (debug / offline draft).
      }
      if (lesson == null || lesson['scenes'] is! List) {
        throw StateError('课件为空');
      }
      final List<dynamic> scenes = lesson['scenes']! as List<dynamic>;
      if (scenes.isEmpty) throw StateError('课件场景为空');
      _title = '${lesson['title'] ?? '伴学课件'}';
      final String payload = jsonEncode(lesson);
      await _controller.runJavaScript(
        'window.loadAcquireLesson($payload);'
        'var w=document.getElementById("acquire-wait"); if(w) w.remove();',
      );
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      final String msg = '$e'.contains('402') || '$e'.contains('quota')
          ? '评测服务暂未开通或今日次数已用完，请稍后重试'
          : '课件加载失败，请稍后重试';
      setState(() {
        _loading = false;
        _error = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go(AppNavDestination.aiTutor.route);
                      }
                    },
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 18,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: <Widget>[
                  if (_error == null) WebViewWidget(controller: _controller),
                  if (_error != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppDesignTokens.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: () => unawaited(_injectLesson()),
                              child: Text(
                                '重试',
                                style: TextStyle(
                                  color: AppDesignTokens.brandGreen,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_loading || !_ready)
                    ColoredBox(
                      color: AppDesignTokens.softWhite.withValues(alpha: 0.72),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppDesignTokens.navAccent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

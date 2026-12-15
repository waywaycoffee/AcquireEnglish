import '../../ai_tutor/presentation/page_companion.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../player/domain/pronunciation_assessment.dart';
import '../../player/presentation/widgets/pronunciation_assessment_dialog.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';

/// Sentence-level tap-to-read (EchoFlow / nce-flow kernel) via embedded H5.
///
/// Distinct from [TapPictureBookReaderScreen] (PDF canvas hotspots).
class NceSentencePlayerScreen extends ConsumerStatefulWidget {
  const NceSentencePlayerScreen({
    this.docId,
    this.voice,
    this.pageIndex = 0,
    this.title,
    this.demo = false,
    super.key,
  });

  final String? docId;
  final String? voice;
  final int pageIndex;
  final String? title;
  final bool demo;

  @override
  ConsumerState<NceSentencePlayerScreen> createState() =>
      _NceSentencePlayerScreenState();
}

class _NceSentencePlayerScreenState
    extends ConsumerState<NceSentencePlayerScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    if (!_ready) return CompanionPassage(_title, '');
    final Object result = await _controller.runJavaScriptReturningResult(
      'window.AcquireNcePlayer.pause(); window.AcquireNcePlayer.getState().index;',
    );
    final int index = int.tryParse('$result') ?? 0;
    final String text = index >= 0 && index < _sentences.length ? _sentences[index] : '';
    return CompanionPassage(
      _title,
      text,
      type: 'reading',
      id: widget.docId ?? '',
      page: CompanionPage(
        title: _title,
        number: index + 1,
        total: _sentences.length,
        unit: '句',
      ),
    );
  }

  List<String> _sentences = const <String>[];

  void _rememberSentences(Object? rows) {
    if (rows is List) {
      _sentences = [for (final row in rows) row is Map ? "${row['en'] ?? row['text'] ?? ''}" : ''];
    }
  }

  late final WebViewController _controller;
  bool _ready = false;
  String? _error;
  String _title = '句子点读';
  bool _warnedEmptyAudio = false;

  @override
  void initState() {
    super.initState();
    _title = (widget.title ?? '').trim().isEmpty ? '句子点读' : widget.title!.trim();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppDesignTokens.softWhite)
      ..addJavaScriptChannel(
        'AcquireNceHost',
        onMessageReceived: _onBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            unawaited(_injectAfterLoad());
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted) return;
            setState(() => _error = error.description);
          },
        ),
      );
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    try {
      await _controller.loadFlutterAsset(
        'assets/webview/nce_player/index.html',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '无法加载点读页：$error');
    }
  }

  Future<void> _injectAfterLoad() async {
    final Brightness brightness = Theme.of(context).brightness;
    final String theme = brightness == Brightness.dark ? 'dark' : 'light';
    Map<String, dynamic>? manifest;
    Object? lastError;
    try {
      final AcquireApiClient api = ref.read(acquireApiClientProvider);
      if (widget.demo || (widget.docId ?? '').trim().isEmpty) {
        manifest = await api.getNcePlayerDemoManifest();
      } else {
        manifest = await api.getNcePlayerManifest(
          docId: widget.docId!.trim(),
          voice: widget.voice,
          pageIndex: widget.pageIndex,
          title: widget.title,
        );
      }
    } catch (error) {
      lastError = error;
    }
    manifest ??= await _loadBundledDemoManifest();
    if (manifest == null) {
      if (!mounted) return;
      setState(() {
        _error = lastError == null
            ? '没有可用的点读课文（TTS pack 未就绪时可先用演示课）'
            : '$lastError';
      });
      return;
    }
    final String title = '${manifest['title'] ?? _title}'.trim();
    final Map<String, dynamic> config = <String, dynamic>{
      'theme': theme,
      'langMode': 'bi',
      'manifest': manifest,
    };
    final String js =
        'window.AcquireNcePlayer && window.AcquireNcePlayer.applyConfig(${jsonEncode(config)});';
    try {
      await _controller.runJavaScript(js);
      if (!mounted) return;
      setState(() {
        _ready = true;
        _title = title.isEmpty ? _title : title;
        _error = null;
      });
      _rememberSentences(manifest['sentences']);
      _maybeWarnEmptyAudio(manifest);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '注入 manifest 失败：$error');
    }
  }

  void _maybeWarnEmptyAudio(Map<String, dynamic> manifest) {
    if (_warnedEmptyAudio || !mounted) return;
    final Object? sentences = manifest['sentences'];
    if (sentences is! List || sentences.isEmpty) return;
    var withAudio = 0;
    for (final Object? row in sentences) {
      if (row is! Map) continue;
      final String url = '${row['audioUrl'] ?? row['audio_url'] ?? ''}'.trim();
      if (url.isNotEmpty) withAudio += 1;
    }
    if (withAudio > 0) return;
    _warnedEmptyAudio = true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('演示课暂无云端音频，将使用系统朗读（流畅度受限）'),
      ),
    );
  }

  void _onBridgeMessage(JavaScriptMessage message) {
    Map<String, dynamic> payload;
    try {
      final Object? decoded = jsonDecode(message.message);
      if (decoded is! Map) return;
      payload = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    final String type = '${payload['type'] ?? ''}'.trim();
    if (type == 'requestShadow') {
      unawaited(_openShadow(payload));
      return;
    }
    if (type == 'progress') {
      final String source = '${payload['source'] ?? ''}'.trim();
      if (source == 'tts-fallback' && !_warnedEmptyAudio && mounted) {
        _warnedEmptyAudio = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('当前句无云端音频，已回退系统朗读'),
          ),
        );
      }
      return;
    }
    if (type == 'error') {
      final String msg = '${payload['message'] ?? '点读页错误'}'.trim();
      if (!mounted || msg.isEmpty) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<Map<String, dynamic>?> _loadBundledDemoManifest() async {
    try {
      final String raw = await rootBundle.loadString(
        'assets/webview/nce_player/samples/demo-lesson.json',
      );
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<void> _openShadow(Map<String, dynamic> payload) async {
    final String en = '${payload['en'] ?? ''}'.trim();
    if (en.isEmpty || !mounted) return;
    await showPronunciationAssessmentDialog(
      context,
      target: PronunciationAssessmentTarget.wordOnly(en),
      readingPractice: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          _title,
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        actions: <Widget>[
          if (!_ready && _error == null)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          WebViewWidget(controller: _controller),
          if (_error != null)
            Positioned.fill(
              child: ColoredBox(
                color: AppDesignTokens.softWhite,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppDesignTokens.textSecondary),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () {
                            setState(() => _error = null);
                            unawaited(_bootstrap());
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

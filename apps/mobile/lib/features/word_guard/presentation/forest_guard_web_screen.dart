import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../router/rail_branch_stack.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Full Forest Guard (弹珠 + 塔防 + 养成) hosted as local Three.js prototype.
class ForestGuardWebScreen extends StatefulWidget {
  const ForestGuardWebScreen({super.key});

  @override
  State<ForestGuardWebScreen> createState() => _ForestGuardWebScreenState();
}

class _ForestGuardWebScreenState extends State<ForestGuardWebScreen>
    with WidgetsBindingObserver {
  late final WebViewController _controller;
  String? _error;
  bool _ready = false;
  bool _branchActive = true;
  bool _disposedSession = false;
  HttpServer? _assetServer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppDesignTokens.softWhite)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _ready = true);
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted) return;
            // CDN three.js may fail offline — surface once.
            if (_error != null) return;
            setState(() => _error = error.description);
          },
        ),
      );
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    setState(() {
      _ready = false;
      _error = null;
    });
    try {
      // A loopback origin lets the WebView load ES modules and relative art.
      final HttpServer server =
          _assetServer ??
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (!mounted) {
        await server.close(force: true);
        return;
      }
      if (_assetServer == null) {
        _assetServer = server;
        server.listen(_serveAsset);
      } else if (!identical(_assetServer, server)) {
        await server.close(force: true);
        return;
      }
      await _controller.loadRequest(
        Uri.http('127.0.0.1:${server.port}', '/index.html'),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '无法加载森林守卫：$error');
    }
  }

  Future<void> _serveAsset(HttpRequest request) async {
    final String path = request.uri.path;
    if (request.method != 'GET' ||
        !RegExp(
          r'^/(index\.html|game\.js|api\.js|assets/[\w.-]+\.(png|jpg|webp))$',
        ).hasMatch(path)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    try {
      final ByteData data = await rootBundle.load(
        'assets/webview/forest_guard$path',
      );
      request.response.headers.contentType = switch (path.split('.').last) {
        'html' => ContentType.html,
        'js' => ContentType('text', 'javascript', charset: 'utf-8'),
        'jpg' => ContentType('image', 'jpeg'),
        'webp' => ContentType('image', 'webp'),
        _ => ContentType('image', 'png'),
      };
      request.response.add(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    // AssetBundle reports a missing image (including optional fallbacks) as FlutterError.
    // ignore: avoid_catching_errors
    } on FlutterError {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  }

  Future<void> _runGuardJs(String call) async {
    try {
      await _controller.runJavaScript(
        'window.AcquireForestGuard && window.AcquireForestGuard.$call;',
      );
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        unawaited(_runGuardJs('pause()'));
      case AppLifecycleState.resumed:
        if (_branchActive && !_disposedSession) {
          unawaited(_runGuardJs('resume()'));
        }
      case AppLifecycleState.detached:
        unawaited(_tearDownSession());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool active = RailBranchActive.of(context);
    if (_branchActive && !active) {
      // Rail branch stays mounted; stop the WebGL loop so it cannot run
      // while the learner is on another channel.
      unawaited(_runGuardJs('pause()'));
      unawaited(_runGuardJs('dispose()'));
      _disposedSession = true;
    } else if (!_branchActive && active && _disposedSession) {
      _disposedSession = false;
      unawaited(_bootstrap());
    }
    _branchActive = active;
  }

  Future<void> _tearDownSession() async {
    await _runGuardJs('pause()');
    await _runGuardJs('dispose()');
    try {
      await _controller.loadRequest(Uri.parse('about:blank'));
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_tearDownSession());
    unawaited(_assetServer?.close(force: true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          '森林守卫',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: () => unawaited(_bootstrap()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          WebViewWidget(controller: _controller),
          if (!_ready && _error == null)
            const Center(child: CircularProgressIndicator()),
          if (_error != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 24,
              child: Material(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(14),
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '部分资源加载失败（需联网拉 Three.js）：$_error',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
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

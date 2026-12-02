import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
    try {
      await _controller.loadFlutterAsset(
        'assets/webview/forest_guard/index.html',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '无法加载森林守卫：$error');
    }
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
        unawaited(_runGuardJs('resume()'));
      case AppLifecycleState.detached:
        unawaited(_runGuardJs('dispose()'));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_runGuardJs('dispose()'));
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

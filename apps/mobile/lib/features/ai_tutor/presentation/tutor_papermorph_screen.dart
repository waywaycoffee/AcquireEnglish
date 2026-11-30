import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';

/// Debug / preview of design/tutor-papermorph via bundled WebView assets.
class TutorPapermorphScreen extends StatefulWidget {
  const TutorPapermorphScreen({super.key});

  static const String webAsset = 'assets/webview/tutor_papermorph/index.html';

  @override
  State<TutorPapermorphScreen> createState() => _TutorPapermorphScreenState();
}

class _TutorPapermorphScreenState extends State<TutorPapermorphScreen> {
  late final WebViewController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppDesignTokens.softWhite)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _ready = true);
          },
        ),
      );
    _controller.loadFlutterAsset(TutorPapermorphScreen.webAsset);
  }

  @override
  Widget build(BuildContext context) {
    return PadScaffold(
      currentDestination: AppNavDestination.settings,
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
                        context.go('/settings');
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
                      'Papermorph 预览（调试）',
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
                  WebViewWidget(controller: _controller),
                  if (!_ready)
                    Center(
                      child: CircularProgressIndicator(
                        color: AppDesignTokens.navAccent,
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

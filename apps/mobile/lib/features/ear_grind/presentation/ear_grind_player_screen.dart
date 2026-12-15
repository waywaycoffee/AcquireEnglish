import '../../ai_tutor/presentation/page_companion.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ear_grind_controller.dart';
import 'ear_polish_theme.dart';
import 'widgets/ear_polish_player_panel.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// 磨耳朵全屏 / 展开面板：对齐 Pencil Mt2aV，锁屏后台由 [EarGrindForeground] 维持。
class EarGrindPlayerScreen extends ConsumerStatefulWidget {
  const EarGrindPlayerScreen({super.key});

  @override
  ConsumerState<EarGrindPlayerScreen> createState() =>
      _EarGrindPlayerScreenState();
}

class _EarGrindPlayerScreenState extends ConsumerState<EarGrindPlayerScreen>
    with WidgetsBindingObserver implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    final EarGrindState state = ref.read(earGrindProvider);
    if (state.playing) await ref.read(earGrindProvider.notifier).togglePlay();
    return CompanionPassage('磨耳朵', state.session?.title ?? '');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Primary wiring lives on MyApp; keep a local observer so player-only
    // tests / deep links still arm audio-only if the root observer is late.
    final EarGrindController c = ref.read(earGrindProvider.notifier);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(c.onAppLifecycle(AppLifecycleHint.background));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(c.onAppLifecycle(AppLifecycleHint.foreground));
    }
  }

  Future<void> _end(BuildContext context) async {
    await ref.read(earGrindProvider.notifier).stopAndClose();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final EarGrindState st = ref.watch(earGrindProvider);
    final EarGrindSession? session = st.session;
    if (session == null) {
      return Scaffold(
        backgroundColor: EarPolishTheme.bg,
        appBar: AppBar(
          leading: secondaryBackLeading(context),
          backgroundColor: EarPolishTheme.bg,
          foregroundColor: EarPolishTheme.textPrimary,
          title: const Text('磨耳朵'),
        ),
        body: const Center(
          child: Text(
            '尚未选择媒体',
            style: TextStyle(color: EarPolishTheme.textSecondary),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: EarPolishTheme.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: EarPolishTheme.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '磨耳朵 · 后台播放',
                          style: TextStyle(
                            color: EarPolishTheme.lime,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          session.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: EarPolishTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: <Widget>[
                  EarPolishPlayerPanel(
                    showLockHint: true,
                    onEnd: () => _end(context),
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
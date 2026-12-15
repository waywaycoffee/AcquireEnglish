import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/daily_fortune_store.dart';
import '../domain/daily_fortune.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

Future<void> openDailyFortuneDraw(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const DailyFortuneScreen(),
    ),
  );
}

class DailyFortuneCta extends ConsumerWidget {
  const DailyFortuneCta({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String account = ref.watch(studyAccountProvider);
    final bool drawn = DailyFortuneStore(account).hasDrawnToday();
    return FilledButton(
      onPressed: () => openDailyFortuneDraw(context),
      style: FilledButton.styleFrom(
        backgroundColor: drawn
            ? AppDesignTokens.primaryBlueDark
            : const Color(0xFFE8A838),
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w900,
        ),
      ),
      child: Text(drawn ? '查看今日运势' : '抽一签 · 今日运势'),
    );
  }
}

class DailyFortuneScreen extends ConsumerStatefulWidget {
  const DailyFortuneScreen({super.key});

  @override
  ConsumerState<DailyFortuneScreen> createState() => _DailyFortuneScreenState();
}

class _DailyFortuneScreenState extends ConsumerState<DailyFortuneScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake;
  DailyFortune? _fortune;
  bool _revealed = false;
  bool _drawing = false;

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    final String account = ref.read(studyAccountProvider);
    final DailyFortune? existing = DailyFortuneStore(account).loadToday();
    if (existing != null) {
      _fortune = existing;
      _revealed = true;
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  Future<void> _draw() async {
    if (_drawing || _revealed) return;
    setState(() => _drawing = true);
    HapticFeedback.mediumImpact();
    await _shake.forward(from: 0);
    final String account = ref.read(studyAccountProvider);
    final DailyFortune fortune = DailyFortuneStore(account).drawOrLoad();
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _fortune = fortune;
      _revealed = true;
      _drawing = false;
    });
  }

  Color _tierColor(FortuneTier tier) => switch (tier) {
        FortuneTier.good => AppDesignTokens.brandGreen,
        FortuneTier.medium => const Color(0xFFE8A838),
        FortuneTier.bad => AppDesignTokens.dangerText,
      };

  String _tierLabel(FortuneTier tier) => switch (tier) {
        FortuneTier.good => '好运 70%',
        FortuneTier.medium => '中等 15%',
        FortuneTier.bad => '波折 15%',
      };

  @override
  Widget build(BuildContext context) {
    final DailyFortune? fortune = _fortune;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.appWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          '今日运势签',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            color: AppDesignTokens.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '完成今日复习任务后可抽一次',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '好运约七成 · 中等与波折各一成半',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: _shake,
                builder: (BuildContext context, Widget? child) {
                  final double t = _shake.value;
                  final double dx =
                      sin(t * pi * 8) * (1 - t) * 14;
                  return Transform.translate(
                    offset: Offset(dx, 0),
                    child: child,
                  );
                },
                child: Center(
                  child: Container(
                    width: 220,
                    height: 280,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppDesignTokens.appWhite,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: fortune == null
                            ? AppDesignTokens.borderGray
                            : _tierColor(fortune.tier),
                        width: 3,
                      ),
                      boxShadow: AppDesignTokens.toyCardShadow,
                    ),
                    child: _revealed && fortune != null
                        ? Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Text(
                                  '🎋',
                                  style: TextStyle(fontSize: 42),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  fortune.title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                    color: _tierColor(fortune.tier),
                                    height: 1.25,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _tierLabel(fortune.tier),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: AppDesignTokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                '🎋',
                                style: TextStyle(fontSize: 56),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _drawing ? '抽签中…' : '轻触下方抽签',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: AppDesignTokens.textPrimary,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              const Spacer(),
              if (_revealed && fortune != null) ...<Widget>[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '运势解读',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        fortune.summary,
                        style: TextStyle(
                          fontSize: 18,
                          height: 1.45,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '今日建议',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: _tierColor(fortune.tier),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        fortune.advice,
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.45,
                          fontWeight: FontWeight.w700,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    textStyle: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  child: const Text('收下运势'),
                ),
              ] else
                FilledButton(
                  onPressed: _drawing ? null : _draw,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE8A838),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(56),
                    textStyle: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  child: Text(_drawing ? '摇签中…' : '抽一签'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

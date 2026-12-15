import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/learn_loop_client.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Exam / stage goal picker — Home › 配置 › 学习目标 (Pencil confirm).
class LearningGoalScreen extends ConsumerStatefulWidget {
  const LearningGoalScreen({super.key});

  @override
  ConsumerState<LearningGoalScreen> createState() => _LearningGoalScreenState();
}

class _LearningGoalScreenState extends ConsumerState<LearningGoalScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _catalog = const <Map<String, dynamic>>[];
  String _selected = '';
  bool _confirmed = false;
  bool _saving = false;

  static const List<Map<String, String>> _fallbackGoals =
      <Map<String, String>>[
    <String, String>{'code': 'zhongkao', 'title': '中考'},
    <String, String>{'code': 'gaokao', 'title': '高考'},
    <String, String>{'code': 'cet4', 'title': '四级'},
    <String, String>{'code': 'cet6', 'title': '六级'},
    <String, String>{'code': 'ielts', 'title': 'IELTS'},
    <String, String>{'code': 'toefl', 'title': 'TOEFL'},
    <String, String>{'code': 'ket', 'title': 'KET'},
    <String, String>{'code': 'pet', 'title': 'PET'},
  ];

  LearnLoopClient _client() => LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final LearnLoopClient client = _client();
      final List<Map<String, dynamic>> catalog = await client.goalCatalog();
      final Map<String, dynamic> mine = await client.myGoal();
      if (!mounted) return;
      setState(() {
        _catalog = catalog.isEmpty
            ? _fallbackGoals
                .map(Map<String, dynamic>.from)
                .toList(growable: false)
            : catalog;
        _selected = '${mine['goal_code'] ?? ''}'.trim();
        _confirmed = mine['confirmed'] == true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _catalog = _fallbackGoals
            .map(Map<String, dynamic>.from)
            .toList(growable: false);
        _error = ref.read(authSessionProvider).isLoggedIn
            ? null
            : '请先登录后再设定学习目标。';
      });
    }
  }

  String _shortTitle(Map<String, dynamic> row) {
    final String code = '${row['code'] ?? ''}'.trim();
    final String title = '${row['title'] ?? code}'.trim();
    return switch (code) {
      'cet4' => '四级',
      'cet6' => '六级',
      'ielts' => 'IELTS',
      'toefl' => 'TOEFL',
      _ => title.length > 8 ? code.toUpperCase() : title,
    };
  }

  Future<void> _save({required bool popAfter}) async {
    if (_selected.isEmpty || _saving) return;
    if (!ref.read(authSessionProvider).isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录后再保存学习目标')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await _client().setGoal(goalCode: _selected);
      if (!mounted) return;
      setState(() {
        _confirmed = true;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('学习目标已确认，将用于选材难度（不自动改目标）')),
      );
      if (popAfter && mounted) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/home/config');
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存失败，请稍后重试')),
      );
    }
  }

  void _later() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home/config');
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.navAccent;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color card = AppDesignTokens.appWhite;
    final Color border = AppDesignTokens.borderGray;
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: ink,
        elevation: 0,
        title: const SizedBox.shrink(),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: <Widget>[
                      Text(
                        '学习目标',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 28,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '考试目标会映射到辅导选材，不会自动替你推定水平',
                        style: TextStyle(
                          color: muted,
                          height: 1.45,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: card,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          children: <Widget>[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.asset(
                                persona.assetPath,
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 64,
                                  height: 64,
                                  color: AppDesignTokens.navAccentSoft,
                                  child: Icon(
                                    Icons.face_retouching_natural_rounded,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    persona.displayName,
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '来自配置 · 影响伴学选材',
                                    style: TextStyle(
                                      color: muted,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(color: AppDesignTokens.dangerText),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Text(
                        '我的目标',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                          const int columns = 4;
                          const double gap = 10;
                          final double width =
                              (constraints.maxWidth - gap * (columns - 1)) /
                                  columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: <Widget>[
                              for (final Map<String, dynamic> row in _catalog)
                                SizedBox(
                                  width: width,
                                  child: _GoalChip(
                                    label: _shortTitle(row),
                                    selected:
                                        '${row['code'] ?? ''}' == _selected,
                                    accent: accent,
                                    ink: ink,
                                    card: card,
                                    border: border,
                                    onTap: () => setState(
                                      () =>
                                          _selected = '${row['code'] ?? ''}',
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 22),
                      Text(
                        '目标层说明',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                        decoration: BoxDecoration(
                          color: card,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: border),
                        ),
                        child: Column(
                          children: <Widget>[
                            Text(
                              '水平雷达图暂未对全体开放，达到灰度条件后再显示。本页只设定目标，不展示真实分数。',
                              style: TextStyle(
                                color: muted,
                                height: 1.45,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 18),
                            SizedBox(
                              height: 160,
                              child: Stack(
                                alignment: Alignment.center,
                                children: <Widget>[
                                  CustomPaint(
                                    size: const Size(160, 160),
                                    painter: _RadarPlaceholderPainter(
                                      color: border.withValues(alpha: 0.85),
                                    ),
                                  ),
                                  Icon(
                                    Icons.lock_rounded,
                                    color: ink.withValues(alpha: 0.9),
                                    size: 40,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '雷达预览 · 即将开放',
                              style: TextStyle(
                                color: muted,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(
                      children: <Widget>[
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            onPressed: _selected.isEmpty || _saving
                                ? null
                                : () => unawaited(_save(popAfter: true)),
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: AppDesignTokens.onAccent,
                              disabledBackgroundColor:
                                  accent.withValues(alpha: 0.35),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              _saving ? '保存中…' : '保存并返回配置',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: OutlinedButton(
                            onPressed: _later,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: accent,
                              side: BorderSide(color: accent, width: 1.4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              '稍后再说',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '选定数字人可在配置页另一项设置',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _GoalChip extends StatelessWidget {
  const _GoalChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.ink,
    required this.card,
    required this.border,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final Color ink;
  final Color card;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : border,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              if (selected)
                Positioned(
                  right: 4,
                  top: 4,
                  child: Icon(Icons.check_circle, size: 15, color: accent),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadarPlaceholderPainter extends CustomPainter {
  const _RadarPlaceholderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.width * 0.42;
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (int ring = 1; ring <= 3; ring++) {
      final Path path = Path();
      for (int i = 0; i < 5; i++) {
        final double angle = -math.pi / 2 + (i * 2 * math.pi / 5);
        final double rr = radius * ring / 3;
        final Offset point = Offset(
          center.dx + rr * math.cos(angle),
          center.dy + rr * math.sin(angle),
        );
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      path.close();
      canvas.drawPath(path, stroke);
    }
    for (int i = 0; i < 5; i++) {
      final double angle = -math.pi / 2 + (i * 2 * math.pi / 5);
      canvas.drawLine(
        center,
        Offset(
          center.dx + radius * math.cos(angle),
          center.dy + radius * math.sin(angle),
        ),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPlaceholderPainter oldDelegate) =>
      oldDelegate.color != color;
}

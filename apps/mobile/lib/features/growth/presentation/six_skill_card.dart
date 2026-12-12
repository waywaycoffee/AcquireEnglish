import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'growth_provider.dart';

const List<({String id, String label})> kSixSkillOrder =
    <({String id, String label})>[
      (id: 'vocab', label: '词汇'),
      (id: 'listening', label: '听力'),
      (id: 'reading', label: '阅读'),
      (id: 'speaking', label: '口语'),
      (id: 'writing', label: '写作'),
      (id: 'grammar', label: '语法'),
    ];

class SixSkillPoint {
  const SixSkillPoint({
    required this.id,
    required this.label,
    required this.score,
    required this.practiced,
    this.target,
  });

  final String id;
  final String label;

  /// 0–100. Unpracticed skills stay at 0 so a default 50 is not shown as skill.
  final double score;
  final bool practiced;
  final double? target;
}

double clampSixSkillScore(num? raw) {
  if (raw == null) return 0;
  final double value = raw.toDouble();
  if (value.isNaN) return 0;
  return value.clamp(0, 100).toDouble();
}

/// Cloud levels. A row with no samples is not drawn as a mid score.
List<SixSkillPoint> parseSixSkills(Map<String, dynamic> payload) {
  final Map<String, Map<String, dynamic>> byId =
      <String, Map<String, dynamic>>{};
  final Object? raw = payload['dimensions'];
  if (raw is List) {
    for (final Object? item in raw) {
      if (item is! Map) continue;
      final Map<String, dynamic> row = Map<String, dynamic>.from(item);
      final String id = '${row['dimension'] ?? ''}'.trim().toLowerCase();
      if (id.isEmpty) continue;
      byId[id] = row;
    }
  }
  return <SixSkillPoint>[
    for (final ({String id, String label}) skill in kSixSkillOrder)
      _pointFromRow(skill, byId[skill.id]),
  ];
}

SixSkillPoint _pointFromRow(
  ({String id, String label}) skill,
  Map<String, dynamic>? row,
) {
  if (row == null) {
    return SixSkillPoint(
      id: skill.id,
      label: skill.label,
      score: 0,
      practiced: false,
    );
  }
  final int samples = (row['sample_count'] as num?)?.toInt() ?? 0;
  final bool practiced = samples > 0;
  final Object? target = row['target'];
  return SixSkillPoint(
    id: skill.id,
    label: skill.label,
    score: practiced ? clampSixSkillScore(row['score'] as num?) : 0,
    practiced: practiced,
    target: target is num ? clampSixSkillScore(target) : null,
  );
}

/// Practice volume on this phone, not an exam score.
/// 400 words, 10 hours of video, 5 hours of reading, or 50 speaking
/// attempts each fill that bar.
List<SixSkillPoint> estimateSixSkills({
  required int vocabWords,
  required int listenMinutes,
  required int readMinutes,
  required int speakingCount,
}) {
  double fill(int amount, int full) =>
      clampSixSkillScore(full <= 0 ? 0 : amount * 100 / full);
  return <SixSkillPoint>[
    SixSkillPoint(
      id: 'vocab',
      label: '词汇',
      score: fill(vocabWords, 400),
      practiced: vocabWords > 0,
    ),
    SixSkillPoint(
      id: 'listening',
      label: '听力',
      score: fill(listenMinutes, 600),
      practiced: listenMinutes > 0,
    ),
    SixSkillPoint(
      id: 'reading',
      label: '阅读',
      score: fill(readMinutes, 300),
      practiced: readMinutes > 0,
    ),
    SixSkillPoint(
      id: 'speaking',
      label: '口语',
      score: fill(speakingCount, 50),
      practiced: speakingCount > 0,
    ),
    const SixSkillPoint(id: 'writing', label: '写作', score: 0, practiced: false),
    const SixSkillPoint(id: 'grammar', label: '语法', score: 0, practiced: false),
  ];
}

/// 成长可视化里的六维：优先云端评分，没有登录或拉不到时用本机练习量。
class SixSkillCard extends ConsumerStatefulWidget {
  const SixSkillCard({super.key});

  @override
  ConsumerState<SixSkillCard> createState() => _SixSkillCardState();
}

class _SixSkillCardState extends ConsumerState<SixSkillCard> {
  List<SixSkillPoint>? _remote;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final String token = ref.read(authSessionProvider).accessToken.trim();
    if (token.isEmpty) return;
    setState(() => _loading = true);
    try {
      final Map<String, dynamic> payload = await LearnLoopClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: token,
      ).levels();
      if (!mounted) return;
      setState(() {
        _remote = parseSixSkills(payload);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UserGrowth growth = ref.watch(userGrowthProvider);
    final bool remote = _remote != null;
    final List<SixSkillPoint> points =
        _remote ??
        estimateSixSkills(
          vocabWords: growth.activeVocabCount + growth.thoroughMasteredCount,
          listenMinutes: _minutes(growth, '视频'),
          readMinutes: _minutes(growth, '阅读'),
          speakingCount: growth.totalShadowingCount,
        );
    final String caption = remote
        ? '云端六维。还没练到的项先空着。'
        : _loading
        ? '正在读取云端六维，先按本机练习量显示。'
        : '按本机练习量估算，不是考试分。写作和语法要有云端记录才会计入。';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '六维',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            caption,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: SizedBox(
              width: 220,
              height: 220,
              child: CustomPaint(
                painter: _SixSkillRadarPainter(points: points),
              ),
            ),
          ),
          for (final SixSkillPoint point in points) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                SizedBox(
                  width: 36,
                  child: Text(
                    point.label,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: point.practiced ? point.score / 100 : 0,
                      minHeight: 8,
                      backgroundColor: AppDesignTokens.softGray,
                      color: AppDesignTokens.navAccent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 64,
                  child: Text(
                    point.practiced ? '${point.score.round()}' : '还没练到',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  int _minutes(UserGrowth growth, String label) {
    for (final GrowthModuleShare share in growth.moduleShares) {
      if (share.label == label) return share.minutes;
    }
    return 0;
  }
}

class _SixSkillRadarPainter extends CustomPainter {
  _SixSkillRadarPainter({required this.points});

  final List<SixSkillPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 28;
    final int count = points.length;
    if (count < 3) return;
    final Paint grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppDesignTokens.borderGray;
    final Paint fill = Paint()
      ..style = PaintingStyle.fill
      ..color = AppDesignTokens.navAccent.withValues(alpha: 0.28);
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = AppDesignTokens.navAccent;

    Offset at(int index, double scale) {
      final double angle = -math.pi / 2 + index * 2 * math.pi / count;
      return center +
          Offset(
            math.cos(angle) * radius * scale,
            math.sin(angle) * radius * scale,
          );
    }

    for (final double ring in <double>[0.35, 0.7, 1]) {
      final Path path = Path()..moveTo(at(0, ring).dx, at(0, ring).dy);
      for (int i = 1; i < count; i++) {
        path.lineTo(at(i, ring).dx, at(i, ring).dy);
      }
      path.close();
      canvas.drawPath(path, grid);
    }
    for (int i = 0; i < count; i++) {
      canvas.drawLine(center, at(i, 1), grid);
    }

    final Path shape = Path();
    for (int i = 0; i < count; i++) {
      final double scale = points[i].practiced ? points[i].score / 100 : 0;
      final Offset point = at(i, scale.clamp(0.0, 1.0));
      if (i == 0) {
        shape.moveTo(point.dx, point.dy);
      } else {
        shape.lineTo(point.dx, point.dy);
      }
    }
    shape.close();
    canvas.drawPath(shape, fill);
    canvas.drawPath(shape, stroke);

    final TextPainter labelPainter = TextPainter(
      textDirection: TextDirection.ltr,
    );
    for (int i = 0; i < count; i++) {
      labelPainter.text = TextSpan(
        text: points[i].label,
        style: TextStyle(
          color: AppDesignTokens.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      );
      labelPainter.layout();
      final Offset tip = at(i, 1.18);
      labelPainter.paint(
        canvas,
        tip - Offset(labelPainter.width / 2, labelPainter.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SixSkillRadarPainter oldDelegate) =>
      oldDelegate.points != points;
}

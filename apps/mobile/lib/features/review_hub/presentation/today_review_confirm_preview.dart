import 'package:flutter/material.dart';

import '../../player/presentation/widgets/study_shell_tokens.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Static twin of the full 今日复习 page for design confirmation.
class TodayReviewFullConfirmPreview extends StatelessWidget {
  const TodayReviewFullConfirmPreview({super.key});

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Brightness.dark;
    final StudyShellColors colors = Theme.of(context).brightness == Brightness.dark ? StudyShellColors.dark : StudyShellColors.light;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Row(
          children: <Widget>[
            Container(
              width: 48,
              color: colors.surface,
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 12),
                  Icon(Icons.home_rounded, color: colors.accent),
                  const SizedBox(height: 16),
                  Icon(Icons.auto_awesome_outlined, color: colors.textMuted),
                  const SizedBox(height: 16),
                  Icon(Icons.tune_outlined, color: colors.textMuted),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.arrow_back_ios_new_rounded, color: colors.textPrimary, size: 18),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: <InlineSpan>[
                                TextSpan(
                                  text: 'AE ',
                                  style: TextStyle(
                                    color: colors.accent,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                TextSpan(
                                  text: '今日复习',
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(width: 28),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                      children: <Widget>[
                        Text(
                          '把学过的，真正记住',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '今天优先巩固到期内容',
                          style: TextStyle(color: colors.textSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '59 条到期 · 约 12 分钟',
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () {},
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.accent,
                              foregroundColor: colors.accentOn,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              '开始今日复习 →',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '先回忆，再核对；评分立即保存',
                          style: TextStyle(color: colors.textSecondary, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: <Widget>[
                              for (final String label in <String>[
                                '单词 36',
                                '短语 12',
                                '句子 4',
                                '剧句 7',
                                '错题 5',
                              ])
                                Container(
                                  margin: const EdgeInsets.only(right: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: colors.border),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '场景掌握 近14天',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final (String, double, bool) row in <(String, double, bool)>[
                          ('Friends 咖啡店 · Unit 2', 0.82, false),
                          ('Street Interview · Unit 3', 0.5, false),
                          ('Daily Life · Unit 1', 0.62, true),
                        ]) ...<Widget>[
                          Row(
                            children: <Widget>[
                              Container(
                                width: 64,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: colors.accentSoft,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      row.$1,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: row.$2,
                                        minHeight: 6,
                                        color: colors.accent,
                                        backgroundColor: colors.surfaceRaised,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (row.$3) ...<Widget>[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.accent,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '待复习',
                                    style: TextStyle(
                                      color: colors.accentOn,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        Row(
                          children: <Widget>[
                            Text(
                              '近期看过',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            Icon(Icons.chevron_right, color: colors.accent),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 64,
                          child: Row(
                            children: <Widget>[
                              for (final Color tint in <Color>[
                                const Color(0xFF3D3428),
                                const Color(0xFF243044),
                                const Color(0xFF2E4634),
                              ])
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      color: tint,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '这些表达，今天再见',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final String line in <String>[
                          '1. Break a leg',
                          '2. Hit the books',
                          '3. Piece of cake',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              line,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          '坚持的痕迹',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            for (int i = 0; i < 7; i++)
                              Column(
                                children: <Widget>[
                                  Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: i < 3 ? colors.accent : Colors.transparent,
                                      border: Border.all(
                                        color: i < 3 ? colors.accent : colors.border,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    const <String>[
                                      'Mon',
                                      'Tue',
                                      'Wed',
                                      'Thu',
                                      'Fri',
                                      'Sat',
                                      'Sun',
                                    ][i],
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: colors.border),
                            ),
                            child: Text(
                              'Pro 试用剩余 9 天',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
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

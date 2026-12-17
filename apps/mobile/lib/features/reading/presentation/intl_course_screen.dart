import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/intl_course_catalog.dart';

/// One Cambridge course series: Power Up or Think.
class IntlCourseScreen extends StatelessWidget {
  const IntlCourseScreen({required this.seriesId, super.key});

  final String seriesId;

  @override
  Widget build(BuildContext context) {
    final IntlCourseSeries? series = intlCourseById(seriesId);
    if (series == null) {
      return Scaffold(
        backgroundColor: AppDesignTokens.softWhite,
        appBar: AppBar(
          leading: secondaryBackLeading(context),
          title: const Text('国际教材'),
          backgroundColor: AppDesignTokens.softWhite,
          foregroundColor: AppDesignTokens.textPrimary,
          elevation: 0,
        ),
        body: const Center(child: Text('没有这套教材')),
      );
    }
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: Text(series.title),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: <Widget>[
          Text(
            series.blurb,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '课文不进安装包。词表进社区词库后，可以按级别背。',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          for (final IntlCourseLevel level in series.levels) ...<Widget>[
            Material(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppDesignTokens.borderGray),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          level.code,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          level.cefr,
                          style: TextStyle(
                            color: AppDesignTokens.navAccent,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      level.detail,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

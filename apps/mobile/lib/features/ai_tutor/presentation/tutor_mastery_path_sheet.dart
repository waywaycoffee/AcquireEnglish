import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

Future<void> showTutorMasteryPathSheet({
  required BuildContext context,
  required Map<String, dynamic> path,
  String? syllabusBookId,
}) {
  final String title = '${path['title'] ?? '学习路径'}'.trim();
  final String summary = '${path['summary'] ?? ''}'.trim();
  final List<dynamic> stages =
      (path['stages'] as List<dynamic>?) ?? const <dynamic>[];

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title.isEmpty ? 'DeepTutor 掌握路径' : title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: Icon(
                      Icons.close_rounded,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
              ),
              if (summary.isNotEmpty) ...<Widget>[
                Text(
                  summary,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (stages.isEmpty)
                Text(
                  '路径解析较简略，可稍后重试或换一本词书。',
                  style: TextStyle(color: AppDesignTokens.textSecondary),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: stages.length.clamp(0, 8),
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (BuildContext context, int index) {
                      final Map<String, dynamic> stage =
                          Map<String, dynamic>.from(
                        stages[index] as Map,
                      );
                      final String name =
                          '${stage['name'] ?? '阶段 ${index + 1}'}';
                      final int days = (stage['days'] as num?)?.toInt() ?? 0;
                      final List<dynamic> words =
                          (stage['focus_words'] as List<dynamic>?) ??
                              const <dynamic>[];
                      final List<dynamic> tasks =
                          (stage['tasks'] as List<dynamic>?) ??
                              const <dynamic>[];
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppDesignTokens.softWhite,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppDesignTokens.borderGray),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              days > 0 ? '$name · ${days}天' : name,
                              style: TextStyle(
                                color: AppDesignTokens.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (words.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                words.take(8).map((Object? e) => '$e').join(' · '),
                                style: TextStyle(
                                  color: AppDesignTokens.navAccent,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                            if (tasks.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                tasks.take(4).map((Object? e) => '• $e').join('\n'),
                                style: TextStyle(
                                  color: AppDesignTokens.textSecondary,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),
              if (syllabusBookId != null && syllabusBookId.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    context.push(
                      '/words/syllabus/browse?book='
                      '${Uri.encodeComponent(syllabusBookId)}',
                    );
                  },
                  icon: Icon(
                    Icons.menu_book_outlined,
                    color: AppDesignTokens.navAccent,
                  ),
                  label: Text(
                    '打开词书继续练',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppDesignTokens.borderGray),
                    backgroundColor: AppDesignTokens.appWhite,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
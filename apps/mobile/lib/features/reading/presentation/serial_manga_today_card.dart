import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/domain/syllabus_book.dart';
import '../../words/presentation/syllabus_books_provider.dart';

/// Reading-home rail card → `/reading/serial-manga`.
class SerialMangaTodayCard extends ConsumerWidget {
  const SerialMangaTodayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SyllabusBook? book = ref.watch(syllabusBooksProvider).activeBook;
    final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;
    final String subtitle = !loggedIn
        ? '登录后按词书进度生成今日章节'
        : book == null
        ? '先选词书，再用固定新词编织连载漫剧'
        : '「${book.title}」· 点开生成/阅读今日章';

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/reading/serial-manga'),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
            boxShadow: AppDesignTokens.toyCardShadow,
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 52,
                height: 68,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      AppDesignTokens.navAccent.withValues(alpha: 0.85),
                      AppDesignTokens.navAccent.withValues(alpha: 0.45),
                    ],
                  ),
                ),
                child: Text(
                  '漫',
                  style: TextStyle(
                    color: AppDesignTokens.onAccent,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesignTokens.navAccent.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '今日',
                            style: TextStyle(
                              color: AppDesignTokens.navAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '词书连载漫剧',
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: AppDesignTokens.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

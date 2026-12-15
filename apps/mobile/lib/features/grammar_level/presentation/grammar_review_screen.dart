import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../grammar/presentation/grammar_theme.dart';
import '../data/grammar_level_api.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// Revisit the original level so corrections use the same server grading rules.
class GrammarReviewScreen extends ConsumerWidget {
  const GrammarReviewScreen({super.key});

  Future<void> _practice(
    BuildContext context,
    WidgetRef ref,
    String levelId,
  ) async {
    await context.push('/grammar/level/$levelId');
    if (context.mounted) {
      ref.invalidate(grammarReviewProvider);
      ref.invalidate(grammarPathProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Map<String, dynamic>>> review = ref.watch(grammarReviewProvider);
    return Scaffold(
      backgroundColor: GrammarTheme.bg,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: GrammarTheme.bg,
        foregroundColor: GrammarTheme.textPrimary,
        title: const Text('错题复习'),
      ),
      body: review.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                '暂时无法加载复习，请检查网络后重试',
                style: TextStyle(color: GrammarTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(grammarReviewProvider),
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
        data: (List<Map<String, dynamic>> items) {
          final Map<String, List<Map<String, dynamic>>> groups = <String, List<Map<String, dynamic>>>{};
          for (final Map<String, dynamic> item in items) {
            final String? id = item['level_id'] as String?;
            if (id != null && id.isNotEmpty) {
              groups.putIfAbsent(id, () => <Map<String, dynamic>>[]).add(item);
            }
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(grammarReviewProvider);
            await ref.read(grammarReviewProvider.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(18),
              children: <Widget>[
                Text(
                  groups.isEmpty ? '今天没有到期错题' : '今天复习 ${items.length} 道错题',
                  style: const TextStyle(
                    color: GrammarTheme.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  groups.isEmpty
                      ? '做错的题会按复习计划出现在这里。也可以回到路径重练已学关卡。'
                      : '回到原关卡巩固，答对的错题会移出复习池。每次最多展示 30 题。',
                  style: const TextStyle(
                    color: GrammarTheme.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                for (final MapEntry<String, List<Map<String, dynamic>>> entry in groups.entries)
                  Card(
                    color: GrammarTheme.card,
                    margin: const EdgeInsets.only(bottom: 14),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            (entry.value.first['point_title'] as String?) ??
                                '语法巩固',
                            style: const TextStyle(
                              color: GrammarTheme.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${entry.value.length} 道待复习错题',
                            style: const TextStyle(color: GrammarTheme.lime),
                          ),
                          for (final Map<String, dynamic> row in entry.value) ...<Widget>[
                            const SizedBox(height: 10),
                            Text(
                              (row['item'] as Map<String, dynamic>?)?['stem']
                                      as String? ??
                                  '回到关卡巩固这一题',
                              style: const TextStyle(
                                color: GrammarTheme.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          FilledButton(
                            style: GrammarTheme.primaryButton,
                            onPressed: () => _practice(context, ref, entry.key),
                            child: const Text('重练这一关'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (groups.isEmpty)
                  FilledButton(
                    style: GrammarTheme.primaryButton,
                    onPressed: () => context.go('/grammar'),
                    child: const Text('回到闯关路径'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

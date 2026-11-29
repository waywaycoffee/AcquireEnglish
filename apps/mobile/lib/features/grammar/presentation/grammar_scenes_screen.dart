import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/grammar_scene_bags_loader.dart';

/// `/grammar/scenes` — preset scene bags linking back to knowledge nodes.
class GrammarScenesScreen extends ConsumerWidget {
  const GrammarScenesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    final AsyncValue<GrammarSceneBagCatalog> async =
        ref.watch(grammarSceneBagsProvider);

    return PadScaffold(
      currentDestination: AppNavDestination.grammar,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      topBar: PadTopBar(
        title: '情景袋',
        description: '情景 → 反链知识点',
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: Icon(
            Icons.arrow_back_rounded,
            color: AppDesignTokens.textPrimary,
          ),
        ),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: Text(
            '情景袋暂不可用',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
        data: (GrammarSceneBagCatalog catalog) {
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            itemCount: catalog.bags.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (BuildContext context, int i) {
              final GrammarSceneBag bag = catalog.bags[i];
              return Material(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    if (bag.nodeIds.isEmpty) return;
                    context.push(
                      '/grammar/topic/${Uri.encodeComponent(bag.nodeIds.first)}',
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppDesignTokens.borderGray),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          bag.titleZh,
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bag.blurb,
                          style: TextStyle(
                            color: AppDesignTokens.textSecondary,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final String id in bag.nodeIds)
                              ActionChip(
                                label: Text(
                                  id.replaceFirst('grammar-', ''),
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onPressed: () => context.push(
                                  '/grammar/topic/${Uri.encodeComponent(id)}',
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

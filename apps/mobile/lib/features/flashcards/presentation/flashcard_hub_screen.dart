import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../vocab/presentation/vocab_theme.dart';
import '../data/flashcards_client.dart';
import '../domain/flashcard_models.dart';
import '../flashcards_providers.dart';
import 'flashcard_library_tab.dart';

/// `/words/flashcards` — 单词闪卡：挑词成卡 + 闪卡库。
class FlashcardHubScreen extends ConsumerStatefulWidget {
  const FlashcardHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<FlashcardHubScreen> createState() => _FlashcardHubScreenState();
}

class _FlashcardHubScreenState extends ConsumerState<FlashcardHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 1),
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _openLibrary() {
    _tabs.animateTo(1);
    ref.invalidate(flashcardLibraryProvider);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VocabTheme.bg,
      appBar: AppBar(
        backgroundColor: VocabTheme.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: VocabTheme.textPrimary,
        title: const Text(
          '单词闪卡',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '闪卡库',
            onPressed: _openLibrary,
            icon: const Icon(Icons.collections_bookmark_outlined),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: VocabTheme.accent,
          unselectedLabelColor: VocabTheme.textSecondary,
          indicatorColor: VocabTheme.accent,
          labelStyle: const TextStyle(fontWeight: FontWeight.w800),
          tabs: const <Widget>[
            Tab(text: '挑词成卡'),
            Tab(text: '闪卡库'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: <Widget>[
          _PickTab(onCreated: _openLibrary),
          const FlashcardLibraryTab(),
        ],
      ),
    );
  }
}

class _PickTab extends ConsumerStatefulWidget {
  const _PickTab({required this.onCreated});

  final VoidCallback onCreated;

  @override
  ConsumerState<_PickTab> createState() => _PickTabState();
}

class _PickTabState extends ConsumerState<_PickTab> {
  final Set<int> _picked = <int>{};
  bool _creating = false;

  void _toggle(int id) {
    setState(() {
      if (_picked.contains(id)) {
        _picked.remove(id);
      } else if (_picked.length < 5) {
        _picked.add(id);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('一张卡最多 5 个词，先取消一个')));
      }
    });
  }

  Future<void> _create() async {
    if (_creating || _picked.length < 3) return;
    setState(() => _creating = true);
    final FlashcardsClient client = ref.read(flashcardsClientProvider);
    try {
      final ({FlashcardCard card, FlashcardQuota quota}) result = await client
          .createCard(_picked.toList());
      if (!mounted) return;
      _picked.clear();
      ref
        ..invalidate(flashcardQuotaProvider)
        ..invalidate(flashcardLibraryProvider);
      unawaited(ref.read(flashcardPoolProvider.notifier).refresh());
      setState(() => _creating = false);
      widget.onCreated();
      unawaited(context.push('/words/flashcards/${result.card.id}'));
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(flashcardErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final FlashcardPoolState pool = ref.watch(flashcardPoolProvider);
    final AsyncValue<FlashcardQuota> quota = ref.watch(flashcardQuotaProvider);
    final int count = _picked.length;

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _QuotaBanner(quota: quota),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Text(
                    '选 3–5 个今天想加深理解的词',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: VocabTheme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '已选 $count / 5',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: count >= 3 ? VocabTheme.accent : VocabTheme.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '收藏池共 ${pool.count} 个词 · 各模块都能「收进闪卡」，在这里统一成卡',
                style: TextStyle(fontSize: 12, color: VocabTheme.textSecondary),
              ),
            ],
          ),
        ),
        Expanded(
          child: pool.loading && pool.words.isEmpty
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
              : pool.words.isEmpty
              ? _EmptyPool(error: pool.error)
              : RefreshIndicator(
                  onRefresh: () => ref.read(flashcardPoolProvider.notifier).refresh(),
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 240,
                          mainAxisExtent: 128,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: pool.words.length,
                    itemBuilder: (BuildContext context, int index) {
                      final PoolWord word = pool.words[index];
                      final int order = _picked.toList().indexOf(word.id);
                      return _PoolChip(
                        word: word,
                        order: order >= 0 ? order + 1 : 0,
                        onTap: () => _toggle(word.id),
                        onRemove: () =>
                            ref.read(flashcardPoolProvider.notifier).remove(word.id),
                      );
                    },
                  ),
                ),
        ),
        _CreateBar(
          count: count,
          busy: _creating,
          onPressed: count >= 3 && !_creating ? _create : null,
        ),
      ],
    );
  }
}

class _QuotaBanner extends StatelessWidget {
  const _QuotaBanner({required this.quota});

  final AsyncValue<FlashcardQuota> quota;

  @override
  Widget build(BuildContext context) {
    final FlashcardQuota? q = quota.asData?.value;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: VocabTheme.accentSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.style_outlined, size: 18, color: VocabTheme.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              q == null
                  ? '正在获取额度…'
                  : '${q.summary} · 插画生成后会自动补到卡面',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: VocabTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PoolChip extends StatelessWidget {
  const _PoolChip({
    required this.word,
    required this.order,
    required this.onTap,
    required this.onRemove,
  });

  final PoolWord word;
  final int order;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final bool picked = order > 0;
    return Material(
      color: picked ? VocabTheme.accentSoft : VocabTheme.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onRemove,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: picked ? VocabTheme.accent : VocabTheme.border,
              width: picked ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      word.lemma,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: VocabTheme.textPrimary,
                      ),
                    ),
                  ),
                  if (picked)
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: VocabTheme.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$order',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: VocabTheme.onAccent,
                        ),
                      ),
                    ),
                ],
              ),
              if (word.ipa.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  word.ipa.startsWith('/') ? word.ipa : '/${word.ipa}/',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: VocabTheme.textMuted),
                ),
              ],
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  word.gloss.isEmpty ? '（未附释义）' : word.gloss,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: VocabTheme.textSecondary,
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  Text(
                    '${word.moduleLabel} · ${word.dayKey}',
                    style: TextStyle(fontSize: 10.5, color: VocabTheme.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyPool extends StatelessWidget {
  const _EmptyPool({this.error = ''});

  final String error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.auto_stories_outlined, size: 40, color: VocabTheme.textMuted),
            const SizedBox(height: 12),
            Text(
              error.isEmpty ? '收藏池还是空的' : error,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: VocabTheme.textSecondary,
              ),
            ),
            if (error.isEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                '在单词卡右上角点「收进闪卡」，一天内同一词只收一次',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: VocabTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CreateBar extends StatelessWidget {
  const _CreateBar({
    required this.count,
    required this.busy,
    required this.onPressed,
  });

  final int count;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        10 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: VocabTheme.card,
        border: Border(top: BorderSide(color: VocabTheme.border)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          key: const Key('flashcard-create'),
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.brandGreenDark,
            foregroundColor: AppDesignTokens.onAccent,
            disabledBackgroundColor: VocabTheme.border,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: busy
              ? const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(width: 10),
                    Text('正在编故事… 约 10–30 秒'),
                  ],
                )
              : Text(
                  count < 3 ? '再选 ${3 - count} 个词' : '用这 $count 个词生成闪卡',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
        ),
      ),
    );
  }
}

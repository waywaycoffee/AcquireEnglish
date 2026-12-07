import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../vocab/presentation/vocab_theme.dart';
import '../data/flashcards_client.dart';
import '../domain/flashcard_models.dart';
import '../flashcards_providers.dart';
import 'flashcard_library_tab.dart';
import 'flashcard_open_pack_overlay.dart';

/// `/words/flashcards` — 单词闪卡：抽卡 + 卡册。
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
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // 切到卡册就重取：卡片可能在抽卡后新增、插画可能刚生成完、也可能刚提交过翻译，
    // 光靠一次 invalidate 会在 TabBarView 预热时被旧快照盖住。
    _tabs.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    if (_tabs.index == 1) ref.invalidate(flashcardLibraryProvider);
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
            tooltip: '卡册',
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
            Tab(text: '抽卡'),
            Tab(text: '卡册'),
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
      } else if (_picked.length < 10) {
        _picked.add(id);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('一张卡最多 10 个词，先取消一个')));
      }
    });
  }

  Future<void> _create() async {
    if (_creating || _picked.length < 5) return;
    setState(() => _creating = true);
    final FlashcardPoolState pool = ref.read(flashcardPoolProvider);
    final List<String> lemmas = <String>[
      for (final PoolWord w in pool.words)
        if (_picked.contains(w.id)) w.lemma,
    ];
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
      await playFlashcardOpenPack(
        context: context,
        lemmas: lemmas.isEmpty
            ? result.card.words.map((FlashcardWord w) => w.lemma).toList()
            : lemmas,
        rarity: result.card.rarity,
      );
      if (!mounted) return;
      widget.onCreated();
      unawaited(context.push('/words/flashcards/${result.card.id}'));
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      if (isFlashcardQuotaExhausted(error)) {
        unawaited(_showQuotaExhaustedSheet(context));
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(flashcardErrorMessage(error))));
    }
  }

  Future<void> _showQuotaExhaustedSheet(BuildContext context) async {
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppDesignTokens.appWhite,
      builder: (BuildContext sheetContext) {
        final TextStyle? titleStyle = Theme.of(sheetContext)
            .textTheme
            .titleLarge
            ?.copyWith(color: AppDesignTokens.textPrimary);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('闪卡额度已用完', style: titleStyle),
                const SizedBox(height: 8),
                Text(
                  '免费体验 3 张已用完。继续抽卡：¥0.8/张 · 包月 ¥9/30 张 · 加量包 10 张 ¥7 / 30 张 ¥18（180 天有效）。',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
                  ),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    context.push(SGRoute.membership.route);
                  },
                  child: const Text('去会员中心看看'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('稍后再说'),
                ),
              ],
            ),
          ),
        );
      },
    );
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
              const _PackHero(),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Text(
                    '选 5–10 个今天想加深理解的词',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: VocabTheme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '已选 $count / 10',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: count >= 5 ? VocabTheme.accent : VocabTheme.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '词袋共 ${pool.count} 个词 · 各模块「收进词袋」，在这里抽成场景卡',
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

class _PackHero extends StatelessWidget {
  const _PackHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0xFF12141A),
            VocabTheme.card,
            const Color(0xFF2A2E38),
          ],
        ),
        border: Border.all(
          color: AppDesignTokens.navAccent.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 52,
            height: 68,
            decoration: BoxDecoration(
              color: const Color(0xFF0E1014),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppDesignTokens.navAccent.withValues(alpha: 0.5),
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.style,
              color: AppDesignTokens.navAccent,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '今日词袋',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: VocabTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '选 5–10 词 · 一次开出 1 张场景故事卡',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: VocabTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuotaBanner extends StatelessWidget {
  const _QuotaBanner({required this.quota});

  final AsyncValue<FlashcardQuota> quota;

  @override
  Widget build(BuildContext context) {
    final FlashcardQuota? q = quota.asData?.value;
    final String line = q == null
        ? '正在获取额度…'
        : q.packLeft > 0
        ? '还可抽 ${q.left} 张 · 加量包 ${q.packLeft} 张 · 插画生成后会自动补到卡面'
        : '还可抽 ${q.left} 张 · 插画生成后会自动补到卡面';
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
              line,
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
              error.isEmpty ? '词袋还是空的' : error,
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
                '在单词卡右上角点「收进词袋」，一天内同一词只收一次',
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
                        color: AppDesignTokens.onAccent,
                      ),
                    ),
                    SizedBox(width: 10),
                    Text('开包中… 正在编故事'),
                  ],
                )
              : Text(
                  count < 5 ? '再选 ${5 - count} 个词' : '用这 $count 个词开包',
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

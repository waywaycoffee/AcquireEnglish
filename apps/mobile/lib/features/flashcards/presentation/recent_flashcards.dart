import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../words/presentation/widgets/atlas/atlas_media_index.dart';
import '../domain/flashcard_models.dart';
import '../flashcards_providers.dart';

/// The album is already sorted by creation time. A saved pool word is not a
/// card yet, so give it a separate destination, never a fake study detail.
class RecentFlashcards extends ConsumerWidget {
  const RecentFlashcards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ArcadePalette colors = context.arcade;
    final bool loggedIn = ref.watch(
      authSessionProvider.select((AuthSessionState state) => state.isLoggedIn),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.style_rounded, size: 21, color: colors.mint),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '最近闪卡',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: colors.snow,
                ),
              ),
            ),
            if (loggedIn)
              TextButton(
                key: const Key('recent-flashcards-album'),
                onPressed: () => context.push('/words/flashcards?tab=1'),
                style: TextButton.styleFrom(
                  foregroundColor: colors.mint,
                  padding: EdgeInsets.zero,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('全部卡册', style: TextStyle(fontWeight: FontWeight.w700)),
                    Icon(Icons.chevron_right_rounded, size: 19),
                  ],
                ),
              )
            else
              const SizedBox(height: 48),
          ],
        ),
        if (!loggedIn)
          _ShelfLink(
            label: '登录后查看收藏的闪卡',
            action: '登录',
            onTap: () => context.push('/login'),
          )
        else
          ref
              .watch(flashcardLibraryProvider)
              .when(
                // Do not show the previous user's illustrations during a reload.
                skipLoadingOnReload: false,
                loading: () => const SizedBox(
                  height: 138,
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                error: (Object error, StackTrace stack) => _ShelfLink(
                  label: '闪卡暂时没加载出来',
                  action: '重试',
                  onTap: () => ref.invalidate(flashcardLibraryProvider),
                ),
                data: (List<FlashcardCard> cards) {
                  final List<FlashcardCard> recent = cards
                      .where((FlashcardCard c) => c.id.isNotEmpty)
                      .take(6)
                      .toList(growable: false);
                  if (recent.isEmpty) return const _WordBag(firstCard: true);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _Shelf(
                        key: ValueKey<String>(recent.first.id),
                        cards: recent,
                      ),
                      const SizedBox(height: 8),
                      const _WordBag(firstCard: false),
                    ],
                  );
                },
              ),
      ],
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({super.key, required this.cards});
  final List<FlashcardCard> cards;

  @override
  Widget build(BuildContext context) {
    final TextScaler scale = MediaQuery.textScalerOf(context);
    final double height = 101 + scale.scale(16) * 1.25 + scale.scale(12) * 1.4;
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          const double gap = 10;
          final double minWidth = (scale.scale(16) * 6.2).clamp(105, 180);
          final int fit = ((box.maxWidth + gap) / (minWidth + gap))
              .floor()
              .clamp(1, 6);
          final int count = cards.length.clamp(1, fit);
          final double slot = (box.maxWidth + gap) / count;
          final double width =
              slot - gap - (cards.length > fit ? 18 / count : 0);
          return ListView.separated(
            scrollDirection: Axis.horizontal,
            primary: false,
            itemCount: cards.length,
            separatorBuilder: (_, _) => const SizedBox(width: gap),
            itemBuilder: (BuildContext context, int index) {
              final FlashcardCard card = cards[index];
              return SizedBox(
                width: width,
                child: _Preview(
                  key: ValueKey<String>('recent-flashcard-${card.id}'),
                  card: card,
                  index: index,
                  single: cards.length == 1,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    super.key,
    required this.card,
    required this.index,
    required this.single,
  });
  final bool single;
  final FlashcardCard card;
  final int index;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette colors = context.arcade;
    final List<String> words = card.words
        .map((FlashcardWord word) => word.lemma.trim())
        .where((String word) => word.isNotEmpty)
        .toList(growable: false);
    final String title = words.isEmpty
        ? '场景闪卡'
        : single
        ? words.join(' · ')
        : words.first;
    final String status = !card.translated
        ? '待翻译'
        : card.bestScore > 0
        ? '最好 ${card.bestScore} 分'
        : '已翻译';
    final String label = <String>[...words, status].join('，');
    final Color tone = card.translated
        ? colors.mint
        : colors.dark
        ? const Color(0xffffc77e)
        : const Color(0xff955000);
    return Semantics(
      label: label,
      button: true,
      child: Material(
        color: colors.panel,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () =>
              context.push('/words/flashcards/${Uri.encodeComponent(card.id)}'),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      _Cover(
                        card: card,
                        lemma: words.firstOrNull ?? '',
                        index: index,
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        left: 6,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xcd152237),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              child: Text(
                                '${card.rarity == "N" ? "" : "${card.rarity} · "}${words.length}词',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.snow,
                          fontSize: 16,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tone,
                          fontSize: 12,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.card, required this.lemma, required this.index});
  final FlashcardCard card;
  final String lemma;
  final int index;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.arcade.dark;
    final (int, int) palette = const <(int, int)>[
      (0xffd8f2e9, 0xff205d50),
      (0xffffebcf, 0xff844522),
      (0xffe6e2fe, 0xff514096),
    ][index % 3];
    final Widget fallback = ColoredBox(
      color: Color(dark ? palette.$2 : palette.$1),
      child: Center(
        child: Transform.rotate(
          angle: -.1,
          child: Text(
            lemma.isEmpty ? 'Aa' : lemma.characters.first.toUpperCase(),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w900,
              color: Color(dark ? palette.$1 : palette.$2),
            ),
          ),
        ),
      ),
    );
    // Use an existing illustration only. Opening the study hub must never
    // create a card or request generation of a new image.
    final String url = card.imageUrl.isNotEmpty
        ? card.imageUrl
        : atlasPublicImageUrlForLemma(lemma);
    if (url.isEmpty) return fallback;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) => Image.network(
        url,
        cacheWidth: (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(1, 600),
        fit: BoxFit.cover,
        frameBuilder: (_, Widget child, int? frame, bool sync) =>
            frame == null ? fallback : child,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class _WordBag extends ConsumerWidget {
  const _WordBag({required this.firstCard});
  final bool firstCard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FlashcardPoolState pool = ref.watch(flashcardPoolProvider);
    final String names = pool.words
        .take(3)
        .map((PoolWord w) => w.lemma)
        .join(' · ');
    return _ShelfLink(
      key: const Key('recent-flashcards-bag'),
      label: names.isNotEmpty
          ? '词袋 · $names'
          : firstCard
          ? '收集 3 个单词，做第一张闪卡'
          : '从词袋选词制卡',
      action: pool.count >= 3 ? '去抽卡' : '查看词袋',
      onTap: () => context.push('/words/flashcards'),
    );
  }
}

class _ShelfLink extends StatelessWidget {
  const _ShelfLink({
    super.key,
    required this.label,
    required this.action,
    required this.onTap,
  });
  final String label;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ArcadePalette colors = context.arcade;
    return Material(
      borderRadius: BorderRadius.circular(14),
      color: colors.panel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: <Widget>[
              Icon(Icons.bookmarks_rounded, size: 18, color: colors.mint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: colors.snow,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                action,
                style: TextStyle(
                  color: colors.mint,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.mint, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

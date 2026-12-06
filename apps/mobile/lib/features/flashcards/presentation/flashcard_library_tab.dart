import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../vocab/presentation/vocab_theme.dart';
import '../domain/flashcard_models.dart';
import '../flashcards_providers.dart';
import 'flashcard_rarity_badge.dart';

/// 卡册：按日期倒序归档，点开进入翻卡复习。
class FlashcardLibraryTab extends ConsumerWidget {
  const FlashcardLibraryTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<FlashcardCard>> cards = ref.watch(
      flashcardLibraryProvider,
    );
    return cards.when(
      loading: () => const Center(
        child: CircularProgressIndicator(strokeWidth: 2.4),
      ),
      error: (Object error, StackTrace _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '$error',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: VocabTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(flashcardLibraryProvider),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      data: (List<FlashcardCard> items) {
        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                '还没有场景卡。\n先在「抽卡」里从词袋选满 3 个词开包。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.6,
                  color: VocabTheme.textSecondary,
                ),
              ),
            ),
          );
        }
        final int pending = items
            .where((FlashcardCard card) => !card.translated)
            .length;
        final int learned = items.length - pending;
        final Map<String, List<FlashcardCard>> byDay =
            <String, List<FlashcardCard>>{};
        for (final FlashcardCard card in items) {
          final String key = card.dayKey.isEmpty ? '未知日期' : card.dayKey;
          byDay.putIfAbsent(key, () => <FlashcardCard>[]).add(card);
        }
        final List<String> days = byDay.keys.toList()
          ..sort((String a, String b) => b.compareTo(a));
        final int headerCount = 1 + (pending > 0 ? 1 : 0);
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(flashcardLibraryProvider),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            itemCount: days.length + headerCount,
            itemBuilder: (BuildContext context, int index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '已收集 ${items.length} · 已学习 $learned',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: VocabTheme.textPrimary,
                    ),
                  ),
                );
              }
              if (pending > 0 && index == 1) {
                return _PendingBanner(count: pending);
              }
              final String day = days[index - headerCount];
              final List<FlashcardCard> group = byDay[day]!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 10),
                    child: Row(
                      children: <Widget>[
                        Text(
                          _dayLabel(day),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: VocabTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${group.length} 张',
                          style: TextStyle(
                            fontSize: 12,
                            color: VocabTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...group.map(
                    (FlashcardCard card) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _LibraryRow(
                        card: card,
                        onTap: () => context.push('/words/flashcards/${card.id}'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              );
            },
          ),
        );
      },
    );
  }

  static String _dayLabel(String day) {
    final DateTime? date = DateTime.tryParse(day);
    if (date == null) return day;
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime target = DateTime(date.year, date.month, date.day);
    final int diff = today.difference(target).inDays;
    final String md = DateFormat('M月d日').format(date);
    if (diff == 0) return '今天 · $md';
    if (diff == 1) return '昨天 · $md';
    return md;
  }
}

class _PendingBanner extends StatelessWidget {
  const _PendingBanner({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: VocabTheme.accentSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        '还有 $count 张没写英文。翻到背面，用故事里的词译一遍。',
        style: TextStyle(
          fontSize: 13,
          height: 1.4,
          fontWeight: FontWeight.w800,
          color: VocabTheme.textPrimary,
        ),
      ),
    );
  }
}

class _LibraryRow extends StatelessWidget {
  const _LibraryRow({required this.card, required this.onTap});

  final FlashcardCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: VocabTheme.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: VocabTheme.border),
          ),
          child: Row(
            children: <Widget>[
              _Thumb(url: card.imageUrl, words: card.words.length),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      card.words.map((FlashcardWord w) => w.lemma).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: VocabTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      card.storyZh,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: VocabTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        FlashcardRarityBadge(
                          rarity: card.rarity,
                          compact: true,
                        ),
                        const SizedBox(width: 6),
                        if (!card.translated)
                          _Tag(label: '待翻译', tone: VocabTheme.accent)
                        else if (card.bestScore > 0)
                          _Tag(
                            label: '最好 ${card.bestScore} 分',
                            tone: VocabTheme.accent,
                          )
                        else
                          _Tag(label: '已翻译', tone: VocabTheme.mastered),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: VocabTheme.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.words});

  final String url;
  final int words;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 64,
        height: 80,
        child: url.isEmpty
            ? Container(
                color: VocabTheme.accentSoft,
                alignment: Alignment.center,
                child: Text(
                  '$words 词',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: VocabTheme.accent,
                  ),
                ),
              )
            : Image.network(
                url,
                fit: BoxFit.cover,
                loadingBuilder: (
                  BuildContext context,
                  Widget child,
                  ImageChunkEvent? progress,
                ) {
                  if (progress == null) return child;
                  return _ThumbPlaceholder(words: words);
                },
                errorBuilder: (_, _, _) => _ThumbPlaceholder(words: words),
              ),
      ),
    );
  }
}

class _ThumbPlaceholder extends StatelessWidget {
  const _ThumbPlaceholder({required this.words});

  final int words;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: VocabTheme.accentSoft,
      alignment: Alignment.center,
      child: Text(
        '$words 词',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w900,
          color: VocabTheme.accent,
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.tone});

  final String label;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: tone,
        ),
      ),
    );
  }
}

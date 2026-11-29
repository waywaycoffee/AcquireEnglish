import 'package:flutter/material.dart';

import '../vocab_book_picker_model.dart';
import '../word_book_cover.dart';
import '../word_book_library_theme.dart';

/// Hero: 正在背 (or goal prompt when nothing is active).
class GoalHero extends StatelessWidget {
  const GoalHero({
    super.key,
    required this.theme,
    required this.active,
    required this.goalLabel,
    required this.selectForStudy,
    required this.onContinue,
    this.activeCoverUrl = '',
  });

  final WordBookLibraryTheme theme;
  final VocabPickerEntry? active;
  final String goalLabel;
  final bool selectForStudy;
  final String activeCoverUrl;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final VocabPickerEntry? book = active;
    final Color top = theme.accent;
    final Color bottom = Color.lerp(theme.accent, Colors.black, 0.28)!;
    final String eyebrow = book == null
        ? (goalLabel.isEmpty ? '还没选词书' : '你的目标 · $goalLabel')
        : '你的目标 · ${goalLabel.isNotEmpty ? goalLabel : book.category.label}';
    final String title = book?.title ?? '选一本，今天就开始';
    final String sub = book == null
        ? '从下方书架挑一本，点封面即可开始'
        : '已学 ${(book.progress * 100).round()}% · '
              '${formatVocabPickerCount(book.learned)} / '
              '${formatVocabPickerCount(book.wordCount)} ${book.unitLabel}';
    final String cta = selectForStudy ? (book == null ? '' : '选这本') : '继续背词';
    return Container(
      key: const ValueKey<String>('vocab-picker-hero'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[top, bottom],
        ),
      ),
      child: Row(
        children: <Widget>[
          if (book != null)
            WordBookCover(
              title: book.title,
              badge: book.badge,
              coverUrl: book.coverUrl.isNotEmpty
                  ? book.coverUrl
                  : activeCoverUrl,
              width: 62,
              height: 86,
            )
          else
            Container(
              width: 62,
              height: 86,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Icon(
                Icons.menu_book_rounded,
                color: Colors.white,
                size: 30,
              ),
            ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  eyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'serif',
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                  ),
                ),
                if (book != null && cta.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  FilledButton(
                    key: const ValueKey<String>('vocab-picker-hero-cta'),
                    onPressed: onContinue,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: bottom,
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: Text(cta),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal category pills: 为你推荐 + shelf categories (scheme C).
class GoalPills extends StatelessWidget {
  const GoalPills({
    super.key,
    required this.theme,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final WordBookLibraryTheme theme;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        key: const ValueKey<String>('vocab-picker-pills'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int i) {
          final bool on = i == selected;
          return GestureDetector(
            key: ValueKey<String>('vocab-pill-$i'),
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelect(i),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: on ? theme.accent : theme.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: on
                      ? theme.accent
                      : theme.subtitle.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                labels[i],
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                  color: on ? theme.onAccent : theme.title,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One horizontal shelf (title + 「全部 N 本」 + covers).
class GoalShelf extends StatelessWidget {
  const GoalShelf({
    super.key,
    required this.theme,
    required this.group,
    required this.expanded,
    required this.onToggleExpand,
    required this.onTap,
    required this.onLongPress,
    this.totalCount,
    this.onSeeAll,
  });

  /// 「全部 N 本」 count when [group] is a truncated preview.
  final int? totalCount;

  /// Overrides expand/collapse (e.g. jump to the category pill).
  final VoidCallback? onSeeAll;

  final WordBookLibraryTheme theme;
  final VocabPickerGroup group;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final ValueChanged<VocabPickerEntry> onTap;
  final ValueChanged<VocabPickerEntry> onLongPress;

  @override
  Widget build(BuildContext context) {
    final int n = group.entries.length;
    final int total = totalCount ?? n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  group.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: theme.title,
                  ),
                ),
              ),
              if (onSeeAll != null ? total > 0 : n > 2)
                InkWell(
                  key: ValueKey<String>('vocab-shelf-all-${group.title}'),
                  onTap: onSeeAll ?? onToggleExpand,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      expanded && onSeeAll == null ? '收起' : '全部 $total 本 ›',
                      style: TextStyle(fontSize: 12, color: theme.subtitle),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Wrap(
              spacing: 12,
              runSpacing: 14,
              children: <Widget>[
                for (final VocabPickerEntry e in group.entries)
                  GoalCard(
                    theme: theme,
                    entry: e,
                    onTap: () => onTap(e),
                    onLongPress: () => onLongPress(e),
                  ),
              ],
            ),
          )
        else
          SizedBox(
            height: GoalCard.height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: n,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (BuildContext context, int i) {
                final VocabPickerEntry e = group.entries[i];
                return GoalCard(
                  theme: theme,
                  entry: e,
                  onTap: () => onTap(e),
                  onLongPress: () => onLongPress(e),
                );
              },
            ),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Cover + status badge (✓ / ↓ / spinner) + progress bar + title + count.
class GoalCard extends StatelessWidget {
  const GoalCard({
    super.key,
    required this.theme,
    required this.entry,
    required this.onTap,
    this.onLongPress,
  });

  static const double coverWidth = 104;
  static const double coverHeight = 138;
  static const double height = 206;

  final WordBookLibraryTheme theme;
  final VocabPickerEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final VocabPickerEntry e = entry;
    return SizedBox(
      width: coverWidth,
      child: GestureDetector(
        key: ValueKey<String>('vocab-card-${e.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: e.busy ? null : onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: coverWidth,
              height: coverHeight,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  WordBookCover(
                    title: e.title,
                    badge: e.badge,
                    coverUrl: e.coverUrl,
                    width: coverWidth,
                    height: coverHeight,
                    selected: false,
                  ),
                  if (e.started && !e.isFolder)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(3),
                        ),
                        child: LinearProgressIndicator(
                          key: ValueKey<String>('vocab-progress-${e.id}'),
                          value: e.progress,
                          minHeight: 4,
                          backgroundColor: Colors.black.withValues(alpha: 0.35),
                          color: theme.success,
                        ),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    bottom: e.started && !e.isFolder ? 10 : 6,
                    child: _StatusBadge(theme: theme, entry: e),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              e.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: theme.title,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              e.countLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: theme.subtitle),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.theme, required this.entry});

  final WordBookLibraryTheme theme;
  final VocabPickerEntry entry;

  @override
  Widget build(BuildContext context) {
    final VocabPickerEntry e = entry;
    final Widget child;
    final Color bg;
    if (e.busy) {
      bg = Colors.black.withValues(alpha: 0.6);
      child = const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
      );
    } else if (e.isFolder) {
      bg = Colors.black.withValues(alpha: 0.55);
      child = const Icon(
        Icons.chevron_right_rounded,
        size: 18,
        color: Colors.white,
      );
    } else if (e.active) {
      bg = theme.success;
      child = Icon(Icons.check_rounded, size: 18, color: theme.onAccent);
    } else if (e.downloaded) {
      bg = Colors.black.withValues(alpha: 0.55);
      child = Icon(Icons.check_rounded, size: 16, color: theme.success);
    } else {
      bg = Colors.black.withValues(alpha: 0.6);
      child = const Icon(
        Icons.arrow_downward_rounded,
        size: 16,
        color: Colors.white,
      );
    }
    return Container(
      key: ValueKey<String>('vocab-badge-${e.id}'),
      width: 28,
      height: 28,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: child,
    );
  }
}

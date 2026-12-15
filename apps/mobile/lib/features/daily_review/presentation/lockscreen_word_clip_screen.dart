import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import '../../words/presentation/widgets/atlas/atlas_media_index.dart';
import '../../words/presentation/word_clip_launch.dart';
import '../domain/daily_review.dart';
import 'daily_review_provider.dart';
import 'widgets/new_word_fsrs_bar.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// 锁屏背单词 (design `06_lockscreen_clip`): short clip + FSRS grade.
///
/// Hook screen: hosted from word-guard / review surfaces today. A native
/// Android lock-screen Activity / notification can open the same route later
/// (`/lockscreen-word-clip`) without changing the in-app 认 flow. Clips and
/// audio stay on OSS / API — nothing is bundled in the APK.
class LockscreenWordClipScreen extends ConsumerStatefulWidget {
  const LockscreenWordClipScreen({super.key});

  @override
  ConsumerState<LockscreenWordClipScreen> createState() =>
      _LockscreenWordClipScreenState();
}

class _LockscreenWordClipScreenState
    extends ConsumerState<LockscreenWordClipScreen> {
  List<ReviewSource> _queue = const <ReviewSource>[];
  int _at = 0;
  int _rated = 0;
  bool _busy = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadQueue();
    });
  }

  void _loadQueue() {
    final DateTime now = ref.read(reviewClockProvider)();
    final Map<String, ReviewRecord> records =
        ref.read(dailyReviewProvider).records;
    final List<ReviewSource> due = <ReviewSource>[
      for (final ReviewSource s in ref.read(reviewSourcesProvider))
        if (s.kind == ReviewKind.word &&
            records[s.key] != null &&
            !records[s.key]!.isNew &&
            !records[s.key]!.card.due.toLocal().isAfter(now))
          s,
    ];
    setState(() {
      _queue = due.take(20).toList(growable: false);
      _at = 0;
      _ready = true;
    });
  }

  Future<void> _rate(fsrs.Rating rating) async {
    if (_busy || _at >= _queue.length) return;
    final ReviewSource source = _queue[_at];
    final ReviewRecord? record =
        ref.read(dailyReviewProvider).records[source.key];
    if (record == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(dailyReviewProvider.notifier).grade(
            source.key,
            rating,
            expectedReviews: record.reviews,
          );
      _rated += 1;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      _at += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool done = _ready && _at >= _queue.length;
    final ReviewSource? source =
        _ready && !done ? _queue[_at] : null;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        title: Text(
          '锁屏背单词',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: !_ready
              ? const Center(child: CircularProgressIndicator())
              : (source == null
                  ? _EmptyState(rated: _rated, hadQueue: _queue.isNotEmpty)
                  : _Card(
                      source: source,
                      index: _at,
                      total: _queue.length,
                      busy: _busy,
                      onRate: (fsrs.Rating r) => unawaited(_rate(r)),
                      onClip: () => unawaited(
                        launchWordClipForCard(
                          context,
                          ref,
                          word: source.question,
                          source: source,
                        ),
                      ),
                    )),
        ),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card({
    required this.source,
    required this.index,
    required this.total,
    required this.busy,
    required this.onRate,
    required this.onClip,
  });

  final ReviewSource source;
  final int index;
  final int total;
  final bool busy;
  final ValueChanged<fsrs.Rating> onRate;
  final VoidCallback onClip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String image = resolveAtlasImageUrl(
      lemma: source.question,
      fallback: source.imageUrl,
      index: ref.watch(atlasImageIndexProvider),
    );
    final String sentence = source.english.trim().isNotEmpty
        ? source.english.trim()
        : source.exampleEn.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '${index + 1} / $total · 片段 + 自评',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppDesignTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: AtlasIllustrationCard(
                  word: source.question,
                  imageUrl: image,
                  gloss: source.answer,
                  height: double.infinity,
                  onTap: onClip,
                ),
              ),
              Center(
                child: IconButton.filled(
                  onPressed: onClip,
                  iconSize: 40,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.55),
                    foregroundColor: AppDesignTokens.brandGreen,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              ),
            ],
          ),
        ),
        if (sentence.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            sentence,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              height: 1.4,
              color: AppDesignTokens.textPrimary,
            ),
          ),
        ],
        const SizedBox(height: 14),
        NewWordFsrsBar(onRate: onRate, enabled: !busy),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.rated, required this.hadQueue});

  final int rated;
  final bool hadQueue;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.lock_clock_rounded,
            size: 48,
            color: AppDesignTokens.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            hadQueue ? '本轮锁屏背词完成 · 已评 $rated 个' : '暂无到期词，稍后再来',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

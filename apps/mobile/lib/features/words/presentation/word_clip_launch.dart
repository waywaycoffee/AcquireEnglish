import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../daily_review/domain/daily_review.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../domain/word_clip.dart';
import 'word_book_provider.dart';
import 'word_clip_player_dialog.dart';
import 'word_video_relink.dart';

final Map<String, DateTime> _lastClipRequestAt = <String, DateTime>{};
final Set<String> _hiddenBadgeWords = <String>{};
final Map<String, int> _missStreak = <String, int>{};

bool wordClipBadgeVisible(String word) {
  final String key = normalizeWord(word);
  return key.isNotEmpty && !_hiddenBadgeWords.contains(key);
}

/// PRD entry: prefer the card's bound media, then cloud teaching clip, else local.
Future<void> launchWordClipForCard(
  BuildContext context,
  WidgetRef ref, {
  required String word,
  ReviewSource? source,
  String level = '初中',
  Duration searchTimeout = const Duration(seconds: 8),
}) async {
  final String key = normalizeWord(word);
  if (key.isEmpty) return;
  // Allow retry after a previous miss hid the badge (e.g. photo lesson).
  _hiddenBadgeWords.remove(key);
  final DateTime now = DateTime.now();
  final DateTime? last = _lastClipRequestAt[key];
  if (last != null && now.difference(last).inMilliseconds < 1200) {
    return;
  }
  _lastClipRequestAt[key] = now;

  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext ctx) => PopScope(
      canPop: false,
      child: Center(
        child: Card(
          color: AppDesignTokens.appWhite,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 14),
                Text(
                  '检索影视例句…',
                  style: TextStyle(color: AppDesignTokens.textPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  ));

  WordClipHit? clip = _clipFromReviewSource(ref, key, source);
  String? missMessage;
  if (clip == null) {
    try {
      final WordClipSearchResult result = await ref
          .read(acquireApiClientProvider)
          .searchWordClip(word: key, level: level)
          .timeout(searchTimeout);
      if (result.hit && result.clip != null) {
        clip = result.clip;
        _missStreak[key] = 0;
      } else {
        missMessage = result.reasonMessage;
        _missStreak[key] = (_missStreak[key] ?? 0) + 1;
        if ((_missStreak[key] ?? 0) >= 3) {
          _hiddenBadgeWords.add(key);
        }
      }
    } on TimeoutException {
      missMessage = '检索超时，请稍后再试';
    } catch (_) {
      missMessage = '网络不可用，已尝试本地影片语境';
    }
  }

  clip ??= _localClipFallback(ref, key, preferredEpisodeId: source?.episodeId);

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  if (!context.mounted) return;

  if (clip == null) {
    final String msg = missMessage ??
        (source?.hasLearnedEncounter == true
            ? '本地影片未找到或路径失效，请在片库重新关联视频'
            : '暂时找不到影视例句');
    final bool hideHint = (_missStreak[key] ?? 0) >= 2;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppDesignTokens.appWhite,
        content: Text(
          hideHint ? '$msg（已隐藏影视例句入口）' : msg,
          style: TextStyle(color: AppDesignTokens.textPrimary),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }

  await showWordClipPlayerDialog(context, clip: clip, word: key);
}

WordClipHit? _clipFromReviewSource(
  WidgetRef ref,
  String word,
  ReviewSource? source,
) {
  if (source == null) return null;
  final String? episodeId = source.episodeId?.trim();
  if (episodeId == null || episodeId.isEmpty) return null;
  final int? startMs = source.startMs;
  if (startMs == null) return null;

  final List<WordEntry> book = ref.read(wordBookProvider);
  WordEntry? entry;
  for (final WordEntry e in book) {
    if (e.word == word) {
      entry = e;
      break;
    }
  }
  WordOccurrence? occurrence;
  if (entry != null) {
    for (final WordOccurrence o in entry.occurrences) {
      if (o.episodeId.trim() == episodeId) {
        occurrence = o;
        break;
      }
    }
    occurrence ??= entry.occurrences.firstOrNull;
  }
  if (occurrence == null) {
    final String time = source.time?.trim().isNotEmpty == true
        ? source.time!.trim()
        : _formatMs(startMs);
    final String lineKey = source.endMs != null
        ? '$startMs-${source.endMs}'
        : '$startMs';
    // Synthesize a minimal occurrence from the review card itself.
    occurrence = WordOccurrence(
      episodeId: episodeId,
      course: source.sourceLabel,
      episode: time,
      time: time,
      sentence: source.english,
      chinese: source.chinese,
      count: 1,
      lineKeys: <String>[lineKey],
      contexts: <WordContext>[
        WordContext(
          lineKey: lineKey,
          time: time,
          sentence: source.english,
          chinese: source.chinese,
          count: 1,
        ),
      ],
    );
  }

  final List<WordVideoCandidate> videos = resolveWordVideoCandidates(
    courses: ref.read(libraryCatalogProvider),
    occurrence: occurrence,
  );
  if (videos.isEmpty) return null;
  final WordVideoCandidate pick = videos.firstWhere(
    (WordVideoCandidate c) => c.episode.id == episodeId,
    orElse: () => videos.first,
  );
  final String? path = pick.episode.videoAsset;
  if (path == null || path.isEmpty) return null;

  final double start = startMs / 1000.0;
  final double end = source.endMs != null
      ? (source.endMs! / 1000.0)
      : start + 7.0;
  final String sentence =
      source.english.trim().isNotEmpty ? source.english.trim() : word;
  final String lower = sentence.toLowerCase();
  final int idx = lower.indexOf(word.toLowerCase());
  final String target = idx >= 0
      ? sentence.substring(idx, idx + word.length)
      : word;
  return WordClipHit(
    videoId: 'local:$episodeId',
    videoTitle: source.sourceLabel.trim().isNotEmpty
        ? source.sourceLabel.trim()
        : '${pick.course.title} · ${pick.episode.title}',
    videoUrl: '',
    clipStart: start,
    clipEnd: end > start ? end : start + 7.0,
    clipDuration: (end > start ? end : start + 7.0) - start,
    before: '',
    targetSentence: sentence,
    targetWord: target,
    targetPrefix: idx >= 0 ? sentence.substring(0, idx) : '',
    targetSuffix:
        idx >= 0 ? sentence.substring(idx + target.length) : sentence,
    after: source.chinese,
    cefr: source.levelLabel,
    sourceType: 'licensed_clip',
    level: '',
    localVideoPath: path,
  );
}

String _formatMs(int ms) {
  final int total = (ms / 1000).floor();
  final int m = total ~/ 60;
  final int s = total % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

WordClipHit? _localClipFallback(
  WidgetRef ref,
  String word, {
  String? preferredEpisodeId,
}) {
  final List<WordEntry> book = ref.read(wordBookProvider);
  WordEntry? entry;
  for (final WordEntry e in book) {
    if (e.word == word) {
      entry = e;
      break;
    }
  }
  if (entry == null || entry.occurrences.isEmpty) return null;
  WordOccurrence occurrence = entry.occurrences.first;
  final String prefer = preferredEpisodeId?.trim() ?? '';
  if (prefer.isNotEmpty) {
    for (final WordOccurrence o in entry.occurrences) {
      if (o.episodeId.trim() == prefer) {
        occurrence = o;
        break;
      }
    }
  }
  final WordContext? scene = occurrence.earliestContext;
  if (scene == null) return null;
  final int? startMs = WordOccurrence.contextStartMs(scene);
  if (startMs == null) return null;
  final List<WordVideoCandidate> videos = resolveWordVideoCandidates(
    courses: ref.read(libraryCatalogProvider),
    occurrence: occurrence,
  );
  if (videos.isEmpty) return null;
  final WordVideoCandidate pick = prefer.isEmpty
      ? videos.first
      : videos.firstWhere(
          (WordVideoCandidate c) => c.episode.id == prefer,
          orElse: () => videos.first,
        );
  final String? path = pick.episode.videoAsset;
  if (path == null || path.isEmpty) return null;
  final double start = (startMs / 1000.0);
  final double end = start + 7.0;
  final String sentence = scene.sentence;
  final String lower = sentence.toLowerCase();
  final int idx = lower.indexOf(word.toLowerCase());
  final String target = idx >= 0
      ? sentence.substring(idx, idx + word.length)
      : word;
  return WordClipHit(
    videoId: 'local:${occurrence.course}:${occurrence.episode}',
    videoTitle: '${occurrence.course} · ${occurrence.episode}',
    videoUrl: '',
    clipStart: start,
    clipEnd: end,
    clipDuration: 7.0,
    before: '',
    targetSentence: sentence,
    targetWord: target,
    targetPrefix: idx >= 0 ? sentence.substring(0, idx) : '',
    targetSuffix: idx >= 0 ? sentence.substring(idx + target.length) : sentence,
    after: scene.chinese,
    cefr: '',
    sourceType: 'licensed_clip',
    level: '',
    localVideoPath: path,
  );
}

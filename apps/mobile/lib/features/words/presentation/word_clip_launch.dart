import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// PRD entry: search cloud teaching/licensed clip, else local 情景记忆 video.
Future<void> launchWordClipForCard(
  BuildContext context,
  WidgetRef ref, {
  required String word,
  String level = '初中',
}) async {
  final String key = normalizeWord(word);
  if (key.isEmpty) return;
  final DateTime now = DateTime.now();
  final DateTime? last = _lastClipRequestAt[key];
  if (last != null && now.difference(last).inMilliseconds < 2000) {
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

  WordClipHit? clip;
  String? missMessage;
  try {
    final WordClipSearchResult result = await ref
        .read(acquireApiClientProvider)
        .searchWordClip(word: key, level: level)
        .timeout(const Duration(milliseconds: 1500));
    if (result.hit && result.clip != null) {
      clip = result.clip;
      _missStreak[key] = 0;
    } else {
      missMessage = result.reasonMessage;
      _missStreak[key] = (_missStreak[key] ?? 0) + 1;
      if ((_missStreak[key] ?? 0) >= 2) {
        _hiddenBadgeWords.add(key);
      }
    }
  } on TimeoutException {
    missMessage = '检索超时，请稍后再试';
  } catch (_) {
    missMessage = '网络不可用，已尝试本地影片语境';
  }

  clip ??= _localClipFallback(ref, key);

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  if (!context.mounted) return;

  if (clip == null) {
    final String msg = missMessage ?? '暂时找不到影视例句';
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

WordClipHit? _localClipFallback(WidgetRef ref, String word) {
  final List<WordEntry> book = ref.read(wordBookProvider);
  WordEntry? entry;
  for (final WordEntry e in book) {
    if (e.word == word) {
      entry = e;
      break;
    }
  }
  if (entry == null || entry.occurrences.isEmpty) return null;
  final WordOccurrence occurrence = entry.occurrences.first;
  final WordContext? scene = occurrence.earliestContext;
  if (scene == null) return null;
  final int? startMs = WordOccurrence.contextStartMs(scene);
  if (startMs == null) return null;
  final List<WordVideoCandidate> videos = resolveWordVideoCandidates(
    courses: ref.read(libraryCatalogProvider),
    occurrence: occurrence,
  );
  if (videos.length != 1) return null;
  final String? path = videos.single.episode.videoAsset;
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

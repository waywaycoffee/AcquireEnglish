import 'dart:async';

import '../../shared/data/aliyun_speech_service.dart';
import '../../shared/data/word_pronunciation_service.dart';

/// Battle-local playback. A quiz supersedes pending rewards, including URL lookups.
class GameSpeech {
  GameSpeech(
    this.resolve,
    this.onUnavailable, {
    WordPronunciationService? player,
  }) : _player = player ?? WordPronunciationService();

  final Future<String?> Function(String) resolve;
  final void Function() onUnavailable;
  final WordPronunciationService _player;
  int _generation = 0;
  Future<void> _tail = Future<void>.value();

  static Future<String?> audio(
    AliyunSpeechService service,
    String text,
    String? clip,
  ) async {
    return recordedAudio(
      text,
      clip,
      service.voice,
      (String word, String voice) => service.api.probeReadingCachedSpeech(
        word,
        voice,
        timeout: const Duration(seconds: 2),
      ),
    );
  }

  // Never call readingSpeech here: a cache miss can trigger paid synthesis.
  static Future<String?> recordedAudio(
    String text,
    String? clip,
    String voice,
    Future<String?> Function(String, String) probe,
  ) async {
    if (clip != null && clip.trim().isNotEmpty) return clip.trim();
    final String speaker = voice.trim().isEmpty
        ? 'longanfengyue'
        : voice.trim();
    return probe(
      text.trim(),
      speaker,
    ).timeout(const Duration(seconds: 3), onTimeout: () => null);
  }

  Future<void> cancel() {
    _generation++;
    _tail = Future<void>.value();
    return _player.stop();
  }

  Future<void> quiz(String word) async {
    final Future<void> stopping = cancel();
    final int generation = _generation;
    await stopping;
    if (generation == _generation) await _play(word, generation);
  }

  Future<void> reward(String word, String gloss) {
    final int generation = _generation;
    return _tail = _tail.then((_) async {
      if (generation != _generation) return;
      try {
        await _play(word, generation);
        if (generation == _generation && gloss.trim().isNotEmpty) {
          await _play(gloss, generation, optional: true);
        }
      } catch (_) {
        if (generation == _generation) onUnavailable();
      }
    });
  }

  Future<void> _play(
    String text,
    int generation, {
    bool optional = false,
  }) async {
    final String? url = await resolve(
      text.trim(),
    ).timeout(const Duration(seconds: 6), onTimeout: () => null);
    if (generation != _generation) return;
    if (url == null || url.trim().isEmpty) {
      if (optional) return;
      throw const WordPronunciationException('暂无可用录音，请查看释义。');
    }
    await _player.playRecordingOnly(text, recordedUrl: url);
  }
}

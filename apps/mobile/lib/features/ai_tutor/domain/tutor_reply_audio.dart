import 'dart:convert';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import '../../../constants/endpoints.dart';

/// Plays tutor reply TTS from inline base64 or ECS/OSS URLs.
class TutorReplyAudio {
  TutorReplyAudio({Player? player}) : _player = player ?? Player();

  final Player _player;
  bool _busy = false;

  bool get isPlaying => _busy;

  String? resolvePlayableUrl(String raw, {String apiBase = ''}) {
    final String u = raw.trim();
    if (u.isEmpty) return null;
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    final String base = Endpoints.normalizeBaseUrl(
      apiBase.isNotEmpty ? apiBase : Endpoints.baseUrl,
    );
    if (u.startsWith('/')) {
      return base.endsWith('/')
          ? '${base.substring(0, base.length - 1)}$u'
          : '$base$u';
    }
    return u;
  }

  Future<void> playBase64(String b64) async {
    final String trimmed = b64.trim();
    if (trimmed.isEmpty) return;
    final List<int> bytes = base64Decode(trimmed);
    if (bytes.length < 64) return;
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/tutor-reply-${DateTime.now().millisecondsSinceEpoch}.mp3';
    final File file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    await playUrl(file.path);
  }

  /// Prefer [audioBase64] to avoid waiting on OSS/CDN fetch after ask.
  Future<void> playReply({
    String audioBase64 = '',
    String audioUrl = '',
    String apiBase = '',
  }) async {
    final String b64 = audioBase64.trim();
    if (b64.isNotEmpty) {
      await playBase64(b64);
      return;
    }
    final String url = audioUrl.trim();
    if (url.isNotEmpty) {
      await playUrl(url, apiBase: apiBase);
    }
  }

  Future<void> playUrl(String raw, {String apiBase = ''}) async {
    final String? url = resolvePlayableUrl(raw, apiBase: apiBase);
    if (url == null) return;
    _busy = true;
    try {
      await _player.open(Media(url));
      await _player.play();
    } finally {
      _busy = false;
    }
  }

  Future<void> stop() async {
    await _player.stop();
    _busy = false;
  }

  Future<void> dispose() async {
    await _player.dispose();
  }
}
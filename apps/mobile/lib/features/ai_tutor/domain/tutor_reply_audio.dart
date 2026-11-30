import 'package:media_kit/media_kit.dart';

import '../../../constants/endpoints.dart';

/// Plays tutor reply TTS from ECS/OSS URLs.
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
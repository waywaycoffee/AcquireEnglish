import '../../shared/audio/reward_preferences.dart';
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

/// 战斗音效与配乐。
///
/// 和 `SuccessSfx` 一样，音频全部在运行时合成成临时 WAV，不随 APK 发布；
/// 播放走 media_kit 的小对象池，避免高频射击时反复创建 Player 卡顿。
enum WgSfx {
  /// 宠物出膛，很轻的一声。
  shot,

  /// 命中，短噪声爆点。
  hit,

  /// 击杀，上扬短音。
  kill,

  /// 技能释放，低频扫频。
  skill,

  /// 答对，三音上行。
  correct,
  streak,
  victory,

  /// 答错，两音下行。
  wrong,

  /// 屏障受损的闷响。
  breach,

  /// 首领登场。
  boss,
}

class WgBattleAudio {
  WgBattleAudio._();

  static final WgBattleAudio instance = WgBattleAudio._();

  final Map<WgSfx, File> _files = <WgSfx, File>{};
  final Map<WgSfx, List<Player>> _pool = <WgSfx, List<Player>>{};
  final Map<WgSfx, int> _cursor = <WgSfx, int>{};
  final Map<WgSfx, DateTime> _lastAt = <WgSfx, DateTime>{};

  static const MethodChannel _sounds = MethodChannel(
    'com.acquire.english/battle_sounds',
  );
  bool _native = false;
  Player? _music;
  int _musicSession = 0;
  bool _ready = false;
  bool _musicOn = false;

  /// 全局开关，设置页可接。
  bool sfxEnabled = true;
  bool musicEnabled = true;

  double sfxVolume = 0.5;
  double musicVolume = 0.22;

  bool get ready => _ready;

  /// 合成全部音效并预热播放器。建议在战斗页 bootstrap 时 await 一次。
  Future<void> prepare() async {
    if (_ready) return;
    try {
      // 战斗页可能在播放器之前被打开；这里兜一次初始化，失败就整体静音，
      // 保留触觉与画面反馈，不让音频把战斗页拖垮。
      MediaKit.ensureInitialized();
      final Directory dir = await getTemporaryDirectory();
      for (final WgSfx kind in WgSfx.values) {
        final File f = File('${dir.path}/wg_sfx_${kind.name}.wav');
        if (!await f.exists() || await f.length() < 44) {
          await f.writeAsBytes(_synthSfx(kind), flush: true);
        }
        _files[kind] = f;
        _pool[kind] = <Player>[];
        _cursor[kind] = 0;
      }
      if (Platform.isAndroid) {
        try {
          _native =
              await _sounds.invokeMethod<bool>('prepare', <String, Object>{
                'files': <String, String>{
                  for (final MapEntry<WgSfx, File> entry in _files.entries)
                    entry.key.name: entry.value.path,
                },
              }) ??
              false;
        } on PlatformException {
          _native = false;
        } on MissingPluginException {
          _native = false;
        }
      }
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  /// 播一个音效；同一音效 40ms 内合并，避免一帧多杀叠成噪音。
  void play(WgSfx kind) {
    if (!sfxEnabled || !RewardPreferences.enabled || !_ready) return;
    final DateTime now = DateTime.now();
    final DateTime? last = _lastAt[kind];
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 38)) {
      return;
    }
    _lastAt[kind] = now;
    unawaited(_playOnce(kind));
  }

  /// 打击感的触觉层，和声音一起给。
  Future<void> haptic({bool heavy = false}) async {
    if (!sfxEnabled || !RewardPreferences.enabled || RewardPreferences.reduced) return;
    try {
      if (heavy) {
        await HapticFeedback.heavyImpact();
      } else {
        await HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }

  Future<void> _playOnce(WgSfx kind) async {
    if (_native) {
      try {
        if (await _sounds.invokeMethod<bool>('play', <String, Object>{
              'key': kind.name,
              'volume': sfxVolume,
            }) ==
            true)
          return;
      } on PlatformException {
        _native = false;
      } on MissingPluginException {
        _native = false;
      }
    }
    final File? file = _files[kind];
    if (file == null) return;
    final List<Player> players = _pool[kind] ??= <Player>[];
    try {
      Player player;
      if (players.length < 4) {
        player = Player();
        players.add(player);
      } else {
        final int i = (_cursor[kind] ?? 0) % players.length;
        _cursor[kind] = i + 1;
        player = players[i];
      }
      await player.setVolume(sfxVolume * 100);
      await player.open(Media(file.uri.toString()), play: true);
    } catch (_) {}
  }

  /// 循环配乐：8 秒一段的低音脉冲 + 和弦垫，够玩家听出「在打」的节奏。
  Future<void> startMusic() async {
    if (!musicEnabled || !RewardPreferences.enabled || _musicOn) return;
    _musicOn = true;
    final int session = ++_musicSession;
    try {
      final Directory dir = await getTemporaryDirectory();
      final File f = File('${dir.path}/wg_bgm_loop.wav');
      if (!await f.exists() || await f.length() < 44) {
        await f.writeAsBytes(await Isolate.run(_synthMusic), flush: true);
      }
      if (session != _musicSession) return;
      final Player player = _music ??= Player();
      await player.setVolume(musicVolume * 100);
      await player.setPlaylistMode(PlaylistMode.loop);
      if (session != _musicSession) return;
      await player.open(Media(f.uri.toString()), play: true);
    } catch (_) {
      if (session == _musicSession) _musicOn = false;
    }
  }

  Future<void> stopMusic() async {
    _musicSession++;
    _musicOn = false;
    try {
      await _music?.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stopMusic();
    _ready = false;
    if (_native) {
      _native = false;
      try {
        await _sounds.invokeMethod<void>('release');
      } catch (_) {}
    }
    for (final List<Player> players in _pool.values) {
      for (final Player p in players) {
        try {
          await p.dispose();
        } catch (_) {}
      }
    }
    _pool.clear();
    try {
      await _music?.dispose();
    } catch (_) {}
    _music = null;
  }

  // ------------------------------------------------------------ 合成

  static const int _rate = 22050;

  static Uint8List _synthSfx(WgSfx kind) {
    final BytesBuilder pcm = BytesBuilder(copy: false);
    switch (kind) {
      case WgSfx.shot:
        // 快速下滑的短方波，音量很低，只做「出膛」的存在感。
        _tone(pcm, fromHz: 760, toHz: 420, ms: 55, gain: 0.16, square: true);
      case WgSfx.hit:
        _noise(pcm, ms: 45, gain: 0.20, seed: 11);
        _tone(pcm, fromHz: 320, toHz: 180, ms: 35, gain: 0.10, square: true);
      case WgSfx.kill:
        _tone(pcm, fromHz: 520, toHz: 880, ms: 70, gain: 0.20);
        _noise(pcm, ms: 40, gain: 0.10, seed: 23);
      case WgSfx.skill:
        _tone(pcm, fromHz: 180, toHz: 900, ms: 180, gain: 0.28);
        _noise(pcm, ms: 120, gain: 0.10, seed: 7);
      case WgSfx.correct:
        _tone(pcm, fromHz: 523, ms: 70, gain: 0.24);
        _tone(pcm, fromHz: 659, ms: 80, gain: 0.26);
        _tone(pcm, fromHz: 880, ms: 130, gain: 0.28);
      case WgSfx.streak:
        for(final hz in [587.0,740.0,880.0,1175.0]) {
          _tone(pcm,fromHz:hz,ms:hz>1000?155:58,gain:.22);
        }
      case WgSfx.victory:
        for(final hz in [523.0,659.0,784.0,1046.0,1318.0]){
          _tone(pcm,fromHz:hz,ms:hz>1200?280:100,gain:.20);
        }
      case WgSfx.wrong:
        _tone(pcm, fromHz: 300, toHz: 240, ms: 110, gain: 0.24, square: true);
        _tone(pcm, fromHz: 200, toHz: 150, ms: 140, gain: 0.22, square: true);
      case WgSfx.breach:
        _noise(pcm, ms: 160, gain: 0.30, seed: 41, lowpass: true);
        _tone(pcm, fromHz: 110, toHz: 60, ms: 200, gain: 0.24);
      case WgSfx.boss:
        _tone(pcm, fromHz: 70, toHz: 40, ms: 420, gain: 0.34);
        _noise(pcm, ms: 300, gain: 0.14, seed: 5, lowpass: true);
    }
    return _wrapWav(pcm.takeBytes(), sampleRate: _rate);
  }

  static void _tone(
    BytesBuilder out, {
    required int ms,
    required double gain,
    double fromHz = 440,
    double? toHz,
    bool square = false,
  }) {
    final int n = (_rate * ms / 1000).round();
    final double endHz = toHz ?? fromHz;
    double phase = 0;
    for (int i = 0; i < n; i++) {
      final double t = i / n;
      final double hz = fromHz + (endHz - fromHz) * t;
      phase += 2 * math.pi * hz / _rate;
      double s = math.sin(phase);
      if (square) s = s >= 0 ? 1.0 : -1.0;
      final double env = _env(i, n, 0.06, 0.35);
      final int v = (s * gain * env * 32767).round().clamp(-32768, 32767);
      out.addByte(v & 0xff);
      out.addByte((v >> 8) & 0xff);
    }
  }

  static void _noise(
    BytesBuilder out, {
    required int ms,
    required double gain,
    required int seed,
    bool lowpass = false,
  }) {
    final int n = (_rate * ms / 1000).round();
    final math.Random rng = math.Random(seed);
    double prev = 0;
    for (int i = 0; i < n; i++) {
      double s = rng.nextDouble() * 2 - 1;
      if (lowpass) {
        prev = prev * 0.85 + s * 0.15;
        s = prev;
      }
      final double env = _env(i, n, 0.02, 0.5);
      final int v = (s * gain * env * 32767).round().clamp(-32768, 32767);
      out.addByte(v & 0xff);
      out.addByte((v >> 8) & 0xff);
    }
  }

  static double _env(int i, int n, double attack, double release) {
    if (n <= 1) return 1;
    final double a = math.min(1.0, i / (n * attack));
    final double r = math.min(1.0, (n - 1 - i) / (n * release));
    return a * r;
  }

  /// 8 秒循环：100 BPM，C 小调。低音 + 三和弦垫 + 轻噪声打点。
  static Uint8List _synthMusic() {
    const double bpm = 100;
    final double beat = 60 / bpm; // 0.6s
    const int loops = 8;
    final int n = (_rate * beat * 4 * loops).round();
    final Int16List buf = Int16List(n);
    // 反拍噪声先离屏生成一次，避免每帧新建 Random 拖慢启动。
    final math.Random rng = math.Random(97);
    final double hatLen = 0.045;
    final int hatN = (_rate * hatLen).round();
    final Float64List hat = Float64List(hatN);
    for (int i = 0; i < hatN; i++) {
      hat[i] = (rng.nextDouble() * 2 - 1) * math.exp(-(i / hatN) * 14);
    }

    // 和弦进行：Cm - Ab - Eb - Bb，每两拍换一次。
    const List<List<double>> chords = <List<double>>[
      <double>[130.81, 155.56, 196.00], // Cm
      <double>[103.83, 155.56, 207.65], // Ab
      <double>[155.56, 196.00, 233.08], // Eb
      <double>[116.54, 146.83, 233.08], // Bb
    ];
    final double barLen = beat * 4;

    for (int i = 0; i < n; i++) {
      final double t = i / _rate;
      final int bar = (t / barLen).floor() % 4;
      final List<double> chord = chords[bar];
      double s = 0;

      // Pad：三个正弦叠一点失谐，做厚。
      for (int k = 0; k < chord.length; k++) {
        s += math.sin(2 * math.pi * chord[k] * 1.002 * t) * 0.055;
        s += math.sin(2 * math.pi * chord[k] * 0.998 * t) * 0.045;
      }

      // Bass：每拍一击，正弦 + 慢衰减。
      final double beatPhase = (t % beat) / beat;
      final int beatIdx = (t / beat).floor() % 4;
      final double bassHz = chord[0] / 2;
      final double bassEnv = math.exp(-beatPhase * 5) * 0.5;
      s += math.sin(2 * math.pi * bassHz * t) * bassEnv * 0.42;

      // Hi-hat：反拍噪声，很轻。
      if (beatIdx.isOdd) {
        final int hi = (beatPhase * beat * _rate).floor();
        if (hi >= 0 && hi < hatN) s += hat[hi] * 0.16;
      }

      // 段落之间 0.06 的淡入淡出，循环接缝不爆音。
      double fade = 1;
      const double fadeLen = 0.05;
      final double total = n / _rate;
      if (t < fadeLen) fade = t / fadeLen;
      if (t > total - fadeLen) fade = (total - t) / fadeLen;

      buf[i] = (s * fade * 32767).round().clamp(-32768, 32767);
    }

    final BytesBuilder bytes = BytesBuilder(copy: false);
    final Uint8List raw = buf.buffer.asUint8List(
      buf.offsetInBytes,
      buf.lengthInBytes,
    );
    bytes.add(raw);
    return _wrapWav(bytes.takeBytes(), sampleRate: _rate);
  }

  static Uint8List _wrapWav(Uint8List pcm, {required int sampleRate}) {
    final int dataSize = pcm.length;
    final BytesBuilder out = BytesBuilder(copy: false);
    void writeString(String s) => out.add(s.codeUnits);
    void writeUint32(int v) {
      out.addByte(v & 0xff);
      out.addByte((v >> 8) & 0xff);
      out.addByte((v >> 16) & 0xff);
      out.addByte((v >> 24) & 0xff);
    }

    void writeUint16(int v) {
      out.addByte(v & 0xff);
      out.addByte((v >> 8) & 0xff);
    }

    writeString('RIFF');
    writeUint32(36 + dataSize);
    writeString('WAVE');
    writeString('fmt ');
    writeUint32(16);
    writeUint16(1);
    writeUint16(1);
    writeUint32(sampleRate);
    writeUint32(sampleRate * 2);
    writeUint16(2);
    writeUint16(16);
    writeString('data');
    writeUint32(dataSize);
    out.add(pcm);
    return out.takeBytes();
  }
}

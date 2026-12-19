import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import '../../../constants/endpoints.dart';
import '../domain/mia_speech.dart';

/// This client is built only into the opt-in Android pilot. It carries an app
/// session, never a model secret. Optional classroom frames require a negotiated visual session.
bool get miaPhonePilot =>
    const bool.fromEnvironment('MIA_PHONE_TRIAL') &&
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.android;

enum MiaCallPhase { idle, connecting, online, ended }

class MiaPhoneCall extends ChangeNotifier {
  static const _audio = MethodChannel('acquire/mia_pcm');
  final MiaSpeech speech = MiaSpeech(phoneCall: true);
  final ValueNotifier<double> input = ValueNotifier<double>(0);
  final Stopwatch _clock = Stopwatch();
  MiaCallPhase phase = MiaCallPhase.idle;
  String? note;
  String teacher = '', learner = '';
  bool muted = false, listening = false, speaking = false, thinking = false;
  bool get busy =>
      phase == MiaCallPhase.connecting || phase == MiaCallPhase.online;
  int seconds = 0;
  int limitSeconds = 300;
  Timer? _timer, _expiry;
  WebSocket? _socket;
  HttpClient? _client;
  int _generation = 0;
  int _lastVoice = -1, _lastInput = -1, _lastMicPacket = -1, _lastMeter = -1;
  int _lastSpeechEnd = -1;
  int? _helpTurn;
  int _helpOffered = 0, _helpWait = 0;
  bool _everPlayed = false, _disposed = false;
  int get _now => _clock.elapsedMilliseconds;
  bool _valid(int id) => !_disposed && id == _generation && busy;

  String get status {
    if (phase == MiaCallPhase.idle) return '准备通话';
    if (phase == MiaCallPhase.ended) return '已结束';
    if (phase == MiaCallPhase.connecting) return '正在接通';
    if (listening) return 'Mia 在听你说';
    if (speaking) return 'Mia 正在说话';
    if (thinking) return 'Mia 在想';
    if (muted) return '麦克风已关闭';
    if (!_everPlayed) return '等待 Mia 开口';
    return '轮到你了';
  }

  String get hint {
    if (note != null) return note!;
    if (phase == MiaCallPhase.connecting) return '正在连接实时语音服务…';
    if (phase != MiaCallPhase.online) return '接通后 Mia 先问好。直接开口，随时打断。';
    if (muted) return '已静音，点麦克风继续说。';
    if (_now > 3000 && _now - _lastMicPacket > 2400) {
      return '没有收到麦克风数据，请检查录音权限或重新接通。';
    }
    if (!_everPlayed && _now > 6500 && !listening) {
      return '还没有收到开场语音，可以先说 Hi, Mia!';
    }
    if (listening) return '慢慢说，Mia 正在听。';
    if (speaking) return '可以直接插话。没听见声音时请调高通话音量。';
    if (thinking && _lastSpeechEnd >= 0 && _now - _lastSpeechEnd > 6000) {
      return '回复有些慢，请确认网络是否稳定。';
    }
    if (_now - math.max(_lastVoice, _lastInput) > 6000) {
      return _everPlayed ? '慢慢想，先说几个词也可以。' : '麦克风声音很轻，靠近手机说一句 Hi, Mia!';
    }
    return '不用按住麦克风，直接说英语就好。';
  }

  bool visualReady = false;
  int framesAccepted = 0;
  void Function(String role, String line)? onLine;

  void sendFrame(Uint8List jpeg) {
    if (!visualReady ||
        muted ||
        phase != MiaCallPhase.online ||
        jpeg.length > 64000)
      return;
    _socket?.add(Uint8List.fromList([0x4d, 0x49, 0x41, ...jpeg]));
  }

  Future<void> start(
    String token, {
    required bool patient,
    bool cafe = false,
    String? lesson,
    bool visual = false,
    required int minutes,
    int? remainingSeconds,
  }) async {
    if (busy || _disposed) return;
    if (!const [5, 10, 15, 20].contains(minutes))
      throw ArgumentError.value(minutes);
    limitSeconds = (remainingSeconds ?? minutes * 60).clamp(1, minutes * 60);
    final id = ++_generation;
    visualReady = false;
    framesAccepted = 0;
    phase = MiaCallPhase.connecting;
    note = null;
    muted = speaking = listening = thinking = _everPlayed = false;
    teacher = learner = '';
    _helpTurn = null;
    _lastVoice = _lastMicPacket = _lastInput = _lastMeter = _lastSpeechEnd = -1;
    seconds = 0;
    notifyListeners();
    if (token.isEmpty) return finish('请先登录试用账号。');
    try {
      final permission = AudioRecorder();
      bool granted;
      try {
        granted = await permission.hasPermission();
      } finally {
        await permission.dispose();
      }
      if (!_valid(id)) return;
      if (!granted) return finish('麦克风权限未开启，请在手机设置中允许录音。');
      final base = Uri.parse(Endpoints.baseUrl);
      if (base.scheme != 'https' ||
          base.host != 'acquireenglish.curlhairai.com') {
        return finish('当前服务地址不支持实时通话。');
      }
      final url = base
          .resolve('/api/coach/mia-realtime')
          .replace(scheme: 'wss');
      _expiry = Timer(const Duration(seconds: 18), () {
        if (_valid(id)) finish('接通超时，请确认网络后重试。');
      });
      final client = _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 9);
      final socket = await WebSocket.connect(
        url.toString(),
        customClient: client,
        headers: {HttpHeaders.authorizationHeader: 'Bearer $token'},
        compression: CompressionOptions.compressionOff,
      );
      if (!_valid(id)) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      socket.pingInterval = const Duration(seconds: 10);
      _audio.setMethodCallHandler((event) async {
        if (_valid(id)) _native(event);
      });
      await _audio.invokeMethod<void>('start');
      if (!_valid(id)) return;
      socket.listen(
        (dynamic packet) {
          if (!_valid(id)) return;
          try {
            if (packet is List<int>) {
              final pcm = packet is Uint8List
                  ? packet
                  : Uint8List.fromList(packet);
              if (pcm.isNotEmpty && pcm.length.isEven) _play('play', pcm);
            } else if (packet is String) {
              _message(jsonDecode(packet) as Map<String, dynamic>);
            }
          } catch (_) {
            finish('收到异常通话数据，请重新接通。');
          }
        },
        onError: (Object _) {
          if (_valid(id)) finish('网络中断，请重新接通。');
        },
        onDone: () {
          if (_valid(id)) finish('实时连接已断开，可以重新拨打。');
        },
      );
      socket.add(
        jsonEncode({
          'type': 'start',
          'minutes': minutes,
          if (remainingSeconds != null) 'remaining_seconds': limitSeconds,
          'patient': patient,
          if (cafe) 'scenario': 'cafe',
          if (lesson != null) ...{
            'scenario': 'lesson',
            'topic': String.fromCharCodes(lesson.runes.take(120)),
            'visual': visual,
          },
        }),
      );
    } on WebSocketException catch (e) {
      if (_valid(id)) {
        finish(switch (e.httpStatusCode) {
          401 => '登录已过期，请重新登录。',
          403 => '当前账号未开通 Mia 实时体验。',
          409 => '上一通刚结束，稍等两秒再拨。',
          429 => '本轮实时体验时长已用完。',
          _ => '实时服务暂时连不上，请稍后重新接通。',
        });
      }
    } on PlatformException {
      if (_valid(id)) finish('手机无法打开录音或外放，请关闭其他通话后重试。');
    } catch (_) {
      if (_valid(id)) finish('无法建立实时连接，请检查网络后重试。');
    }
  }

  void _play(String method, [Uint8List? data]) {
    final id = _generation;
    unawaited(
      _audio.invokeMethod<void>(method, data).catchError((Object _) {
        if (_valid(id)) finish('语音播放中断，请重新接通。');
      }),
    );
  }

  void _native(MethodCall event) {
    if (event.method == 'error') {
      finish(
        event.arguments == 'background' ? '已离开通话，麦克风已关闭。' : '手机音频已中断，请重新接通。',
      );
      return;
    }
    if (phase != MiaCallPhase.online) return;
    final now = _now;
    if (event.method == 'mic' && event.arguments is Uint8List) {
      _lastMicPacket = now;
      final data = event.arguments as Uint8List;
      if (muted || data.length != 1280) return;
      if (_lastMeter < 0 || now - _lastMeter >= 70) {
        _lastMeter = now;
        final bytes = ByteData.sublistView(data);
        double power = 0;
        for (int i = 0; i < data.length; i += 2) {
          final v = bytes.getInt16(i, Endian.little);
          power += v * v;
        }
        final rms = math.sqrt(power / 640) / 32768;
        if (rms > .006) _lastInput = now;
        input.value = (math.sqrt(rms) * 2.7).clamp(0.0, 1.0);
      }
      try {
        _socket?.add(data);
      } catch (_) {
        finish('上行连接断开，请重新接通。');
      }
    } else if (event.method == 'level') {
      final level = (event.arguments as num).toDouble();
      speech.liveLevel(level);
      if (level > .018) {
        _lastVoice = now;
        _everPlayed = true;
        if (!speaking || thinking) {
          speaking = true;
          thinking = false;
          notifyListeners();
        }
      }
    }
  }

  // The server may finish generating well before the phone finishes playing.
  // Only acknowledge its single-use offer after audible playback and silence.
  void _checkForPause() {
    final turn = _helpTurn;
    if (turn == null || muted || listening || speaking || thinking) return;
    final now = _now;
    if (now - _helpOffered > 30000 || now >= limitSeconds * 1000 - 14000) {
      _helpTurn = null;
      return;
    }
    if (now - math.max(_lastVoice, _helpOffered) < _helpWait ||
        _lastVoice <= _lastSpeechEnd ||
        now - _lastMicPacket > 220 ||
        now - _lastInput < 1900)
      return;
    _helpTurn = null;
    try {
      _socket?.add(jsonEncode({'type': 'quiet', 'turn': turn}));
    } catch (_) {
      finish('上行连接断开，请重新接通。');
    }
  }

  void _message(Map<String, dynamic> packet) {
    switch (packet['type']) {
      case 'frame':
        framesAccepted++;
      case 'ready':
        visualReady = packet['visual'] == true;
        if (phase != MiaCallPhase.connecting) return;
        _expiry?.cancel();
        _clock
          ..reset()
          ..start();
        phase = MiaCallPhase.online;
        _timer = Timer.periodic(const Duration(milliseconds: 120), (_) {
          if (_now >= limitSeconds * 1000) return finish('本节课时间到了。');
          final quiet = speaking && _now - _lastVoice > 240;
          if (quiet) speaking = false;
          _checkForPause();
          if (seconds != _now ~/ 1000 || quiet) {
            seconds = _now ~/ 1000;
            notifyListeners();
          }
        });
      case 'offer':
        if (!muted && !listening && phase == MiaCallPhase.online) {
          _helpTurn = packet['turn'] as int;
          _helpWait = (packet['wait_ms'] as int).clamp(6500, 15000);
          _helpOffered = _now;
        }
        return;
      case 'clear':
        _helpTurn = null;
        _play('clear');
        speech.stop();
        speaking = thinking = false;
        teacher = '';
      case 'listening':
        listening = !muted && packet['active'] == true;
        thinking = !listening;
        if (!listening) _lastSpeechEnd = _now;
      case 'teacher':
        teacher = (packet['text'] as String).trim();
        if (teacher.isNotEmpty) onLine?.call('ai', teacher);
        thinking = false;
      case 'learner':
        learner = (packet['text'] as String).trim();
        if (learner.isNotEmpty) onLine?.call('child', learner);
      case 'error':
        finish(packet['text'] as String? ?? '语音服务未能回应。');
        return;
      case 'closed':
        finish('通话已结束。');
        return;
      default:
        return;
    }
    notifyListeners();
  }

  void toggleMute() {
    if (phase != MiaCallPhase.online) return;
    muted = !muted;
    if (muted) {
      _helpTurn = null;
      input.value = 0;
      listening = false;
    }
    notifyListeners();
  }

  void finish([String? reason]) {
    if (!busy) return;
    ++_generation;
    phase = MiaCallPhase.ended;
    note = reason ?? '已挂断，麦克风已关闭。';
    _clock.stop();
    _timer?.cancel();
    _expiry?.cancel();
    speech.stop();
    speaking = thinking = listening = false;
    input.value = 0;
    _audio.setMethodCallHandler(null);
    unawaited(_audio.invokeMethod<void>('stop').catchError((Object _) {}));
    final socket = _socket;
    _socket = null;
    unawaited(socket?.close());
    _client?.close(force: true);
    _client = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    finish();
    input.dispose();
    super.dispose();
  }
}

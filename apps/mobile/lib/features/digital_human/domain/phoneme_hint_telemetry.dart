/// 音素提示的曝光/点击埋点。
///
/// 现在没有统一的分析后端，所以这里只做两件事：内存环形日志（调试页/反馈导出可取）
/// 和可注入上报回调（接上后端时在 main 里赋一次值即可，不用改调用方）。
class PhonemeHintEvent {
  const PhonemeHintEvent({
    required this.word,
    required this.phonemes,
    required this.source,
    required this.charId,
    required this.surface,
    this.tappedPhoneme,
    required this.at,
  });

  final String word;
  final List<String> phonemes;

  /// `lexicon`（CMUdict 表命中）或 `rule`（拼写规则兜底）。
  final String source;
  final String charId;
  final String surface;
  final String? tappedPhoneme;
  final DateTime at;

  Map<String, Object?> toJson() => <String, Object?>{
        'word': word,
        'phonemes': phonemes,
        'source': source,
        'char': charId,
        'surface': surface,
        if (tappedPhoneme != null) 'tapped': tappedPhoneme,
        'at': at.toIso8601String(),
      };

  @override
  String toString() => 'PhonemeHintEvent(${toJson()})';
}

typedef PhonemeHintReporter = void Function(PhonemeHintEvent event);

class PhonemeHintTelemetry {
  PhonemeHintTelemetry._();

  /// 接后端时赋值，例如上报到自建埋点接口。
  static PhonemeHintReporter? reporter;

  static const int _keep = 200;
  static final List<PhonemeHintEvent> _recent = <PhonemeHintEvent>[];

  static List<PhonemeHintEvent> get recent =>
      List<PhonemeHintEvent>.unmodifiable(_recent);

  static void exposure({
    required String word,
    required List<String> phonemes,
    required String source,
    required String charId,
    required String surface,
  }) {
    _emit(PhonemeHintEvent(
      word: word,
      phonemes: phonemes,
      source: source,
      charId: charId,
      surface: surface,
      at: DateTime.now(),
    ));
  }

  static void tap({
    required String word,
    required List<String> phonemes,
    required String source,
    required String charId,
    required String surface,
    required String tappedPhoneme,
  }) {
    _emit(PhonemeHintEvent(
      word: word,
      phonemes: phonemes,
      source: source,
      charId: charId,
      surface: surface,
      tappedPhoneme: tappedPhoneme,
      at: DateTime.now(),
    ));
  }

  static void _emit(PhonemeHintEvent event) {
    _recent.add(event);
    if (_recent.length > _keep) {
      _recent.removeRange(0, _recent.length - _keep);
    }
    reporter?.call(event);
  }

  static void clear() => _recent.clear();
}

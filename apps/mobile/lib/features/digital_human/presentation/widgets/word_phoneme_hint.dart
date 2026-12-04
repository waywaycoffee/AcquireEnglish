import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../settings/presentation/settings_provider.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../data/digital_human_catalog.dart';
import '../../data/phoneme_hint_client.dart';
import '../../domain/phoneme_hint_for_word.dart';
import '../../domain/phoneme_hint_telemetry.dart';
import '../../domain/phoneme_lexicon.dart';
import 'phoneme_demo_card.dart';

/// 单词详情里的"难点音"条：只在该词命中 12 个示范音时出现。
///
/// 数据来源优先查 CMUdict 静态表，查不到才用拼写规则；曝光与点击都走
/// [PhonemeHintTelemetry]，用于上线后回流核对映射质量。
class WordPhonemeHint extends ConsumerStatefulWidget {
  const WordPhonemeHint({
    super.key,
    required this.word,
    this.surface = 'word_detail',
    this.cardSize = 76,
    this.compact = false,
  });

  final String word;
  final String surface;
  final double cardSize;

  /// 紧凑形态：只留音标与口型卡，去掉例词和发音部位长文本，供精讲层窄栏使用。
  final bool compact;

  @override
  ConsumerState<WordPhonemeHint> createState() => _WordPhonemeHintState();
}

class _WordPhonemeHintState extends ConsumerState<WordPhonemeHint> {
  late List<String> _phonemes = phonemesForWord(widget.word);

  @override
  void initState() {
    super.initState();
    _reportExposureIfAny();
    unawaited(_resolveFromServer());
  }

  @override
  void didUpdateWidget(covariant WordPhonemeHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word != widget.word) {
      _phonemes = phonemesForWord(widget.word);
      _reportExposureIfAny();
      unawaited(_resolveFromServer());
    }
  }

  /// 本地表查不到时向服务端补查一次；查到的结果写回本地，含"确认无提示"的空结果。
  ///
  /// 词典优先于拼写规则，所以拿到服务端结果会覆盖规则的结果；服务端也查不到时
  /// 保留规则结果，保证离线与未收录词仍有提示。
  Future<void> _resolveFromServer() async {
    final String key = _normalize(widget.word);
    if (key.isEmpty || PhonemeLexicon.instance.lookup(key) != null) {
      return;
    }
    final Map<String, List<String>> remote = await ref
        .read(phonemeHintClientProvider)
        .fetchHints(<String>[key]);
    if (!mounted) {
      return;
    }
    final List<String>? hit = remote[key];
    if (hit == null) {
      return;
    }
    PhonemeLexicon.instance.remember(key, hit);
    if (hit.isEmpty || listEquals(hit, _phonemes)) {
      return;
    }
    setState(() => _phonemes = hit);
    _reportExposureIfAny();
  }

  static String _normalize(String word) =>
      word.toLowerCase().replaceAll(RegExp('[^a-z]'), '');

  void _reportExposureIfAny() {
    if (_phonemes.isEmpty) {
      return;
    }
    final List<String> phonemes = _phonemes;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      PhonemeHintTelemetry.exposure(
        word: widget.word,
        phonemes: phonemes,
        source: _source(),
        charId: _charId(),
        surface: widget.surface,
      );
    });
  }

  void _reportTap(String phoneme, String charId) {
    PhonemeHintTelemetry.tap(
      word: widget.word,
      phonemes: _phonemes,
      source: _source(),
      charId: charId,
      surface: widget.surface,
      tappedPhoneme: phoneme,
    );
  }

  String _source() =>
      PhonemeLexicon.instance.lookup(widget.word.toLowerCase()) == null
      ? 'rule'
      : 'lexicon';

  String _charId() {
    final String id = ref.read(
      learningSettingsProvider.select(
        (LearningSettingsState s) => s.digitalHumanId,
      ),
    );
    return digitalHumanCatalog.any((DigitalHumanPersona p) => p.id == id)
        ? id
        : digitalHumanCatalog.first.id;
  }

  @override
  Widget build(BuildContext context) {
    if (_phonemes.isEmpty) {
      return const SizedBox.shrink();
    }
    final String charId = _charId();
    if (widget.compact) {
      return Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          for (final String ph in _phonemes)
            _PhonemeTile(
              phoneme: ph,
              charId: charId,
              size: widget.cardSize,
              compact: true,
              onTap: () => _reportTap(ph, charId),
            ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.record_voice_over_outlined,
                size: 18,
                color: AppDesignTokens.brandGreenDark,
              ),
              const SizedBox(width: 6),
              Text(
                '这个词的难点音',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const Spacer(),
              Text(
                '点一下看口型',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: <Widget>[
              for (final String ph in _phonemes)
                _PhonemeTile(
                  phoneme: ph,
                  charId: charId,
                  size: widget.cardSize,
                  onTap: () => _reportTap(ph, charId),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhonemeTile extends StatefulWidget {
  const _PhonemeTile({
    required this.phoneme,
    required this.charId,
    required this.size,
    required this.onTap,
    this.compact = false,
  });

  final String phoneme;
  final String charId;
  final double size;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<_PhonemeTile> createState() => _PhonemeTileState();
}

class _PhonemeTileState extends State<_PhonemeTile> {
  final GlobalKey<PhonemeDemoCardState> _demoKey =
      GlobalKey<PhonemeDemoCardState>();

  @override
  Widget build(BuildContext context) {
    final String phoneme = widget.phoneme;
    final double size = widget.size;
    final double textWidth = size * 1.9;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        _demoKey.currentState?.play();
        widget.onTap();
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PhonemeDemoCard(
            key: _demoKey,
            phoneme: phoneme,
            char: widget.charId,
            size: size,
            showLabel: false,
            tapToPlay: false,
          ),
          if (widget.compact)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                phoneme,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
            )
          else ...<Widget>[
            const SizedBox(width: 8),
            SizedBox(
              width: textWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    phoneme,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '例词 ${phonemeKeyword(phoneme)}',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    phonemeHint(phoneme),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.3,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

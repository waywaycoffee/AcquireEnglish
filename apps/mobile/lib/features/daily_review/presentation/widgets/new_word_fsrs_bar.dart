import 'package:flutter/material.dart';
import 'package:fsrs/fsrs.dart' as fsrs;

import '../../../shared/presentation/pad/app_design_tokens.dart';

/// FSRS self-grade row shared by 认 (new-word pipeline) and 锁屏背词.
///
/// Labels follow `design/exports/new-word-pipeline-v2/01_recognize_jingjiang`.
class NewWordFsrsBar extends StatelessWidget {
  const NewWordFsrsBar({
    required this.onRate,
    this.hints = const <fsrs.Rating, String>{},
    this.enabled = true,
    super.key,
  });

  final ValueChanged<fsrs.Rating> onRate;

  /// Optional "next review" caption per rating (e.g. `约 3 天后`).
  final Map<fsrs.Rating, String> hints;
  final bool enabled;

  static const List<(fsrs.Rating, String, String, Color)> _options =
      <(fsrs.Rating, String, String, Color)>[
    (fsrs.Rating.again, '忘记', '再次学习', Color(0xFFE53935)),
    (fsrs.Rating.hard, '模糊', '稍后再见', Color(0xFFFFB300)),
    (fsrs.Rating.good, '记得', '正常间隔', Color(0xFF2E9E5B)),
    (fsrs.Rating.easy, '掌握', '拉长间隔', Color(0xFF1CB0F6)),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < _options.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Material(
              color: _options[i].$4.withValues(alpha: enabled ? 0.92 : 0.4),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key('new-word-rate-${_options[i].$1.name}'),
                borderRadius: BorderRadius.circular(14),
                onTap: enabled ? () => onRate(_options[i].$1) : null,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                  child: Column(
                    children: <Widget>[
                      Text(
                        _options[i].$2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFFFFFFFF),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hints[_options[i].$1] ?? _options[i].$3,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFFFFFFF).withValues(alpha: 0.88),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Human delay label for FSRS preview chips (`约 3 天后`).
String formatFsrsDelay(DateTime due, DateTime now) {
  final int seconds = due.difference(now).inSeconds;
  if (seconds < 60) return '不到 1 分钟';
  if (seconds < 3600) return '约 ${(seconds / 60).ceil()} 分钟后';
  if (seconds < 86400) return '约 ${(seconds / 3600).ceil()} 小时后';
  return '约 ${(seconds / 86400).ceil()} 天后';
}

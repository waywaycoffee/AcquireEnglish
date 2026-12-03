import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

const String kExamContentFontSizeKey = 'exam_content_font_size_v1';
const double kExamContentFontSizeDefault = 16;
const double kExamContentFontSizeMin = 14;
const double kExamContentFontSizeMax = 24;
const double kExamContentFontSizeStep = 2;

double clampExamContentFontSize(double value) {
  final double stepped =
      (value / kExamContentFontSizeStep).round() * kExamContentFontSizeStep;
  return stepped.clamp(kExamContentFontSizeMin, kExamContentFontSizeMax);
}

class ExamContentFontNotifier extends Notifier<double> {
  @override
  double build() {
    if (!Hive.isBoxOpen('prefs')) return kExamContentFontSizeDefault;
    final String? raw = Hive.box<String>('prefs').get(kExamContentFontSizeKey);
    if (raw == null || raw.isEmpty) return kExamContentFontSizeDefault;
    return clampExamContentFontSize(
      double.tryParse(raw) ?? kExamContentFontSizeDefault,
    );
  }

  Future<void> setSize(double value) async {
    final double next = clampExamContentFontSize(value);
    if (next == state) return;
    state = next;
    if (!Hive.isBoxOpen('prefs')) return;
    await Hive.box<String>('prefs').put(kExamContentFontSizeKey, next.toString());
  }

  Future<void> decrease() => setSize(state - kExamContentFontSizeStep);

  Future<void> increase() => setSize(state + kExamContentFontSizeStep);
}

final NotifierProvider<ExamContentFontNotifier, double>
    examContentFontSizeProvider =
    NotifierProvider<ExamContentFontNotifier, double>(
  ExamContentFontNotifier.new,
);

/// Prompt / stem size (slightly larger than body).
double examPromptFontSize(double contentSize) => contentSize + 1;

/// Passage / script / option body size.
double examBodyFontSize(double contentSize) => contentSize;

/// Explain / evidence / tip size (slightly smaller).
double examMetaFontSize(double contentSize) =>
    (contentSize - 1).clamp(12, kExamContentFontSizeMax);

/// Compact A− / size / A+ controls for exam AppBars.
class ExamFontSizeControls extends ConsumerWidget {
  const ExamFontSizeControls({super.key, this.foreground});

  final Color? foreground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double size = ref.watch(examContentFontSizeProvider);
    final ExamContentFontNotifier notifier =
        ref.read(examContentFontSizeProvider.notifier);
    final Color? color = foreground ?? IconTheme.of(context).color;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          tooltip: '缩小字号',
          color: color,
          onPressed:
              size <= kExamContentFontSizeMin ? null : notifier.decrease,
          icon: const Icon(Icons.text_decrease_rounded),
          visualDensity: VisualDensity.compact,
        ),
        Text(
          '${size.toInt()}',
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        IconButton(
          tooltip: '放大字号',
          color: color,
          onPressed:
              size >= kExamContentFontSizeMax ? null : notifier.increase,
          icon: const Icon(Icons.text_increase_rounded),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}

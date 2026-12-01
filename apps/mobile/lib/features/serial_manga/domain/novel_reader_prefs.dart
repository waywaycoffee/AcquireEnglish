import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How target English lemmas are rendered inside Chinese narrative.
enum NovelInlineGlossMode {
  /// Replace Chinese with bare English (default): `剧烈的 dizzy 感觉`
  bareEnglish,

  /// Show English + Chinese gloss chip: `剧烈的 dizzy 晕眩的 感觉`
  englishWithGloss,
}

extension NovelInlineGlossModeX on NovelInlineGlossMode {
  String get storageValue => switch (this) {
        NovelInlineGlossMode.bareEnglish => 'bare',
        NovelInlineGlossMode.englishWithGloss => 'gloss',
      };

  String get label => switch (this) {
        NovelInlineGlossMode.bareEnglish => '英文替换（无翻译）',
        NovelInlineGlossMode.englishWithGloss => '英文+中文翻译',
      };

  static NovelInlineGlossMode fromStorage(String? raw) {
    if (raw == 'gloss' || raw == 'englishWithGloss') {
      return NovelInlineGlossMode.englishWithGloss;
    }
    return NovelInlineGlossMode.bareEnglish;
  }
}

class NovelReaderPrefs {
  const NovelReaderPrefs({
    this.glossMode = NovelInlineGlossMode.bareEnglish,
  });

  final NovelInlineGlossMode glossMode;

  NovelReaderPrefs copyWith({NovelInlineGlossMode? glossMode}) {
    return NovelReaderPrefs(glossMode: glossMode ?? this.glossMode);
  }
}

class NovelReaderPrefsNotifier extends Notifier<NovelReaderPrefs> {
  static const String _kGlossMode = 'novel_inline_gloss_mode_v1';

  @override
  NovelReaderPrefs build() {
    Future<void>.microtask(_load);
    return const NovelReaderPrefs();
  }

  Future<void> _load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    state = NovelReaderPrefs(
      glossMode: NovelInlineGlossModeX.fromStorage(prefs.getString(_kGlossMode)),
    );
  }

  Future<void> setGlossMode(NovelInlineGlossMode mode) async {
    state = state.copyWith(glossMode: mode);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGlossMode, mode.storageValue);
  }
}

final NotifierProvider<NovelReaderPrefsNotifier, NovelReaderPrefs>
    novelReaderPrefsProvider =
    NotifierProvider<NovelReaderPrefsNotifier, NovelReaderPrefs>(
  NovelReaderPrefsNotifier.new,
);

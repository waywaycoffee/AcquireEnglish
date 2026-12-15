import 'package:shared_preferences/shared_preferences.dart';

import 'digital_human_catalog.dart';

const String coachEnglishVoicePreference = 'coach_english_voice_v1';

typedef CoachEnglishVoice = ({String id, String name, String description});

const List<CoachEnglishVoice> coachEnglishVoices = <CoachEnglishVoice>[
  (
    id: 'qwen-audio-3.0-tts-flash-loongolivialin',
    name: 'Olivia Lin',
    description: '温柔知性 · 女声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loonglunawang',
    name: 'Luna Wang',
    description: '日常对话 · 女声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loongalexanderhu',
    name: 'Alexander Hu',
    description: '复古质感 · 男声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loongnorahu',
    name: 'Nora Hu',
    description: '活泼灵动 · 女声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loongadriangao',
    name: 'Adrian Gao',
    description: '沉稳大气 · 男声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loongjameszhao',
    name: 'James Zhao',
    description: '清晰播报 · 男声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loongryanma',
    name: 'Ryan Ma',
    description: '轻快潮流 · 男声 · 英音',
  ),
  (
    id: 'qwen-audio-3.0-tts-flash-loongivyhu',
    name: 'Ivy Hu',
    description: '自信从容 · 女声 · 英音',
  ),
];

/// Qwen-Audio 3.0 Flash system voices that natively speak Mandarin + English.
const List<CoachEnglishVoice> coachBilingualVoices = <CoachEnglishVoice>[
  (
    id: 'longanfengyue_v3.1',
    name: '龙安风悦 3.1',
    description: '自然亲切 · 女声 · 中英双语（推荐）',
  ),
  (id: 'longanlingxin_v3.1', name: '龙安灵心 3.1', description: '温柔细腻 · 女声 · 中英双语'),
  (id: 'longanhuan_v3.1', name: '龙安欢 3.1', description: '元气亲切 · 女声 · 中英双语'),
  (id: 'xunanchuan_v3.1', name: '许南川 3.1', description: '沉稳磁性 · 男声 · 中英双语（推荐）'),
  (id: 'longanfengyue', name: '龙安风悦 3.0 Flash', description: '自然亲切 · 女声 · 中英双语'),
  (id: 'longanxiaoxin', name: '龙安小昕', description: '亲切活泼 · 女声 · 中英双语'),
  (id: 'longanlingxi', name: '龙安灵希', description: '甜美轻快 · 女声 · 中英双语'),
  (id: 'longshu_v3.1', name: '龙书', description: '沉稳磁性 · 男声 · 中英双语'),
  (id: 'longxiaocheng_v3.1', name: '龙小诚', description: '磁性低音 · 男声 · 中英双语'),
  (id: 'longsanshu_v3.1', name: '龙三叔', description: '沉稳质感 · 男声 · 中英双语'),
  (id: 'longze_v3.1', name: '龙泽', description: '温暖自然 · 男声 · 中英双语'),
  (id: 'libai_v3.1', name: '李白', description: '诗仙长者 · 男声 · 中英双语'),
  (id: 'longanyang_v3.1', name: '龙安洋', description: '阳光大男孩 · 男声 · 中英双语'),
  (id: 'longanlufeng', name: '龙安鲁风', description: '明亮开朗 · 男声 · 中英双语'),
  (id: 'longanhuan_v3.6', name: '龙安欢', description: '元气陪伴 · 女声 · 中英双语'),
  (id: 'longpaopao_v3.6', name: '龙泡泡', description: '飞天泡泡 · 女童 · 中英双语'),
  (id: 'longjielidou_v3.6', name: '龙杰力豆', description: '天真男童 · 中英双语'),
  (id: 'longhuohuo_v3.6', name: '龙火火', description: '顽皮少年 · 中英双语'),
  (id: 'longchuanshu_v3.6', name: '龙川叔', description: '川普大叔 · 男声 · 中英双语'),
];

const List<CoachEnglishVoice> coachVoices = <CoachEnglishVoice>[
  ...coachBilingualVoices,
  ...coachEnglishVoices,
];

/// Legacy ids → the one id the server and reading packs use now.
const Map<String, String> coachVoiceAliases = <String, String>{
  'longanlingxi': 'longanlingxin_v3.1',
};

String normalizeCoachVoiceId(String? id) {
  final String voice = (id ?? '').trim();
  if (voice.isEmpty) return voice;
  return coachVoiceAliases[voice] ?? voice;
}

bool isBilingualCoachVoice(String? id) =>
    coachBilingualVoices.any((CoachEnglishVoice voice) => voice.id == id);

/// Default bilingual voice for an Asian-coded persona (gender + child aware).
String bilingualVoiceIdForPersona(DigitalHumanPersona persona) {
  if (persona.isChild) {
    return persona.isFemaleVoice ? 'longpaopao_v3.6' : 'longjielidou_v3.6';
  }
  return persona.isFemaleVoice ? 'longanfengyue_v3.1' : 'xunanchuan_v3.1';
}

/// One speaker for a lesson line.
///
/// English-only Qwen voices (Nora Hu 等) cannot hold Mandarin. A mixed line
/// such as「看着 couch」is then read by two timbres in one breath. Any Han
/// in the line, or a Chinese beat that continues into an English model
/// sentence, stays on the persona's bilingual voice.
String lessonSpeechVoice({
  required DigitalHumanPersona persona,
  required String text,
  bool sameSpeakerAsChinese = false,
}) {
  final String recommended =
      normalizeCoachVoiceId(persona.recommendedVoiceId).trim();
  final bool chinese = RegExp(r'[\u4e00-\u9fff]').hasMatch(text);
  if (chinese || sameSpeakerAsChinese) {
    if (isBilingualCoachVoice(recommended)) return recommended;
    return bilingualVoiceIdForPersona(persona);
  }
  if (recommended.isNotEmpty) return recommended;
  return bilingualVoiceIdForPersona(persona);
}

/// Voices offered in the picker: Asian personas stay on bilingual-only.
List<CoachEnglishVoice> coachVoicesForPersona(DigitalHumanPersona persona) =>
    persona.isAsianAppearance ? coachBilingualVoices : coachVoices;

// Reset Mia's previous voice once, while respecting future picker changes.
String coachVoicePreferenceKey(DigitalHumanPersona persona) =>
    persona.id == 'mia'
        ? '$coachEnglishVoicePreference:mia:flash30'
        : '$coachEnglishVoicePreference:${persona.id}';

Future<String?> readCoachVoicePreference(
  SharedPreferencesAsync prefs,
  DigitalHumanPersona persona,
) async {
  final String? saved =
      await prefs.getString(coachVoicePreferenceKey(persona)) ??
      (persona.recommendedVoiceId == null
          ? await prefs.getString(coachEnglishVoicePreference)
          : null);
  final List<CoachEnglishVoice> allowed = coachVoicesForPersona(persona);
  final String normalized = normalizeCoachVoiceId(saved);
  if (allowed.any((CoachEnglishVoice voice) => voice.id == normalized)) {
    return normalized;
  }
  // Drop stale English-only picks for Asian personas so bilingual defaults apply.
  return null;
}


/// Preview and conversation use the same explicit speaker, including overrides.
String coachPreviewVoice(DigitalHumanPersona persona, String? saved) {
  final voice = normalizeCoachVoiceId(saved);
  if (coachVoicesForPersona(persona).any((v) => v.id == voice)) return voice;
  return persona.recommendedVoiceId ?? persona.edgeVoiceEn;
}

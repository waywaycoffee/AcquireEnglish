import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../sync/data/acquire_api_client.dart';

/// Default Aliyun voice for English vocab / review cards.
///
/// Settings copy advertises Olivia Lin; CosyVoice bilingual narrators
/// (龙安风悦) sound off for single-word EN pronunciation.
const String kDefaultAliyunTtsVoice =
    'qwen-audio-3.0-tts-flash-loongolivialin';

/// Fallback when the utterance is primarily Chinese (gloss / 释义).
const String kDefaultAliyunTtsVoiceZh = 'longanfengyue';

final Provider<AliyunSpeechService> aliyunSpeechServiceProvider =
    Provider<AliyunSpeechService>((Ref ref) {
      return AliyunSpeechService(
        api: ref.watch(acquireApiClientProvider),
        isLoggedIn: ref.watch(authSessionProvider).isLoggedIn,
        voice: ref.watch(
          learningSettingsProvider.select(
            (LearningSettingsState s) => s.cloudTtsVoice,
          ),
        ),
      );
    });

bool cloudTtsTextLooksChinese(String text) {
  // Any Han → bilingual CosyVoice (covers pure 释义 and mixed "apple 苹果").
  return RegExp(r'[\u4e00-\u9fff]').hasMatch(text);
}

String resolveCloudTtsVoice({
  required String text,
  required String settingsVoice,
}) {
  final String trimmed = settingsVoice.trim();
  if (trimmed.isNotEmpty) return trimmed;
  return cloudTtsTextLooksChinese(text)
      ? kDefaultAliyunTtsVoiceZh
      : kDefaultAliyunTtsVoice;
}

/// Resolves Aliyun TTS audio URLs (cached on ECS `/media/reading/speech`).
class AliyunSpeechService {
  AliyunSpeechService({
    required this.api,
    required this.isLoggedIn,
    required this.voice,
  });

  final AcquireApiClient api;
  final bool isLoggedIn;
  final String voice;

  String get resolvedVoice {
    final String trimmed = voice.trim();
    return trimmed.isEmpty ? kDefaultAliyunTtsVoice : trimmed;
  }

  /// Pick a speaker for [text] when Settings has no explicit cloud voice.
  String resolvedVoiceForText(String text) =>
      resolveCloudTtsVoice(text: text, settingsVoice: voice);

  bool get isAvailable => isLoggedIn;

  /// Resolve a CosyVoice / Qwen-Audio MP3 URL (ECS disk cache + memory).
  ///
  /// Pass [voice] to use a digital-human persona voice (e.g. `longanfengyue`)
  /// instead of the Settings default.
  Future<String?> resolveAudioUrl(String text, {String? voice}) async {
    final String trimmed = text.trim();
    if (trimmed.isEmpty || !isAvailable) return null;
    final String speaker = (voice ?? '').trim().isNotEmpty
        ? voice!.trim()
        : resolvedVoiceForText(trimmed);
    try {
      return await api.readingSpeech(trimmed, speaker);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> fetchVoices() => api.readingVoices();
}

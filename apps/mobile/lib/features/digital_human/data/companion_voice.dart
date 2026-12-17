import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../settings/presentation/settings_provider.dart';
import 'coach_english_voices.dart';
import 'digital_human_catalog.dart';
import 'oral_coach_pipeline_client.dart';

final CompanionVoice companionVoice = CompanionVoice();
final Provider<CompanionVoice> companionVoiceProvider =
    Provider<CompanionVoice>((ref) => companionVoice);

/// Only a recording made with the chosen speaker may drive a teacher.
class CompanionVoice {
  CompanionVoice({
    OralCoachPipelineClient? client,
    Future<String?> Function(DigitalHumanPersona)? preference,
  }) : _client = client ?? OralCoachPipelineClient(),
       _preference =
           preference ??
           ((p) => readCoachVoicePreference(SharedPreferencesAsync(), p));

  final OralCoachPipelineClient _client;
  final Future<String?> Function(DigitalHumanPersona) _preference;
  final _clips =
      LinkedHashMap<(String, String, String, String), Future<String>>();

  // Bounded separately from the future cache. Replays use the same recording
  // and timing without storing audio or transcripts in persistent storage.
  final LinkedHashMap<String, Uint8List> _levels =
      LinkedHashMap<String, Uint8List>();

  Uint8List? envelopeFor(String url) => _levels[url];

  void _rememberEnvelope(String url, Uint8List rms) {
    _levels[url] = rms;
    if (_levels.length > 64) _levels.remove(_levels.keys.first);
  }

  /// Stay on one bilingual cloud speaker for both the explanation and
  /// English demonstration. A saved bilingual preference takes precedence.
  Future<String> resolveChineseLesson(LearningSettingsState settings, String text) async {
    final persona = settings.selectedDigitalHuman;
    final preferred = coachPreviewVoice(persona, await _preference(persona));
    return resolve(settings, text, selected: isBilingualCoachVoice(preferred)
        ? preferred : lessonSpeechVoice(persona: persona, text: text, sameSpeakerAsChinese: true));
  }

  Future<String?> cachedClip(LearningSettingsState settings, String text) async {
    final persona = settings.selectedDigitalHuman;
    final speaker = coachPreviewVoice(persona, await _preference(persona));
    return _clips[(settings.oralCoachPipelineUrl.trim(), persona.id, speaker, text.trim())];
  }

  Future<String> resolve(
    LearningSettingsState settings,
    String text, {
    String? selected,
  }) async {
    final persona = settings.selectedDigitalHuman;
    final base = settings.oralCoachPipelineUrl.trim();
    final spoken = text.trim();
    if (base.isEmpty || spoken.isEmpty)
      throw StateError('Missing teacher voice input');
    final saved = selected ?? await _preference(persona);
    final speaker = coachPreviewVoice(persona, saved);
    final key = (base, persona.id, speaker, spoken);
    final prior = _clips[key];
    if (prior != null) return prior;
    final pending = _fetch(base, persona.id, speaker, spoken);
    _clips[key] = pending;
    if (_clips.length > 64) _clips.remove(_clips.keys.first);
    try {
      return await pending;
    } catch (_) {
      if (identical(_clips[key], pending)) _clips.remove(key);
      rethrow;
    }
  }

  Future<String> _fetch(
    String base,
    String id,
    String speaker,
    String text,
  ) async {
    final hit = await _client.synthesizeSpeechWithProvider(
      rawBaseUrl: base,
      text: text,
      digitalHumanId: id,
      ttsVoice: speaker,
      language: isBilingualCoachVoice(speaker) ? 'zh' : 'en',
      latencyBudget: const Duration(seconds: 12),
      onEnvelope: id == 'mia' ? _rememberEnvelope : null,
    );
    if (hit == null || hit.url.isEmpty)
      throw StateError('Teacher audio unavailable');
    return hit.url;
  }
}

import 'package:common_learn_english/features/digital_human/data/coach_english_voices.dart';
import 'package:common_learn_english/features/digital_human/data/digital_human_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

DigitalHumanPersona _persona(String id) => digitalHumanCatalog.firstWhere(
      (DigitalHumanPersona persona) => persona.id == id,
    );

void main() {
  test('Emma keeps one bilingual voice when the line contains Chinese', () {
    final DigitalHumanPersona emma = _persona('emma');
    expect(
      lessonSpeechVoice(
        persona: emma,
        text: '看着眼前这些东西（couch），用自己的话跟我说一说。',
      ),
      'longanfengyue_v3.1',
    );
    expect(
      lessonSpeechVoice(
        persona: emma,
        text: 'Look at the couch.',
        sameSpeakerAsChinese: true,
      ),
      'longanfengyue_v3.1',
    );
  });

  test('English-only Emma lines stay on her English voice', () {
    expect(
      lessonSpeechVoice(persona: _persona('emma'), text: 'Look at the couch.'),
      'qwen-audio-3.0-tts-flash-loongnorahu',
    );
  });

  test('personas that are already bilingual do not change speaker', () {
    expect(
      lessonSpeechVoice(persona: _persona('mia'), text: '看着沙发，跟我说一说。'),
      'longanfengyue_v3.1',
    );
    expect(
      lessonSpeechVoice(persona: _persona('mia'), text: 'Hello!'),
      'longanfengyue_v3.1',
    );
    expect(normalizeCoachVoiceId('longanfengyue'), 'longanfengyue');
  });
}

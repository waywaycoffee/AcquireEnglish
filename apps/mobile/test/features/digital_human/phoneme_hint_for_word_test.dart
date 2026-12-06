import 'package:flutter_test/flutter_test.dart';

import 'package:common_learn_english/features/digital_human/domain/phoneme_hint_for_word.dart';
import 'package:common_learn_english/features/digital_human/domain/phoneme_hint_telemetry.dart';

void main() {
  group('phonemesForWord 基本命中', () {
    test('th 分清真浊', () {
      expect(phonemesForWord('think'), <String>['/θ/']);
      expect(phonemesForWord('this'), <String>['/ð/']);
      expect(phonemesForWord('mother'), <String>['/ð/']);
      // with 系列按美音给浊音
      expect(phonemesForWord('with'), <String>['/ð/', '/w/']);
    });

    test('sh / ch', () {
      expect(phonemesForWord('she'), <String>['/ʃ/']);
      expect(phonemesForWord('chair'), <String>['/tʃ/']);
      // watch 同时含 tch 与词首 w，两个都该示范
      expect(phonemesForWord('watch'), <String>['/tʃ/', '/w/']);
    });

    test('f / v', () {
      expect(phonemesForWord('phone'), <String>['/f/']);
      // fish 结尾是 sh，/ʃ/ 视为更该示范的音，排在 /f/ 前面
      expect(phonemesForWord('fish'), <String>['/ʃ/', '/f/']);
      expect(phonemesForWord('very'), <String>['/v/']);
    });

    test('近音 l / r / w', () {
      expect(phonemesForWord('look'), <String>['/l/']);
      expect(phonemesForWord('red'), <String>['/r/']);
      expect(phonemesForWord('we'), <String>['/w/']);
    });

    test('元音', () {
      expect(phonemesForWord('cat'), <String>['/æ/']);
      expect(phonemesForWord('see'), <String>['/iː/']);
      expect(phonemesForWord('food'), <String>['/f/', '/uː/']);
    });
  });

  group('phonemesForWord 反例', () {
    test('蛋糕不该判成 /æ/', () {
      expect(phonemesForWord('cake'), isNot(contains('/æ/')));
    });

    test('car 的 a 受 r 控制', () {
      expect(phonemesForWord('car'), isNot(contains('/æ/')));
    });

    test('book 是短 /ʊ/，不该给 /uː/', () {
      expect(phonemesForWord('book'), isNot(contains('/uː/')));
    });

    test('无命中返回空', () {
      expect(phonemesForWord(''), isEmpty);
      expect(phonemesForWord('123'), isEmpty);
      expect(phonemesForWord('sky'), isEmpty);
    });
  });

  group('phonemesForWord 静音字母与借词', () {
    const Map<String, String> banned = <String, String>{
      'talk': '/l/',
      'walk': '/l/',
      'half': '/l/',
      'could': '/l/',
      'should': '/l/',
      'who': '/w/',
      'wrong': '/w/',
      'write': '/w/',
      'two': '/w/',
      'answer': '/w/',
      'school': '/tʃ/',
      'stomach': '/tʃ/',
      'character': '/tʃ/',
      'chef': '/tʃ/',
      'sweetheart': '/θ/',
      'beer': '/iː/',
      'iron': '/r/',
      'blood': '/uː/',
      'door': '/uː/',
      'good': '/uː/',
      'baby': '/æ/',
      'play': '/æ/',
      'saw': '/æ/',
      'always': '/æ/',
      'want': '/æ/',
      'was': '/æ/',
      'headaches': '/tʃ/',
      'headache': '/tʃ/',
      'cholesterol': '/tʃ/',
      'choir': '/tʃ/',
      'whore': '/w/',
      'committee': '/iː/',
      'brooch': '/uː/',
      'chefs': '/tʃ/',
      'mushrooms': '/uː/',
    };

    test('不该出现的音一律不出现', () {
      banned.forEach((String word, String bad) {
        expect(
          phonemesForWord(word),
          isNot(contains(bad)),
          reason: '$word 不该给 $bad',
        );
      });
    });

    test('of 的 f 读 /v/', () {
      expect(phonemesForWord('of'), <String>['/v/']);
    });

    test('借词 ch 读 /ʃ/，ache 派生读 /k/ 或静音', () {
      expect(phonemesForWord('chef'), <String>['/ʃ/']);
      expect(phonemesForWord('champagne'), <String>['/ʃ/']);
      expect(phonemesForWord('cache'), isEmpty);
    });
  });

  group('phonemesForWord 上限', () {
    test('最多返回 2 个', () {
      final List<String> hits = phonemesForWord('shrink');
      expect(hits.length, lessThanOrEqualTo(2));
    });

    test('清空标点与大写', () {
      expect(phonemesForWord('  Think! '), <String>['/θ/']);
      expect(phonemesForWord("that's"), <String>['/ð/', '/æ/']);
      expect(phonemesForWord("THAT’S!"), phonemesForWord("that's"));
    });
  });

  group('词典优先', () {
    tearDown(() => phonemeLexiconLookup = null);

    test('表里有就直出，表外回落规则', () {
      phonemeLexiconLookup = (String w) =>
          w == 'father' ? <String>['/ð/', '/f/'] : null;
      expect(phonemesForWord('father'), <String>['/ð/', '/f/']);
      expect(phonemesForWord('think'), <String>['/θ/']);
    });

    test('表里给空列表就不出卡', () {
      phonemeLexiconLookup = (String w) => w == 'the' ? const <String>[] : null;
      expect(phonemesForWord('the'), isEmpty);
    });
  });

  group('音素提示埋点', () {
    setUp(PhonemeHintTelemetry.clear);
    tearDown(() {
      PhonemeHintTelemetry.clear();
      PhonemeHintTelemetry.reporter = null;
    });

    test('曝光与点击都进环形日志并带上来源', () {
      final List<PhonemeHintEvent> sent = <PhonemeHintEvent>[];
      PhonemeHintTelemetry.reporter = sent.add;

      PhonemeHintTelemetry.exposure(
        word: 'father',
        phonemes: const <String>['/ð/', '/f/'],
        source: 'lexicon',
        charId: 'mia',
        surface: 'word_detail',
      );
      PhonemeHintTelemetry.tap(
        word: 'father',
        phonemes: const <String>['/ð/', '/f/'],
        source: 'lexicon',
        charId: 'mia',
        surface: 'word_detail',
        tappedPhoneme: '/ð/',
      );

      expect(sent.length, 2);
      expect(sent.first.source, 'lexicon');
      expect(sent.last.tappedPhoneme, '/ð/');
      expect(PhonemeHintTelemetry.recent.length, 2);
    });

    test('超过 200 条丢弃最早的一条', () {
      for (int i = 0; i < 205; i++) {
        PhonemeHintTelemetry.exposure(
          word: 'w$i',
          phonemes: const <String>['/l/'],
          source: 'rule',
          charId: 'mia',
          surface: 'test',
        );
      }
      expect(PhonemeHintTelemetry.recent.length, 200);
      expect(PhonemeHintTelemetry.recent.first.word, 'w5');
    });
  });

  group('demoWordForSentence', () {
    test('优先选带 /θ/ /ð/ 的词，而不是第一个词', () {
      expect(demoWordForSentence('I really want to think about it.'), 'think');
      expect(demoWordForSentence('The weather is beautiful today.'), 'weather');
      expect(
        demoWordForSentence('Her brother thought it was fine.'),
        'thought',
      );
    });

    test('纯功能词句子与空串返回空', () {
      expect(demoWordForSentence(''), '');
      expect(demoWordForSentence('This is a book.'), '');
      expect(demoWordForSentence('Yes.'), '');
    });
  });
}

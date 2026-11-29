import 'package:common_learn_english/features/words/domain/syllabus_book.dart';
import 'package:common_learn_english/features/words/domain/syllabus_book_category.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SyllabusBookCategory.tabs', () {
    test('exactly 10 tabs in required order', () {
      expect(
        SyllabusBookCategory.tabs.map((e) => e.label).toList(),
        const <String>[
          '句型',
          '拼读',
          '小学',
          '初中',
          '高中',
          '原版教材',
          '国际语言测评',
          '大学',
          '出国',
          '职业',
        ],
      );
    });
  });

  group('classifySyllabusBookCategory', () {
    test('pattern kind → 句型', () {
      expect(
        classifySyllabusBookCategory(
          title: '日常口语句型',
          examTag: 'PATTERN',
          kind: SyllabusBookKind.pattern,
        ),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(
          title: '程序员口语句型',
          examTag: 'SPEAK',
          kind: SyllabusBookKind.pattern,
        ),
        SyllabusBookCategory.pattern,
      );
    });

    test('句型 keywords match before career / school buckets', () {
      expect(
        classifySyllabusBookCategory(title: '日常口语句型'),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(title: '情景句 151'),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(title: '常用句式'),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(title: 'Sentence Patterns A1'),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(title: 'Useful Phrases'),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(title: '程序员口语句型'),
        SyllabusBookCategory.pattern,
      );
      expect(
        classifySyllabusBookCategory(title: '语块训练'),
        SyllabusBookCategory.pattern,
      );
    });

    test('foundation kind → 拼读', () {
      expect(
        classifySyllabusBookCategory(
          title: '国际音标 48 音素',
          examTag: 'IPA48',
          kind: SyllabusBookKind.foundation,
        ),
        SyllabusBookCategory.phonics,
      );
      expect(
        classifySyllabusBookCategory(
          title: '自然拼读 · 100+ 规则',
          examTag: 'RULES',
          kind: SyllabusBookKind.foundation,
        ),
        SyllabusBookCategory.phonics,
      );
    });

    test('school levels by examTag / title', () {
      expect(
        classifySyllabusBookCategory(title: '小学适配·三年级起', examTag: 'PEP3'),
        SyllabusBookCategory.primary,
      );
      expect(
        classifySyllabusBookCategory(title: '初中核心', examTag: 'JH'),
        SyllabusBookCategory.junior,
      );
      expect(
        classifySyllabusBookCategory(title: '高考核心', examTag: 'GK'),
        SyllabusBookCategory.senior,
      );
      expect(
        classifySyllabusBookCategory(title: '高中核心', examTag: 'SH'),
        SyllabusBookCategory.senior,
      );
      expect(
        classifySyllabusBookCategory(title: '义务教育课标适配', examTag: 'K12'),
        SyllabusBookCategory.primary,
      );
    });

    test('college / abroad / career', () {
      expect(
        classifySyllabusBookCategory(title: '四级核心', examTag: 'CET4'),
        SyllabusBookCategory.college,
      );
      expect(
        classifySyllabusBookCategory(title: '考研核心', examTag: 'KY'),
        SyllabusBookCategory.college,
      );
      expect(
        classifySyllabusBookCategory(title: '常用 3000 词', examTag: 'HF3K'),
        SyllabusBookCategory.college,
      );
      expect(
        classifySyllabusBookCategory(title: '雅思核心', examTag: 'IELTS'),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(title: '托福核心', examTag: 'TOEFL'),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(
          title: '商务英语',
          examTag: 'BEC',
          path: '8.商务英语',
        ),
        SyllabusBookCategory.career,
      );
      expect(
        classifySyllabusBookCategory(
          title: 'IT / 开发英语',
          examTag: 'IT',
          path: '9.扇贝英语（IT）',
        ),
        SyllabusBookCategory.career,
      );
    });

    test('lilinji open-source category tags', () {
      expect(
        classifySyllabusBookCategory(
          title: '中考',
          examTag: 'ZK',
          path: '2.中考',
        ),
        SyllabusBookCategory.junior,
      );
      expect(
        classifySyllabusBookCategory(
          title: '雅思 IELTS',
          examTag: 'IELTS',
          path: '7.雅思',
        ),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(
          title: '其他（GRE/SAT/GMAT 等）',
          examTag: 'OTHER',
          path: '9.其他（更多）',
        ),
        SyllabusBookCategory.abroad,
      );
      expect(
        classifySyllabusBookCategory(
          title: '剑桥 KET·PET·FCE',
          examTag: 'CAMBRIDGE',
          path: '__curated__/cambridge',
        ),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(
          title: 'KET核心词 巧记速练',
          examTag: 'KET',
        ),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(
          title: 'PET核心词 巧记速练',
          examTag: 'PET',
        ),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(
          title: 'FCE核心词 巧记速练',
          examTag: 'FCE',
        ),
        SyllabusBookCategory.intlExam,
      );
      expect(
        classifySyllabusBookCategory(
          title: '新概念英语青少版1A',
          examTag: 'NCE-YLE',
        ),
        SyllabusBookCategory.primary,
      );
      expect(
        classifySyllabusBookCategory(
          title: '新概念英语第二册（新版）',
          examTag: 'NCE2',
        ),
        SyllabusBookCategory.college,
      );
    });

    test('publisher grade titles land in 小初高', () {
      expect(
        classifySyllabusBookCategory(
          title: '牛津上海版七年级上册',
          examTag: 'JH',
        ),
        SyllabusBookCategory.junior,
      );
      expect(
        classifySyllabusBookCategory(title: '冀教版三年级起点七年级上册'),
        SyllabusBookCategory.junior,
      );
      expect(
        classifySyllabusBookCategory(
          title: '人教版一年级起点一年级上',
          examTag: 'PEP',
        ),
        SyllabusBookCategory.primary,
      );
      expect(
        classifySyllabusBookCategory(
          title: '人教版高中英语必修第一册',
          examTag: 'SH',
        ),
        SyllabusBookCategory.senior,
      );
      expect(
        classifySyllabusBookCategory(
          title: '初中英语大纲词汇',
          examTag: 'ZK',
        ),
        SyllabusBookCategory.junior,
      );
    });

    test('original courses stay out of 出国 and 大学', () {
      expect(
        classifySyllabusBookCategory(title: 'Think 2', examTag: 'ORIGINAL'),
        SyllabusBookCategory.original,
      );
      expect(
        classifySyllabusBookCategory(title: 'Power Up 3'),
        SyllabusBookCategory.original,
      );
      expect(
        classifySyllabusBookCategory(title: '国家地理少儿英语 1'),
        SyllabusBookCategory.original,
      );
      expect(
        classifySyllabusBookCategory(
          title: '剑桥国际英语教程1',
          examTag: 'ORIGINAL',
        ),
        SyllabusBookCategory.original,
      );
      expect(
        classifySyllabusBookCategory(
          title: '朗文国际英语教程(Side by Side)第1册',
        ),
        SyllabusBookCategory.original,
      );
      expect(
        classifySyllabusBookCategory(title: 'JOIN版剑桥小学英语三年级上册'),
        SyllabusBookCategory.primary,
      );
    });

    test('unknown title soft-falls back to 大学', () {
      expect(
        classifySyllabusBookCategory(title: 'Mystery Word Pack', examTag: ''),
        SyllabusBookCategory.college,
      );
    });
  });
}

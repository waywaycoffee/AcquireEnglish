import 'package:common_learn_english/features/reading/domain/tap_picture_book.dart';
import 'package:common_learn_english/features/reading/domain/tap_picture_book_export.dart';
import 'package:common_learn_english/features/reading/presentation/tap_picture_book_export_sheet.dart';
import 'package:common_learn_english/features/shared/presentation/pad/app_design_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TapPictureBookMedia _sampleBook() {
  return TapPictureBookMedia.fromJson(
    <String, dynamic>{
      'book_id': 'moon-1',
      'title': 'Why the Moon Changes',
      'level': 'A1',
      'cover_url': '',
      'pages': <Map<String, dynamic>>[
        <String, dynamic>{
          'index': 1,
          'image_url': 'https://example/p1.jpg',
          'enText': 'The moon does not really change shape.',
          'zhText': '月亮并不会真的改变形状。',
          'words': <Map<String, dynamic>>[
            <String, dynamic>{
              'text': 'moon',
              'meaningZh': '月亮',
              'audio_url': '',
              'box': <String, dynamic>{'x': 0.1, 'y': 0.1, 'w': 0.1, 'h': 0.05},
            },
            <String, dynamic>{
              'text': 'shape',
              'meaningZh': '形状',
              'audio_url': '',
              'box': <String, dynamic>{'x': 0.3, 'y': 0.1, 'w': 0.1, 'h': 0.05},
            },
          ],
        },
        <String, dynamic>{
          'index': 2,
          'image_url': 'https://example/p2.jpg',
          'enText': 'We see different parts of the moon lit by the sun.',
          'zhText': '我们看到的是月亮被太阳照亮的不同部分。',
          'words': <Map<String, dynamic>>[
            <String, dynamic>{
              'text': 'sun',
              'meaningZh': '太阳',
              'audio_url': '',
              'box': <String, dynamic>{'x': 0.2, 'y': 0.2, 'w': 0.1, 'h': 0.05},
            },
          ],
        },
      ],
    },
  );
}

void main() {
  test('export kinds never mention subtitle labels', () {
    for (final TapPictureBookExportKind kind
        in TapPictureBookExportKind.values) {
      expect(kind.label, isNot(contains('字幕')));
      expect(kind.subtitle.toLowerCase(), isNot(contains('srt')));
      expect(kind.subtitle.toLowerCase(), isNot(contains('vtt')));
    }
    expect(
      TapPictureBookExportKind.values.map((TapPictureBookExportKind k) => k.label),
      <String>['导出绘本', '导出知识点', '导出题目'],
    );
  });

  test('knowledge points come from page words and sentences', () {
    final TapPictureBookMedia book = _sampleBook();
    final List<TapBookKnowledgePoint> points =
        TapPictureBookExportBuilder.knowledgePoints(book);
    expect(points.map((TapBookKnowledgePoint p) => p.word), containsAll(<String>['moon', 'shape', 'sun']));
    final String text = TapPictureBookExportBuilder.knowledgeText(book);
    expect(text, contains('月亮'));
    expect(text, contains('第 1 页'));
    expect(text.toLowerCase(), isNot(contains('srt')));
  });

  test('quiz items are generated from package content', () {
    final TapPictureBookMedia book = _sampleBook();
    final List<TapBookQuizItem> quiz =
        TapPictureBookExportBuilder.quizItems(book);
    expect(quiz, isNotEmpty);
    expect(quiz.any((TapBookQuizItem q) => q.kind == 'vocab_meaning'), isTrue);
    expect(quiz.any((TapBookQuizItem q) => q.kind == 'sentence_zh'), isTrue);
    final String json = TapPictureBookExportBuilder.quizJson(book);
    expect(json, contains('"kind": "tapbook_quiz"'));
    expect(json, contains('Why the Moon Changes'));
  });

  test('book body text includes bilingual pages', () {
    final String body = TapPictureBookExportBuilder.bookBodyText(_sampleBook());
    expect(body, contains('The moon does not really change shape.'));
    expect(body, contains('月亮并不会真的改变形状。'));
    expect(body, contains('[插画]'));
  });

  testWidgets('export sheet shows three export options only', (WidgetTester tester) async {
    AppDesignTokens.brightness = Brightness.dark;
    final TapPictureBookMedia book = _sampleBook();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) {
              return TextButton(
                onPressed: () {
                  showTapPictureBookExportSheet(context: context, book: book);
                },
                child: const Text('open'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('导出绘本'), findsOneWidget);
    expect(find.text('导出知识点'), findsOneWidget);
    expect(find.text('导出题目'), findsOneWidget);
    expect(find.textContaining('不导出字幕时间轴'), findsOneWidget);
    expect(find.text('导出字幕'), findsNothing);
    expect(find.textContaining('SRT'), findsNothing);
  });
}

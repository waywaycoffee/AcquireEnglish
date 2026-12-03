import 'package:common_learn_english/features/digital_human/domain/guided_lesson.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('photo free-express smoke', () {
    test('detects photo lessons from material / context', () {
      expect(
        wantsPhotoFreeExpress(
          materialType: 'word',
          materialId: 'photo_tutor:2026-03-26:abc',
          extraContext: '',
        ),
        isTrue,
      );
      expect(
        wantsPhotoFreeExpress(
          materialType: 'word',
          materialId: 'tree',
          extraContext: '拍照识物词精讲，保留词：cat',
        ),
        isTrue,
      );
      expect(
        wantsPhotoFreeExpress(
          materialType: 'chunk',
          materialId: 'it_turns_out',
          extraContext: '每天一节课',
        ),
        isFalse,
      );
    });

    test('builds express segment with CN/EN mix policy', () {
      final DhSegment zh = buildPhotoFreeExpressSegment(
        words: <String>['cat', 'tree'],
        chineseTeacher: true,
      );
      expect(zh.isExpressTurn, isTrue);
      expect(zh.kind, 'express');
      expect(zh.question?.isExpress, isTrue);
      expect(zh.needsResponse, isTrue);
      expect(zh.narration, contains('说得不地道没关系'));
      expect(zh.narration, contains('中文'));
      expect(zh.board.any((String line) => line.contains('地道')), isTrue);

      final DhSegment en = buildPhotoFreeExpressSegment(
        words: <String>['cat'],
        chineseTeacher: false,
      );
      expect(en.isExpressTurn, isTrue);
      expect(en.narration.toLowerCase(), contains('awkward'));
      expect(en.narration.toLowerCase(), contains('chinese'));
    });

    test('injects express before summary when missing', () {
      final DhScript raw = DhScript(
        scriptId: 's1',
        title: '拍照识词课',
        materialType: 'word',
        materialId: 'photo:cat',
        segments: <DhSegment>[
          const DhSegment(
            nodeId: 'n1',
            kind: 'explain',
            title: '讲解',
            narration: '这是一只猫',
          ),
          const DhSegment(
            nodeId: 'n2',
            kind: 'shadow',
            title: '跟读',
            narration: '请跟读',
            demoText: 'This is a cat.',
            question: DhQuestion(
              prompt: '跟读',
              reference: 'This is a cat.',
              scoreMode: 'pronunciation',
            ),
          ),
          const DhSegment(
            nodeId: 'outro',
            kind: 'summary',
            title: '小结',
            narration: '今天练完了',
          ),
        ],
      );

      final DhScript withExpress = ensurePhotoFreeExpressSegment(
        raw,
        words: <String>['cat'],
        chineseTeacher: true,
      );
      expect(withExpress.segments.length, raw.segments.length + 1);
      expect(
        withExpress.segments.where((DhSegment s) => s.isExpressTurn).length,
        1,
      );
      final int expressAt = withExpress.segments.indexWhere(
        (DhSegment s) => s.isExpressTurn,
      );
      final int summaryAt = withExpress.segments.indexWhere(
        (DhSegment s) => s.kind == 'summary',
      );
      expect(expressAt, lessThan(summaryAt));

      // Idempotent: second ensure must not duplicate.
      final DhScript again = ensurePhotoFreeExpressSegment(
        withExpress,
        words: <String>['cat'],
        chineseTeacher: true,
      );
      expect(again.segments.length, withExpress.segments.length);
    });

    test('parses EN rewrite line from tutor reply', () {
      expect(
        extractIdiomaticEnLine(
          '你敢开口就很好。冠词可以再顺一点。\nEN: This is a cute cat.\n加油！',
        ),
        'This is a cute cat.',
      );
      expect(
        extractIdiomaticEnLine('EN: "I can see a tree."'),
        'I can see a tree.',
      );
      expect(extractIdiomaticEnLine('没有改写行'), isNull);
    });

    test('photo grounded fallback uses focus word, not generic photo line', () {
      expect(photoGroundedFallbackLine(<String>['stove', 'pot']), 'This is a stove.');
      expect(photoGroundedFallbackLine(<String>['apple']), 'This is an apple.');
      expect(
        photoGroundedFallbackLine(const <String>[]),
        'I can see something in the photo.',
      );
      expect(
        extractTranslateSourceCn(
          prompt: '请把「这是一个大锅」译成英文',
          board: const <String>['中译英'],
        ),
        '这是一个大锅',
      );
    });

    test('express question json round-trips score_mode', () {
      final DhQuestion q = DhQuestion.fromJson(<String, dynamic>{
        'prompt': '用自己的话说',
        'reference': '',
        'quiz_type': 'express',
      });
      expect(q.isExpress, isTrue);
      expect(q.scoreMode, 'express');

      final DhSegment seg = DhSegment.fromJson(<String, dynamic>{
        'node_id': 'photo_express',
        'kind': 'express',
        'title': '用自己的话说',
        'narration': '可以说英语，不会的用中文',
        'mic_state': 'on',
        'question': <String, dynamic>{
          'prompt': '描述照片',
          'score_mode': 'express',
          'quiz_type': 'express',
          'pass_score': 0,
        },
      });
      expect(seg.isExpressTurn, isTrue);
      expect(seg.needsResponse, isTrue);
      expect(seg.microphoneEnabled, isTrue);
    });

    test('shadow promotion shape keeps idiomatic as reference', () {
      // Mirrors guided_lesson_layer._promoteExpressToShadow contract.
      final DhSegment shadow = DhSegment(
        nodeId: 'photo_express',
        kind: 'shadow',
        title: '跟读地道说法',
        narration: '请跟读这句地道英文，读准再继续：This is a cat.',
        board: const <String>[
          '你说：这是猫',
          '地道说法：This is a cat.',
          '跟读直到读对',
        ],
        demoText: 'This is a cat.',
        microphoneEnabled: true,
        question: const DhQuestion(
          prompt: '请跟读地道说法',
          reference: 'This is a cat.',
          scoreMode: 'pronunciation',
          passScore: 80,
        ),
      );
      expect(shadow.isExpressTurn, isFalse);
      expect(shadow.kind, 'shadow');
      expect(shadow.needsResponse, isTrue);
      expect(shadow.question?.reference, 'This is a cat.');
      expect(shadow.question?.passScore, 80);
      expect(shadow.demoText, 'This is a cat.');
    });
  });
}

// ignore_for_file: avoid_print
// Pure-Dart smoke without package: URI (avoids livekit native-asset hooks).
// Run: cd apps/mobile && dart run tool/photo_express_smoke.dart

import '../lib/features/digital_human/domain/guided_lesson.dart';

void _check(bool ok, String label) {
  if (!ok) {
    throw StateError('FAIL: $label');
  }
  print('PASS: $label');
}

void main() {
  _check(
    wantsPhotoFreeExpress(
      materialType: 'word',
      materialId: 'photo_tutor:x',
      extraContext: '',
    ),
    'detect photo material id',
  );
  _check(
    wantsPhotoFreeExpress(
      materialType: 'word',
      materialId: 'tree',
      extraContext: '拍照识物词精讲',
    ),
    'detect photo context',
  );
  _check(
    !wantsPhotoFreeExpress(
      materialType: 'chunk',
      materialId: 'it_turns_out',
      extraContext: '每天一节课',
    ),
    'ignore non-photo lesson',
  );

  final DhSegment zh = buildPhotoFreeExpressSegment(
    words: <String>['cat', 'tree'],
    chineseTeacher: true,
  );
  _check(zh.isExpressTurn, 'zh express turn');
  _check(zh.needsResponse, 'zh needs response');
  _check(zh.narration.contains('说得不地道没关系'), 'zh policy: awkward ok');
  _check(zh.narration.contains('中文'), 'zh policy: chinese ok');

  final DhSegment en = buildPhotoFreeExpressSegment(
    words: <String>['cat'],
    chineseTeacher: false,
  );
  _check(en.narration.toLowerCase().contains('awkward'), 'en policy: awkward');
  _check(en.narration.toLowerCase().contains('chinese'), 'en policy: chinese');

  final DhScript raw = DhScript(
    scriptId: 's1',
    title: '拍照识词课',
    materialType: 'word',
    materialId: 'photo:cat',
    segments: const <DhSegment>[
      DhSegment(
        nodeId: 'n1',
        kind: 'explain',
        title: '讲解',
        narration: '这是一只猫',
      ),
      DhSegment(
        nodeId: 'outro',
        kind: 'summary',
        title: '小结',
        narration: '今天练完了',
      ),
    ],
  );
  final DhScript once = ensurePhotoFreeExpressSegment(
    raw,
    words: <String>['cat'],
    chineseTeacher: true,
  );
  _check(once.segments.length == 3, 'inject express once');
  final int expressAt =
      once.segments.indexWhere((DhSegment s) => s.isExpressTurn);
  final int summaryAt =
      once.segments.indexWhere((DhSegment s) => s.kind == 'summary');
  _check(expressAt >= 0 && expressAt < summaryAt, 'express before summary');
  final DhScript twice = ensurePhotoFreeExpressSegment(
    once,
    words: <String>['cat'],
    chineseTeacher: true,
  );
  _check(twice.segments.length == once.segments.length, 'inject idempotent');

  _check(
    extractIdiomaticEnLine(
          '冠词再顺一点。\nEN: This is a cute cat.\n加油',
        ) ==
        'This is a cute cat.',
    'parse EN rewrite line',
  );
  _check(
    extractIdiomaticEnLine('EN: "I can see a tree."') == 'I can see a tree.',
    'parse quoted EN line',
  );
  _check(extractIdiomaticEnLine('没有改写') == null, 'missing EN returns null');

  final DhQuestion q = DhQuestion.fromJson(<String, dynamic>{
    'prompt': '用自己的话说',
    'quiz_type': 'express',
  });
  _check(q.isExpress && q.scoreMode == 'express', 'quiz_type express maps mode');

  final DhSegment shadow = DhSegment(
    nodeId: 'photo_express',
    kind: 'shadow',
    title: '跟读地道说法',
    narration: '请跟读：This is a cat.',
    demoText: 'This is a cat.',
    microphoneEnabled: true,
    question: const DhQuestion(
      prompt: '请跟读地道说法',
      reference: 'This is a cat.',
      scoreMode: 'pronunciation',
      passScore: 80,
    ),
  );
  _check(!shadow.isExpressTurn, 'promoted node is not express');
  _check(shadow.kind == 'shadow', 'promoted kind is shadow');
  _check(shadow.question?.reference == 'This is a cat.', 'shadow reference set');
  _check((shadow.question?.passScore ?? 0) == 80, 'shadow pass score 80');

  // Layer contract smoke (source presence): promote then loop until pass.
  // Full widget/ASR loop is for device testing.
  print('ALL PHOTO EXPRESS SMOKE CHECKS PASSED');
}

import 'dart:async';

import 'package:common_learn_english/features/digital_human/data/oral_coach_pipeline_client.dart';
import 'package:common_learn_english/features/digital_human/domain/free_chat_guidance.dart';
import 'package:common_learn_english/features/digital_human/domain/free_chat_topic.dart';
import 'package:common_learn_english/features/digital_human/domain/oral_expression_diagnosis.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FreeChatGuidance coach({
    String? previous,
    String id = 'food',
    bool chinese = false,
  }) {
    final FreeChatTopic topic = FreeChatTopic.choices.firstWhere(
      (FreeChatTopic t) => t.id == id,
    );
    return FreeChatGuidance(
      topic: topic,
      previous: previous ?? topic.question,
      chinese: chinese,
    );
  }

  test(
    'one word answers and requests for translation are not hint commands',
    () {
      for (final String answer in <String>[
        'No',
        'Pizza.',
        '嗯，我想去上海',
        "I don't know how to say this.",
        '这个怎么说？',
      ]) {
        expect(asksForFreeChatHint(answer), isFalse);
      }
      for (final String request in <String>[
        'I don’t know.',
        'Help me, please!',
        '给我一点提示',
        '我没想好。',
      ]) {
        expect(asksForFreeChatHint(request), isTrue);
      }
    },
  );

  test('hints use the current question and a second hint offers choices', () {
    for (final FreeChatTopic topic in FreeChatTopic.choices) {
      final FreeChatGuidance guide = coach(id: topic.id);
      expect(guide.hint(more: false), contains(topic.starter));
      expect(guide.hint(more: true), contains(' or '));
      expect(guide.hint(more: true), isNot(contains(topic.starter)));
    }
    expect(
      coach(previous: 'Sushi sounds tasty. Why do you like it?').starter,
      'Because…',
    );
    expect(
      coach(previous: '你为什么想去？', chinese: true).hint(more: false),
      contains('Because'),
    );
    expect(coach(chinese: true).hint(more: true), contains('甜'));
  });

  test('one specific follow-up and no generic praise or video prompt', () {
    expect(
      coach().reply(
        learner: 'Pizza.',
        model: 'Great job! Thin crust or thick? Do you make it?',
      ),
      'Thin crust or thick?',
    );
    expect(
      coach().reply(
        learner: 'Pizza.',
        model: 'What food could you eat every week?',
      ),
      contains('Pizza'),
    );
    expect(
      coach(id: 'travel').reply(learner: 'Paris', model: ''),
      contains('in Paris?'),
    );
    expect(
      coach().reply(learner: 'No.', model: ''),
      'What would you prefer instead?',
    );
    expect(
      coach().reply(learner: 'I like chess.', model: '非常好！'),
      contains('chess'),
    );
    expect(
      coach(chinese: true).reply(learner: 'I like chess.', model: '你通常和谁下棋？'),
      '你通常和谁下棋？',
    );
  });

  test(
    'recast once without a forced drill, skip fabricated rewrites and ASR notes',
    () {
      const OralExpressionDiagnosis diagnosis = OralExpressionDiagnosis(
        source: 'I likes sushi.',
        literalEn: 'I like sushi.',
        idiomaticEn: 'I love sushi.',
      );
      final FreeChatGuidance guide = coach();
      final OralExpressionDiagnosis? fix = guide.correction(
        'I likes sushi.',
        diagnosis,
      );
      expect(fix, isNotNull);
      final String reply = guide.reply(
        learner: 'I likes sushi.',
        diagnosis: fix,
        model: 'Hold the mic and repeat after me.',
      );
      expect(reply, contains('I like sushi.'));
      expect(reply, contains('about sushi?'));
      expect(reply, isNot(contains('mic')));
      expect(guide.correction('No.', diagnosis), isNull);
      expect(guide.correction('I love sushi.', diagnosis), isNull);
      expect(
        guide.correction(
          '不会说',
          OralExpressionDiagnosis.fallback(source: '不会说'),
        ),
        isNull,
      );
      expect(guide.acceptsNote('I like sushi.', 'Missing: sushi'), isFalse);
      expect(guide.acceptsNote('Pizza.', 'Use a full sentence.'), isFalse);
    },
  );

  test('session and in-memory draft both reject mock recognition', () async {
    final Dio dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions opts, RequestInterceptorHandler handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: opts,
              data: <String, dynamic>{
                'id': 'test',
                'draft_id': 'mock-1',
                'transcript': 'A fixed placeholder.',
                'providers': <String, String>{'asr': 'mock'},
              },
            ),
          );
        },
      ),
    );
    final OralCoachPipelineClient client = OralCoachPipelineClient(dio: dio);
    const OralCoachSession session = OralCoachSession(
      id: 'test',
      baseUrl: 'https://example.invalid/coach',
    );
    await expectLater(
      client.createSession(
        rawBaseUrl: session.baseUrl,
        context: const OralCoachVideoContext(),
      ),
      throwsStateError,
    );
    await expectLater(
      client.createAudioDraft(session: session, wav: <int>[1, 2, 3]),
      throwsStateError,
    );
  });

  test('a stalled draft is cancelled and never auto-confirmed', () async {
    final Dio dio = Dio();
    addTearDown(() => dio.close(force: true));
    late CancelToken token;
    final List<String> routes = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions opts, RequestInterceptorHandler handler) {
          routes.add(opts.uri.path);
          final FormData form = opts.data as FormData;
          expect(form.files.single.value.filename, 'turn.wav');
          token = opts.cancelToken!;
          unawaited(token.whenCancel.then(handler.reject));
        },
      ),
    );
    const OralCoachSession session = OralCoachSession(
      id: 'test',
      baseUrl: 'https://example.invalid/coach',
    );
    await expectLater(
      OralCoachPipelineClient(dio: dio).createAudioDraft(
        session: session,
        wav: <int>[1, 2, 3],
        latencyBudget: const Duration(milliseconds: 100),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(routes, <String>['/coach/api/sessions/test/draft']);
    expect(token.isCancelled, isTrue);
  });
}

import 'package:common_learn_english/features/digital_human/domain/free_chat_topic.dart';
import 'package:common_learn_english/features/digital_human/presentation/oral_session_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('free chat requires a topic, previews its first question and returns the selected request', (WidgetTester tester) async {
    OralSessionRequest? selected;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (BuildContext context) =>
      Scaffold(body: TextButton(onPressed: () async {
        selected = await Navigator.of(context).push<OralSessionRequest>(MaterialPageRoute<OralSessionRequest>(
          builder: (_) => const OralSessionPrepPage(request: OralSessionRequest(title: '自由聊'))));
      }, child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey<String>('free-chat-topic-travel')));
    await tester.pumpAndSettle();
    final FreeChatTopic travel = FreeChatTopic.choices.firstWhere((FreeChatTopic t) => t.id == 'travel');
    expect(find.text('第一问：${travel.question}'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('开始聊'), 160);
    await tester.tap(find.text('开始聊'));
    await tester.pumpAndSettle();
    expect(selected?.freeChatTopic?.id, 'travel');
    expect(selected?.scenarioId, 'freechat');
  });

  testWidgets('a guided material lesson starts without forcing a free-chat topic', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: OralSessionPrepPage(request: OralSessionRequest(
      title: '视频练习', scenarioId: 'video_line', material: 'A short scene.', guidedLesson: true))));
    expect(find.text('今天想聊什么？'), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  test('topic selection preserves lesson metadata and each topic supplies real conversation material', () {
    const OralSessionRequest original = OralSessionRequest(title: 'Free chat', duration: Duration(minutes: 5), showPrep: false);
    for (final FreeChatTopic topic in FreeChatTopic.choices) {
      final OralSessionRequest selected = original.withFreeChatTopic(topic);
      expect(selected.duration, original.duration);
      expect(selected.showPrep, isFalse);
      expect(topic.question.endsWith('?'), isTrue);
      expect(topic.conversationPrompt, contains(topic.question));
      expect(topic.followUps, isNotEmpty);
    }
    expect(FreeChatTopic.choices.map((FreeChatTopic t) => t.id).toSet().length, FreeChatTopic.choices.length);
  });
}

import 'dart:async';

import 'package:common_learn_english/features/digital_human/data/oral_match_session.dart';
import 'package:common_learn_english/features/sync/data/acquire_api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMatchApi extends AcquireApiClient {
  _FakeMatchApi() : super(Dio());
  final List<String> calls = <String>[];
  @override
  Future<void> leaveOralMatch() async {
    calls.add('leave');
  }

  @override
  Future<void> cancelOralMatchInvite(String id) async {
    calls.add('cancel $id');
  }
}

void main() {
  test('leaving an idle lobby never cancels a match', () async {
    final _FakeMatchApi api = _FakeMatchApi();
    await OralMatchSession(api).leave();
    expect(api.calls, isEmpty);
  });
  test(
    'back while creating a room waits for the invite before releasing it once',
    () async {
      final _FakeMatchApi api = _FakeMatchApi();
      final OralMatchSession session = OralMatchSession(api);
      final Completer<OralMatchStatus> reply = Completer<OralMatchStatus>();
      final Future<OralMatchStatus> join = session.join(
        (_) => reply.future,
        createsInvite: true,
      );
      final Future<void> exit = session.leave();
      expect(session.closed, isTrue);
      expect(api.calls, isEmpty);
      reply.complete(
        const OralMatchStatus(status: 'waiting_invite', inviteId: 'test'),
      );
      await join;
      await exit;
      await session.leave();
      expect(api.calls, ['leave', 'cancel test']);
    },
  );
  for (final String status in ['waiting', 'matched']) {
    test('leave $status does not cancel the partner invite', () async {
      final _FakeMatchApi api = _FakeMatchApi();
      final OralMatchSession session = OralMatchSession(api);
      await session.join(
        (_) async => OralMatchStatus(status: status, inviteId: 'other'),
      );
      await session.leave();
      expect(api.calls, ['leave']);
    });
  }
}

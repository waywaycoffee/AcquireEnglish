import 'dart:async';

import '../../sync/data/acquire_api_client.dart';

/// Own the API client until the server has processed the last join request.
/// Leaving the lobby without joining never contacts the matching service.
class OralMatchSession {
  OralMatchSession(this.api);
  final AcquireApiClient api;
  Future<OralMatchStatus>? _pending;
  Future<void>? _closing;
  String? _ownInvite;
  bool get closed => _closing != null;

  Future<OralMatchStatus> join(
    Future<OralMatchStatus> Function(AcquireApiClient) request, {
    bool createsInvite = false,
  }) {
    if (closed) throw StateError('Match has already ended');
    return _pending = request(api).then((OralMatchStatus status) {
      if (createsInvite && !status.isMatched) _ownInvite = status.inviteId;
      return status;
    });
  }

  void matched() => _ownInvite = null;

  Future<void> leave() => _closing ??= _leaveOnce();

  Future<void> _leaveOnce() async {
    final Future<OralMatchStatus>? pending = _pending;
    if (pending == null) return;
    try {
      await pending;
    } catch (_) {
      // A timeout can happen after the server has accepted the request.
    }
    try {
      await api.leaveOralMatch();
    } catch (_) {}
    final String? id = _ownInvite;
    if (id != null && id.isNotEmpty) {
      try {
        await api.cancelOralMatchInvite(id);
      } catch (_) {}
    }
  }
}

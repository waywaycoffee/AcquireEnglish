import 'package:hive_ce/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../data/repository/network_repository.dart';

part 'auth_session.g.dart';

class AuthSessionState {
  const AuthSessionState({
    this.accessToken = '',
    this.email = '',
    this.displayName = '',
    this.memberNo = '',
    this.loginGeneration = 0,
  });

  final String accessToken;
  final String email;
  final String displayName;

  /// Public registration serial from API, e.g. AE-000123.
  final String memberNo;

  /// A new login can reuse a still-valid token. Profile edits keep this value.
  final int loginGeneration;

  bool get isLoggedIn => accessToken.isNotEmpty;

  AuthSessionState copyWith({
    String? accessToken,
    String? email,
    String? displayName,
    String? memberNo,
  }) => AuthSessionState(
    accessToken: accessToken ?? this.accessToken,
    email: email ?? this.email,
    displayName: displayName ?? this.displayName,
    memberNo: memberNo ?? this.memberNo,
    loginGeneration: loginGeneration,
  );
}

@Riverpod(keepAlive: true)
class AuthSession extends _$AuthSession {
  static const String _tokenKey = 'authAccessToken';
  static const String _emailKey = 'authEmail';
  static const String _nameKey = 'authDisplayName';
  static const String _memberNoKey = 'authMemberNo';

  Box<String>? get _prefsOrNull {
    if (!Hive.isBoxOpen('prefs')) {
      return null;
    }
    return Hive.box<String>('prefs');
  }

  @override
  AuthSessionState build() {
    final Box<String>? prefs = _prefsOrNull;
    final String token = prefs?.get(_tokenKey) ?? '';
    final String email = prefs?.get(_emailKey) ?? '';
    final String displayName = prefs?.get(_nameKey) ?? '';
    final String memberNo = prefs?.get(_memberNoKey) ?? '';
    if (token.isNotEmpty) {
      ref.read(networkRepositoryProvider.notifier).setToken(token);
    }
    return AuthSessionState(
      accessToken: token,
      email: email,
      displayName: displayName,
      memberNo: memberNo,
    );
  }

  Future<void> signIn({
    required String accessToken,
    required String email,
    String? displayName,
    String? memberNo,
  }) async {
    final Box<String>? prefs = _prefsOrNull;
    final bool sameAccount =
        email.trim().isNotEmpty &&
        state.email.trim().toLowerCase() == email.trim().toLowerCase();
    final String nextMember = memberNo ?? (sameAccount ? state.memberNo : '');
    await prefs?.putAll(<String, String>{
      _tokenKey: accessToken,
      _emailKey: email,
      _nameKey: displayName ?? '',
      _memberNoKey: nextMember,
    });
    ref.read(networkRepositoryProvider.notifier).setToken(accessToken);
    state = AuthSessionState(
      accessToken: accessToken,
      email: email,
      displayName: displayName ?? '',
      memberNo: nextMember,
      loginGeneration: state.loginGeneration + 1,
    );
  }

  Future<void> updateProfile({String? displayName, String? memberNo}) async {
    final Box<String>? prefs = _prefsOrNull;
    final String nextName = displayName ?? state.displayName;
    final String nextNo = memberNo ?? state.memberNo;
    if (nextName == state.displayName && nextNo == state.memberNo) return;
    final AuthSessionState before = state;
    await prefs?.putAll(<String, String>{
      _nameKey: nextName,
      _memberNoKey: nextNo,
    });
    if (!identical(before, state)) return;
    state = state.copyWith(displayName: nextName, memberNo: nextNo);
  }

  Future<void> signOut() async {
    final Box<String>? prefs = _prefsOrNull;
    await prefs?.deleteAll(<String>[
      _tokenKey,
      _emailKey,
      _nameKey,
      _memberNoKey,
    ]);
    ref.read(networkRepositoryProvider.notifier).clearToken();
    state = const AuthSessionState();
  }
}

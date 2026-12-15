import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../authentication/presentation/account_storage.dart';
import '../data/companion_teach_queue_store.dart';
import '../domain/companion_teach_policy.dart';

export '../domain/companion_teach_policy.dart'
    show CompanionTeachPolicy, CompanionTeachPolicyX, kCompanionTeachPolicyPrefsKey;

/// One pending teach moment for 精讲 queue (stub until batch agent wires gate).
@immutable
class CompanionPendingTeachItem {
  const CompanionPendingTeachItem({
    required this.materialType,
    required this.materialId,
    this.excerpt = '',
    this.passage = '',
    this.timeSeconds,
    this.recordedAt,
  });

  final String materialType;
  final String materialId;
  final String excerpt;
  final String passage;
  final double? timeSeconds;
  final DateTime? recordedAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'materialType': materialType,
        'materialId': materialId,
        'excerpt': excerpt,
        'passage': passage,
        'timeSeconds': timeSeconds,
        'recordedAt': recordedAt?.toIso8601String(),
      };
}

/// Current + recently watched/read focus the ball remembers (in-memory).
@immutable
class CompanionFocusContext {
  const CompanionFocusContext({
    this.materialType = '',
    this.materialId = '',
    this.title = '',
    this.excerpt = '',
    this.passage = '',
    this.timeSeconds,
    this.updatedAt,
  });

  final String materialType;
  final String materialId;
  final String title;
  final String excerpt;
  final String passage;
  final double? timeSeconds;
  final DateTime? updatedAt;

  bool get hasMaterial =>
      materialType.trim().isNotEmpty && materialId.trim().isNotEmpty;

  CompanionFocusContext copyWith({
    String? materialType,
    String? materialId,
    String? title,
    String? excerpt,
    String? passage,
    double? timeSeconds,
    DateTime? updatedAt,
  }) {
    return CompanionFocusContext(
      materialType: materialType ?? this.materialType,
      materialId: materialId ?? this.materialId,
      title: title ?? this.title,
      excerpt: excerpt ?? this.excerpt,
      passage: passage ?? this.passage,
      timeSeconds: timeSeconds ?? this.timeSeconds,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

const String kCompanionBallOffsetXPrefsKey = 'companion_ball_offset_x_v1';
const String kCompanionBallOffsetYPrefsKey = 'companion_ball_offset_y_v1';

/// Default routes where the system orb must not cover the surface.
const List<String> kCompanionBallDefaultSuppressRoutes = <String>[
  '/ai-tutor/session',
  '/login',
  '/register',
  '/onboarding',
];

@immutable
class CompanionBallState {
  const CompanionBallState({
    this.mode = CompanionTeachPolicy.banxue,
    this.offset = const Offset(16, 120),
    this.suppressRoutes = kCompanionBallDefaultSuppressRoutes,
    this.pendingTeachQueue = const <CompanionPendingTeachItem>[],
    this.focus = const CompanionFocusContext(),
    this.fullscreenSuppress = false,
    this.hydrated = false,
    this.visible = true,
  });

  final CompanionTeachPolicy mode;
  final Offset offset;
  final List<String> suppressRoutes;
  final List<CompanionPendingTeachItem> pendingTeachQueue;
  final CompanionFocusContext focus;
  final bool fullscreenSuppress;
  final bool hydrated;

  final bool visible;
  bool get enabled => visible;

  CompanionBallState copyWith({
    CompanionTeachPolicy? mode,
    Offset? offset,
    List<String>? suppressRoutes,
    List<CompanionPendingTeachItem>? pendingTeachQueue,
    CompanionFocusContext? focus,
    bool? fullscreenSuppress,
    bool? hydrated,
    bool? visible,
  }) {
    return CompanionBallState(
      mode: mode ?? this.mode,
      offset: offset ?? this.offset,
      suppressRoutes: suppressRoutes ?? this.suppressRoutes,
      pendingTeachQueue: pendingTeachQueue ?? this.pendingTeachQueue,
      focus: focus ?? this.focus,
      fullscreenSuppress: fullscreenSuppress ?? this.fullscreenSuppress,
      hydrated: hydrated ?? this.hydrated,
      visible: visible ?? this.visible,
    );
  }
}

class CompanionBallController extends Notifier<CompanionBallState> {
  bool _dirty = false;

  @override
  CompanionBallState build() {
    final Ref owner = ref;
    Future<void>.microtask(() => _hydrate(owner));
    return const CompanionBallState();
  }

  Future<void> _hydrate(Ref owner) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (!owner.mounted || _dirty) return;
      final CompanionTeachPolicy mode = CompanionTeachPolicyX.parse(
        prefs.getString(kCompanionTeachPolicyPrefsKey),
      );
      final double? dx = prefs.getDouble(kCompanionBallOffsetXPrefsKey);
      final double? dy = prefs.getDouble(kCompanionBallOffsetYPrefsKey);
      CompanionTeachPolicyStore.mirror(mode);
      state = state.copyWith(
        mode: mode,
        visible: prefs.getBool('companion_visible_v2') ?? true,
        offset: Offset(dx ?? state.offset.dx, dy ?? state.offset.dy),
        hydrated: true,
      );
      syncPendingFromStore();
    } catch (_) {
      if (owner.mounted) state = state.copyWith(hydrated: true);
    }
  }

  Future<void> setMode(CompanionTeachPolicy mode) async {
    _dirty = true;
    if (state.mode == mode) return;
    state = state.copyWith(mode: mode);
    CompanionTeachPolicyStore.mirror(mode);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(kCompanionTeachPolicyPrefsKey, mode.prefsValue);
    } catch (_) {}
  }

  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(visible: enabled);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool('companion_visible_v2', enabled);
  }

  Future<void> setOffset(Offset offset) async {
    _dirty = true;
    state = state.copyWith(offset: offset);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(kCompanionBallOffsetXPrefsKey, offset.dx);
      await prefs.setDouble(kCompanionBallOffsetYPrefsKey, offset.dy);
    } catch (_) {}
  }

  void setFullscreenSuppress(bool value) {
    if (!ref.mounted || state.fullscreenSuppress == value) return;
    state = state.copyWith(fullscreenSuppress: value);
  }

  void setSuppressRoutes(List<String> routes) {
    state = state.copyWith(suppressRoutes: List<String>.unmodifiable(routes));
  }

  /// Update remembered study focus (current video/reading/tapbook).
  void rememberFocus({
    String? materialType,
    String? materialId,
    String? title,
    String? excerpt,
    String? passage,
    double? timeSeconds,
  }) {
    state = state.copyWith(
      focus: state.focus.copyWith(
        materialType: materialType,
        materialId: materialId,
        title: title,
        excerpt: excerpt,
        passage: passage,
        timeSeconds: timeSeconds,
        updatedAt: DateTime.now(),
      ),
    );
  }

  /// Enqueue a 精讲 moment (in-memory + durable daily Hive queue).
  void enqueueTeach(CompanionPendingTeachItem item) {
    state = state.copyWith(
      pendingTeachQueue: <CompanionPendingTeachItem>[
        ...state.pendingTeachQueue,
        item,
      ],
    );
    final String account = lastStudyAccount.trim();
    // ignore: discarded_futures
    CompanionTeachQueueStore.forAccount(account).enqueueSilent(
      policy: CompanionTeachPolicy.jingjiang,
      materialType: item.materialType,
      materialId: item.materialId,
      excerpt: item.excerpt,
      passage: item.passage,
      timeSeconds: item.timeSeconds,
      time: item.recordedAt,
      force: true,
    );
  }

  /// Refresh in-memory pending list from durable store (home / ball badge).
  void syncPendingFromStore() {
    final CompanionTeachQueueStore store =
        CompanionTeachQueueStore.forAccount(lastStudyAccount.trim());
    final List<CompanionPendingTeachItem> mapped = store.items
        .map(
          (CompanionTeachQueueItem e) => CompanionPendingTeachItem(
            materialType: e.materialType,
            materialId: e.materialId,
            excerpt: e.excerpt,
            passage: e.passage,
            timeSeconds: e.timeSeconds,
            recordedAt: e.time,
          ),
        )
        .toList(growable: false);
    state = state.copyWith(pendingTeachQueue: mapped);
  }

  CompanionPendingTeachItem? peekTeach() {
    if (state.pendingTeachQueue.isEmpty) return null;
    return state.pendingTeachQueue.first;
  }

  CompanionPendingTeachItem? dequeueTeach() {
    if (state.pendingTeachQueue.isEmpty) return null;
    final CompanionPendingTeachItem first = state.pendingTeachQueue.first;
    state = state.copyWith(
      pendingTeachQueue: state.pendingTeachQueue.sublist(1),
    );
    return first;
  }

  void clearTeachQueue() {
    if (state.pendingTeachQueue.isEmpty) return;
    state = state.copyWith(
      pendingTeachQueue: const <CompanionPendingTeachItem>[],
    );
    // ignore: discarded_futures
    CompanionTeachQueueStore.forAccount(lastStudyAccount.trim()).clear();
  }

  int get pendingTeachCount {
    final int memory = state.pendingTeachQueue.length;
    if (memory > 0) return memory;
    return CompanionTeachQueueStore.forAccount(lastStudyAccount.trim()).length;
  }

  /// Whether the orb should render for [path] (and optional fullscreen).
  bool shouldShowForRoute(String path) {
    if (!state.enabled) return false;
    if (state.fullscreenSuppress) return false;
    final String normalized = path.trim();
    for (final String prefix in state.suppressRoutes) {
      if (normalized == prefix || normalized.startsWith('$prefix/')) {
        return false;
      }
      if (normalized.startsWith(prefix)) {
        return false;
      }
    }
    return true;
  }

  /// Non-secret sync payload (safe for cloud settings backup).
  Map<String, Object?> toSyncJson() => <String, Object?>{
        'companionTeachPolicy': state.mode.prefsValue,
      };

  void applyFromSyncJson(Map<String, dynamic> json) {
    final Object? raw = json['companionTeachPolicy'];
    if (raw is! String || raw.trim().isEmpty) return;
    final CompanionTeachPolicy mode = CompanionTeachPolicyX.parse(raw);
    if (mode == state.mode) return;
    _dirty = true;
    state = state.copyWith(mode: mode);
    // Fire-and-forget persist.
    SharedPreferences.getInstance().then((SharedPreferences prefs) {
      return prefs.setString(kCompanionTeachPolicyPrefsKey, mode.prefsValue);
    }).catchError((_) => false);
  }
}

final NotifierProvider<CompanionBallController, CompanionBallState>
    companionBallProvider =
    NotifierProvider<CompanionBallController, CompanionBallState>(
  CompanionBallController.new,
);

/// Convenience: global ball is on (hides local 问我 / reading DH orbs).
final Provider<bool> companionBallEnabledProvider = Provider<bool>(
  (Ref ref) => ref.watch(companionBallProvider.select((s) => s.enabled)),
);

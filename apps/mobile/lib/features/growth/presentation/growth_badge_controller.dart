import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/learning_dashboard_provider.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../onboarding/presentation/auth_guide_keys.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../data/growth_badge_store.dart';
import '../domain/growth_badge_catalog.dart';

class GrowthBadgeUiState {
  const GrowthBadgeUiState({
    this.badges = const <GrowthBadgeView>[],
    this.celebrationQueue = const <GrowthBadgeView>[],
    this.progressHint,
    this.ready = false,
  });

  final List<GrowthBadgeView> badges;
  final List<GrowthBadgeView> celebrationQueue;
  final GrowthBadgeView? progressHint;
  final bool ready;

  GrowthBadgeView? get activeCelebration =>
      celebrationQueue.isEmpty ? null : celebrationQueue.first;

  int get litCount => badges.where((GrowthBadgeView b) => b.unlocked).length;

  List<GrowthBadgeView> byCategory(GrowthBadgeCategory category) => badges
      .where((GrowthBadgeView b) => b.category == category)
      .toList(growable: false);

  GrowthBadgeUiState copyWith({
    List<GrowthBadgeView>? badges,
    List<GrowthBadgeView>? celebrationQueue,
    GrowthBadgeView? progressHint,
    bool clearProgressHint = false,
    bool? ready,
  }) {
    return GrowthBadgeUiState(
      badges: badges ?? this.badges,
      celebrationQueue: celebrationQueue ?? this.celebrationQueue,
      progressHint:
          clearProgressHint ? null : (progressHint ?? this.progressHint),
      ready: ready ?? this.ready,
    );
  }
}

final NotifierProvider<GrowthBadgeController, GrowthBadgeUiState>
    growthBadgeControllerProvider =
    NotifierProvider<GrowthBadgeController, GrowthBadgeUiState>(
  GrowthBadgeController.new,
);

class GrowthBadgeController extends Notifier<GrowthBadgeUiState> {
  final GrowthBadgeStore _store = GrowthBadgeStore();
  Map<String, String> _unlockedAt = <String, String>{};
  Set<String> _celebrated = <String>{};
  Map<String, String> _toastDay = <String, String>{};
  bool _bootstrapped = false;

  @override
  GrowthBadgeUiState build() {
    // ref.listen would build the library catalog immediately. That jsonDecode
    // used to run under 内测须知 and froze the dismiss tap.
    if (!sessionBetaNoticeDismissed.value) {
      void onDismissed() {
        if (!sessionBetaNoticeDismissed.value) return;
        sessionBetaNoticeDismissed.removeListener(onDismissed);
        ref.invalidateSelf();
      }

      sessionBetaNoticeDismissed.addListener(onDismissed);
      ref.onDispose(
        () => sessionBetaNoticeDismissed.removeListener(onDismissed),
      );
      return const GrowthBadgeUiState();
    }
    ref.listen<LearningActivityState>(learningActivityProvider, (
      LearningActivityState? previous,
      LearningActivityState next,
    ) {
      unawaitedReconcile();
    });
    ref.listen(libraryCatalogProvider, (_, __) {
      unawaitedReconcile();
    });
    ref.listen(
      readingLibraryProvider.select(
        (ReadingLibraryState library) => library.progress,
      ),
      (_, _) {
        unawaitedReconcile();
      },
    );
    Future<void>.microtask(unawaitedReconcile);
    return const GrowthBadgeUiState();
  }

  void unawaitedReconcile() {
    // ignore: discarded_futures
    reconcile();
  }

  Future<void> reconcile() async {
    if (!_bootstrapped) {
      _unlockedAt = await _store.readUnlockedAt();
      _celebrated = await _store.readCelebrated();
      _toastDay = await _store.readToastDay();
      _bootstrapped = true;
    }

    final LearningActivityState activity = ref.read(learningActivityProvider);
    final List<LibraryCourseData> courses = ref.read(libraryCatalogProvider);
    final int completedVideos = courses.fold<int>(
      0,
      (int total, LibraryCourseData course) =>
          total +
          course.episodes
              .where((LibraryEpisodeItem item) => item.completed)
              .length,
    );
    final int minutes = activity.totalStudyMinutes;
    final int savedWords = activity.records.values.fold<int>(
      0,
      (int sum, LearningDailyRecord row) => sum + row.savedWordCount,
    );
    final int completedArticles = ref
        .read(readingLibraryProvider)
        .progress
        .values
        .where((ReadingProgress progress) => progress.completed)
        .length;
    final int shadowing = activity.records.values.fold<int>(
      0,
      (int sum, LearningDailyRecord row) => sum + row.shadowingCount,
    );
    final GrowthBadgeMetrics metrics = GrowthBadgeMetrics(
      streakDays: activity.streakDays,
      totalStudyMinutes: minutes,
      savedWords: savedWords,
      articlesRead: completedArticles,
      completedVideos: completedVideos,
      shadowingCount: shadowing,
    );

    final String todayKey = _dayKey(DateTime.now());
    final List<GrowthBadgeView> views = <GrowthBadgeView>[];
    final List<GrowthBadgeView> newlyLit = <GrowthBadgeView>[];
    GrowthBadgeView? hint;

    for (final GrowthBadgeDef def in kGrowthBadgeCatalog) {
      final int progress = metrics.progressFor(def);
      final bool met = progress >= def.target;
      String unlockedAt = (_unlockedAt[def.id] ?? '').trim();
      if (met && unlockedAt.isEmpty) {
        unlockedAt = DateTime.now().toIso8601String();
        _unlockedAt[def.id] = unlockedAt;
        newlyLit.add(
          GrowthBadgeView(
            def: def,
            progress: progress,
            unlocked: true,
            unlockedAtIso: unlockedAt,
          ),
        );
      }
      final GrowthBadgeView view = GrowthBadgeView(
        def: def,
        progress: progress,
        unlocked: met || unlockedAt.isNotEmpty,
        unlockedAtIso: unlockedAt,
      );
      views.add(view);
      if (!def.isMediaCompletion &&
          hint == null &&
          view.nearComplete &&
          (_toastDay[def.id] ?? '') != todayKey) {
        hint = view;
      }
    }

    if (newlyLit.isNotEmpty) {
      await _store.writeUnlockedAt(_unlockedAt);
    }

    final List<GrowthBadgeView> queue = <GrowthBadgeView>[
      ...state.celebrationQueue,
      for (final GrowthBadgeView badge in newlyLit)
        if (!badge.def.isMediaCompletion &&
            !_celebrated.contains(badge.id) &&
            !state.celebrationQueue.any(
              (GrowthBadgeView b) => b.id == badge.id,
            ))
          badge,
    ];

    // Also enqueue historically unlocked but never celebrated (cold start).
    for (final GrowthBadgeView badge in views) {
      if (!badge.unlocked || badge.def.isMediaCompletion) continue;
      if (_celebrated.contains(badge.id)) continue;
      if (queue.any((GrowthBadgeView b) => b.id == badge.id)) continue;
      // Only auto-celebrate badges unlocked in this session / last hour to
      // avoid dumping many overlays after install.
      final DateTime? at = DateTime.tryParse(badge.unlockedAtIso);
      final bool fresh = at != null &&
          DateTime.now().difference(at) < const Duration(hours: 1);
      if (fresh || newlyLit.any((GrowthBadgeView b) => b.id == badge.id)) {
        queue.add(badge);
      } else {
        _celebrated.add(badge.id);
      }
    }
    if (_celebrated.length != (await _store.readCelebrated()).length) {
      await _store.writeCelebrated(_celebrated);
    }

    state = GrowthBadgeUiState(
      badges: views,
      celebrationQueue: queue,
      progressHint: hint,
      ready: true,
    );
  }

  Future<void> markCelebrated(String id) async {
    final String key = id.trim();
    if (key.isEmpty) return;
    _celebrated.add(key);
    await _store.writeCelebrated(_celebrated);
    state = state.copyWith(
      celebrationQueue: state.celebrationQueue
          .where((GrowthBadgeView b) => b.id != key)
          .toList(growable: false),
    );
  }

  Future<void> acknowledgeProgressHint(GrowthBadgeView badge) async {
    final String todayKey = _dayKey(DateTime.now());
    _toastDay[badge.id] = todayKey;
    await _store.writeToastDay(_toastDay);
    state = state.copyWith(clearProgressHint: true);
  }

  static String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

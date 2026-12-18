import '../../../diagnostics.dart';
import '../../ai_tutor/presentation/page_companion.dart';
import '../../learner_model/domain/learner_skill_profile.dart';
import '../../learner_model/presentation/learner_skill_profile_provider.dart';
import '../../ear_grind/data/ear_grind_controller.dart';
import 'study_playback_coordinator.dart';
import '../../ear_grind/data/ear_grind_foreground.dart';
import '../../daily_path/presentation/today_path_provider.dart';
import '../../words/presentation/vocabulary_placement_provider.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../shared/presentation/perf/frame_jank_meter.dart';
import '../../shared/presentation/perf/ui_stall_watchdog.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';

import '../../../constants/endpoints.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'video_playback_guard.dart';

import '../../../config/theme/theme_logic.dart';
import '../../../router/app_router.dart';
import '../../daily_path/domain/course_plan.dart';
import '../../daily_path/data/course_unit_progress.dart';
import '../../daily_path/presentation/enable_course_mode_sheet.dart';
import '../../daily_review/data/memory_item_store.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../learn_loop/data/meaningful_listen_reporter.dart';
import '../domain/episode_clip_due.dart';
import '../../import_course/data/bilibili_collection_download.dart';
import '../../import_course/data/bilibili_cover_refresh.dart';
import '../../import_course/data/bilibili_open_or_import.dart';
import '../../learning_modules/official_skill_course_media.dart';
import '../../import_course/presentation/bilibili_collection_reservation.dart';
import '../../import_course/data/youtube_import_service.dart';
import '../../import_course/data/youtube_import_actions.dart';
import '../../import_course/domain/youtube_import.dart';
import '../../import_course/data/bilibili_episode_prepare.dart';
import '../../import_course/data/bilibili_import_service.dart';
import '../../import_course/data/bilibili_multipage.dart';
import '../../import_course/data/netdisk_local_download.dart';
import '../../import_course/data/subtitle_source_policy.dart';
import '../../import_course/domain/bilibili_import.dart';
import '../../community/data/authorized_channel_course_builder.dart';
import 'hardsub_asr_repair.dart';
import '../../library/domain/episode_local_ready.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../membership/domain/module_access.dart';
import '../../membership/presentation/member_access_actions.dart';
import '../../membership/presentation/premium_gate.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/audio/success_sfx.dart';
import '../../subtitle_completion/cloud_subtitle_job_tracker.dart';
import '../../subtitle_completion/reset_episode_subtitles.dart';
import '../../subtitle_completion/shared_bilibili_subtitle_sync.dart';
import '../../subtitle_completion/spoken_language.dart';
import '../../subtitle_completion/subtitle_completion_enqueue.dart';
import '../../subtitle_completion/subtitle_completion_queue.dart';
import '../../subtitle_completion/subtitle_completion_scheduler.dart';
import '../../subtitle_completion/subtitle_completion_status_hub.dart';
import '../../subtitle_completion/subtitle_completion_status_provider.dart';
import '../../shared/data/word_lookup_service.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/app_loading_overlay.dart';
import '../../authentication/data/wechat_share_helper.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../daily_path/presentation/oral_core_series_provider.dart';
import '../../sync/data/personal_import_sync.dart';
import '../../sync/data/progress_sync_service.dart';
import '../../words/data/offline_word_dictionary.dart';
import '../../words/data/vocab_card_enrichment_service.dart';
import '../../reading/data/reading_gloss.dart';
import '../../words/presentation/learned_vocabulary_provider.dart';
import '../../words/presentation/estimated_vocabulary_provider.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/dictation_queue_provider.dart';
import '../data/dub_accompaniment_service.dart';
import '../data/dub_export_service.dart';
import '../data/dub_session_store.dart';
import '../data/pronunciation_providers.dart';
import '../domain/dictation_diff.dart';
import '../domain/episode_word_cards.dart';
import '../domain/pronunciation_assessment.dart';
import 'asr_subtitle_cache.dart';
import 'asr_subtitle_job.dart';
import 'asr_subtitle_service.dart';
import 'bilingual_subtitle_helpers.dart';
import 'bilingual_subtitle_pipeline.dart';
import 'embedded_subtitle_reference.dart';
import 'full_transcript_reader.dart';
import 'script_book_screen.dart';
import 'subtitle_vocab_freq_screen.dart';
import 'widgets/merged_learn_player_chrome.dart';
import 'widgets/subtitle_search_sheet.dart';
import 'learning_resume_provider.dart';
import 'manual_subtitle_guard.dart';
import 'manual_subtitle_persist.dart';
import 'player_course_lookup.dart';
import 'player_fullscreen_video_screen.dart';
import 'player_graphics_cache.dart';
import 'player_ecs_stream.dart';
import 'player_media_source.dart';
import 'player_mock_state.dart';
import 'player_native_subtitles.dart';
import 'player_subtitle_loader.dart';
import 'player_system_media_controls.dart';
import 'player_video_init.dart';
import 'pronunciation_target_selection.dart';
import 'subtitle_display_mode.dart';
import 'subtitle_file_persist.dart';
import 'subtitle_reference_review.dart';
import 'ai_subtitle_resegment.dart';
import 'subtitle_sentence_merge.dart';
import 'subtitle_word_alignment.dart';
import 'transcript_reader_session.dart';
import '../../ai_tutor/data/companion_teach_queue_store.dart';
import '../../ai_tutor/data/video_kp_sidecar_loader.dart';
import '../../ai_tutor/domain/companion_teach_policy.dart';
import '../../ai_tutor/domain/video_kp_sidecar.dart';
import '../../ai_tutor/presentation/companion_proactive_teach.dart';
import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import 'widgets/ai_subtitle_generation_progress_dialog.dart';
import 'widgets/hardsub_mosaic_cover.dart';
import 'widgets/player_subtitle_list.dart';
import 'subtitle_chunk_lexicon_provider.dart';
import 'widgets/player_transcript_panel.dart';
import '../../shell/presentation/watch_swipe.dart';
import 'widgets/player_episode_strip.dart';
import 'widgets/player_video_panel.dart';
import 'widgets/subtitle_chunk_highlight.dart';
import 'widgets/subtitle_vocabulary_highlight.dart';
import 'widgets/pronunciation_assessment_dialog.dart';
import 'widgets/study_bottom_controls.dart';
import 'widgets/study_dictation_tab.dart';
import 'widgets/study_loop_sheet.dart';
import 'widgets/study_mode_tabs.dart';
import 'widgets/study_plan_bar.dart';
import 'widgets/study_practice_tab.dart';
import '../../ai_tutor/presentation/companion_ball_controller.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/presentation/study_oral_coach_tab.dart';
import '../../library/domain/video_difficulty.dart';
import '../../library/presentation/video_difficulty_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import 'shadowing_practice_screen.dart';
import 'widgets/study_shell_tokens.dart';
import 'widgets/study_top_bar.dart';
import 'widgets/player_video_options.dart';
import 'widgets/study_word_cards_tab.dart';
import 'widgets/episode_finish_page.dart';
import 'widgets/subtitle_proofread_screen.dart';
import 'widgets/tutorial_overlay.dart';
import '../../onboarding/data/feature_tour_prefs.dart';
import 'episode_study_progress_provider.dart';

/// 诊断开关：置 true 时播放中不再因词/句变化重建整页，只统计次数。
/// 仅用于性能归因构建，正常包不开启。
const bool PERF_MUTE_WORD_UI = bool.fromEnvironment('PERF_MUTE_WORD_UI');

/// Build a whole-episode English excerpt for oral-coach topic generation.
///
/// Samples start / middle / end so questions are not limited to the opening.
String _oralCoachSubtitleExcerpt(
  List<PlayerSubtitleLine> lines, {
  int maxChars = 3500,
}) {
  final List<String> english = <String>[];
  for (final PlayerSubtitleLine line in lines) {
    final String en = line.english.trim();
    if (en.isEmpty || !RegExp('[A-Za-z]').hasMatch(en)) {
      continue;
    }
    english.add(en);
  }
  if (english.isEmpty) {
    return '';
  }
  if (english.length <= 24) {
    final StringBuffer all = StringBuffer();
    for (final String en in english) {
      if (all.isNotEmpty) {
        all.write(' ');
      }
      if (all.length + en.length + 1 > maxChars) {
        break;
      }
      all.write(en);
    }
    return all.toString();
  }
  final int takeEach = 10;
  final int midStart = ((english.length - takeEach) / 2).floor().clamp(
    0,
    english.length - 1,
  );
  final List<String> sampled = <String>[
    ...english.take(takeEach),
    ...english.skip(midStart).take(takeEach),
    ...english.skip(english.length - takeEach),
  ];
  final Set<String> seen = <String>{};
  final StringBuffer buf = StringBuffer();
  for (final String en in sampled) {
    if (!seen.add(en)) {
      continue;
    }
    if (buf.isNotEmpty) {
      buf.write(' ');
    }
    if (buf.length + en.length + 1 > maxChars) {
      break;
    }
    buf.write(en);
  }
  return buf.toString();
}

class PadPortraitPlayerScreen extends ConsumerStatefulWidget {
  const PadPortraitPlayerScreen({
    required this.episodeId,
    this.initialStartTime,
    this.courseId,
    this.unitId,
    this.courseStartMs,
    this.courseEndMs,
    this.autoPlay = true,
    this.autoOpenFullscreen = false,
    this.initialLoopSentence = false,
    this.videoPlanActivity,
    this.todayTaskId,
    this.dramaPlan = false,
    this.onlinePreview = false,
    super.key,
  });

  final String episodeId;
  final String? initialStartTime;
  final String? courseId;
  final String? unitId;
  final int? courseStartMs;
  final int? courseEndMs;
  final bool autoPlay;
  final bool autoOpenFullscreen;

  /// When opened from review “原片”，auto-enable single-sentence loop.
  final bool initialLoopSentence;
  final String? videoPlanActivity;
  final String? todayTaskId;

  /// Drama hub: stricter study-plan guidance.
  final bool dramaPlan;
  final bool onlinePreview;

  @override
  ConsumerState<PadPortraitPlayerScreen> createState() =>
      PadPortraitPlayerScreenState();
}

class PadPortraitPlayerScreenState
    extends ConsumerState<PadPortraitPlayerScreen> implements CompanionSource {
  @override
  Future<CompanionPassage> prepareCompanion() async {
    await _pauseVideoForTeach();
    if (!mounted || !state.hasLines) return const CompanionPassage('视频字幕', '');
    final line = state.lines[state.activeLineIndex.clamp(0, state.lines.length - 1)];
    final launch = banxueLaunchFromSubtitle(
      line: line, episodeId: widget.episodeId, allLines: state.lines,
    );
    final int index = state.activeLineIndex.clamp(0, state.lines.length - 1);
    return CompanionPassage(
      '当前字幕',
      launch.contextPassage,
      type: 'episode',
      id: launch.materialId,
      page: CompanionPage(
        title: '当前字幕',
        number: index + 1,
        total: state.lines.length,
        unit: '句',
      ),
    );
  }

  late final PlayerMockState state;
  final TranscriptReaderSession _transcriptReaderSession =
      TranscriptReaderSession();
  Player? _videoPlayer;
  VideoController? _videoController;
  Future<void>? _videoDisposal;
  late final Future<void> Function() _releaseGraphicsCache;
  StreamSubscription<Duration>? _videoPositionSubscription;
  StreamSubscription<Duration>? _videoDurationSubscription;
  StreamSubscription<bool>? _videoPlayingSubscription;
  StreamSubscription<bool>? _videoCompletedSubscription;
  StreamSubscription<int?>? _videoWidthSubscription;
  StreamSubscription<int?>? _videoHeightSubscription;
  StreamSubscription<Tracks>? _videoTracksSubscription;
  bool _isMuted = false;
  double _volumeLevel = 1;
  final LayerLink _shadowToolbarLink = LayerLink();

  /// Bound by [StudyShadowingTab] — mirrors the toolbar volume / 播放原声 action.
  VoidCallback? _shadowingPlayOriginal;
  bool _dubPlaybackActive = false;
  Player? _dubMixPlayer;
  StreamSubscription<Duration>? _dubPositionSubscription;
  PronunciationPreviewPlayer? _dubOverlayPlayer;
  Timer? _dubWindowTimer;
  final DubAccompanimentService _dubAccompanimentService =
      DubAccompanimentService();
  final DubExportService _dubExportService = const DubExportService();
  bool _videoReady = false;
  bool _videoLoading = false;
  bool _isBootstrapping = true;
  bool _videoIsPlaying = false;
  Duration _videoDuration = Duration.zero;
  Duration _videoPositionValue = Duration.zero;
  final ValueNotifier<Duration> _playhead = ValueNotifier<Duration>(
    Duration.zero,
  );

  Duration get _videoPosition => _videoPositionValue;

  set _videoPosition(Duration value) {
    _videoPositionValue = value;
    if (_playhead.value != value) {
      _playhead.value = value;
    }
  }

  int? _scrubTargetMs;
  DateTime? _scrubArmedAt;
  String? _videoErrorText;
  String? _videoAsset;
  double _videoAspectRatio = 16 / 9;
  Duration _lastTrackedVideoPosition = Duration.zero;
  final Stopwatch _playTickClock = Stopwatch();
  DateTime? _lastProgressCloudPushAt;
  int _courseWatchedMs = 0;
  int? _courseLastPositionMs;
  int _courseLastSavedMs = 0;
  bool _didAutoOpenFullscreen = false;
  bool _isFullscreenOpen = false;
  final ValueNotifier<int> _fullscreenStudyRevision = ValueNotifier<int>(0);

  /// Fullscreen route freezes constructor args; bump this so videoReady/surface
  /// (and loading/error text) stay live — otherwise landscape stays black.
  final ValueNotifier<int> _fullscreenVideoRevision = ValueNotifier<int>(0);

  /// 词级高亮专用通知器（值＝当前词下标）：播放中换词只刷新激活行词条，
  /// 不再对整页 setState（实测整页重建约 40ms，是播放页掉帧的主因）。
  final ValueNotifier<int> _wordUiTick = ValueNotifier<int>(0);
  bool _pronunciationDialogActive = false;
  bool _generatingAiSubtitles = false;
  AsrSubtitleCancellationToken? _aiSubtitleCancellationToken;
  double? _aiSubtitleProgressValue;
  String? _aiSubtitleProgressText;
  String? _aiSubtitlePreviewText;
  String? _aiSubtitleErrorText;
  bool _usingAiSubtitles = false;
  bool _hasOfficialEnglish = false;
  final Map<int, String> _manualEnglishByStartMs = <int, String>{};
  final Map<int, String> _manualChineseByStartMs = <int, String>{};
  final Map<int, String> _lineNotesByStartMs = <int, String>{};
  BilingualSubtitlePipeline? _bilingualPipeline;
  BilingualPipelinePhase _bilingualPhase = BilingualPipelinePhase.idle;
  String? _bilingualPipelineLabel;
  double? _bilingualPipelineProgress;
  bool _bilingualShowAiComplete = false;
  bool _englishFillInFlight = false;
  bool _submittingAiEnglish = false;
  AsrSubtitleCancellationToken? _englishFillCancellationToken;
  Timer? _ocrPersistDebounce;
  List<PlayerSubtitleLine>? _pendingOcrPersistLines;
  List<SubtitleTrack> _embeddedSubtitleTracks = const <SubtitleTrack>[];
  String? _selectedEmbeddedSubtitleId;
  List<PlayerSubtitleLine> _referenceSubtitleLines =
      const <PlayerSubtitleLine>[];
  Map<int, List<PlayerSubtitleLine>> _asrFragmentsBySentenceStartMs =
      const <int, List<PlayerSubtitleLine>>{};
  bool _usingAsrSentences = false;
  StudyModeTab _studyTab = StudyModeTab.subtitles;
  StudyPlanStep _studyPlanStep = StudyPlanStep.watch;
  final Set<StudyPlanStep> _studyPlanDone = <StudyPlanStep>{};
  final Set<int> _intensiveLineStarts = <int>{};
  Set<int> _kpCueStartMs = <int>{};
  bool _didMarkWatched = false;
  bool _dictationQueueMode = false;
  int _dictationQueueIndex = 0;
  bool _hardsubMosaicEnabled = false;
  HardsubMosaicBand _hardsubMosaicBand = const HardsubMosaicBand();
  int _subtitleLocateEpoch = 0;
  bool _oralCoachOpen = false;
  bool _finishPageOpen = false;
  Offset _coachOrbOffset = const Offset(14, 120);
  bool _pausedForLookup = false;
  bool _blindListening = false;
  StudyLoopSettings _loopSettings = const StudyLoopSettings();

  /// Mutable 趣配音 A–B window (seeded from courseStart/End query or player AB).
  int? _dubRangeStartMs;
  int? _dubRangeEndMs;
  int _loopCompleted = 0;
  bool _loopIntervalPending = false;
  bool _showListenTip = false;
  bool _favoritesOnly = false;
  bool _autoSegmentOn = false;
  bool _skipSilenceOn = false;
  bool _earPolishOn = false;
  bool _dictationPracticeOn = true;

  /// 打开页面的计时起点：用来区分「同步准备」「视频就绪」「字幕就绪」三段。
  final Stopwatch _openWatch = Stopwatch()..start();
  bool _spannedVideoReady = false;

  CompanionMediaHostRegistry? _mediaHost;
  EarGrindController? _earController;
  EarGrindSession? _earSession;

  @override
  void initState() {
    super.initState();
    UiStallWatchdog.mark('player.init');
    _openWatch.reset();
    _openWatch.start();
    _showListenTip = !readPlayerListenTipSeen();
    _studyTab = switch (widget.videoPlanActivity) {
      'words' => StudyModeTab.wordCards,
      'practice' => StudyModeTab.practice,
      // 跟读/配音走 ShadowingPracticeScreen，字幕 Tab 保持干净。
      'shadowing' || 'shadow' || 'dub' || 'dubbing' => StudyModeTab.subtitles,
      _ => StudyModeTab.subtitles,
    };
    final int? seedStart = widget.courseStartMs;
    final int? seedEnd = widget.courseEndMs;
    if (seedStart != null && seedEnd != null && seedEnd > seedStart) {
      _dubRangeStartMs = seedStart;
      _dubRangeEndMs = seedEnd;
      _loopSettings = StudyLoopSettings(
        mode: StudyLoopMode.ab,
        abStartMs: seedStart,
        abEndMs: seedEnd,
      );
    }
    Future.microtask(() async {
      final bool member = await resolveModuleUnlocked(ref, 'video');
      if (!mounted || member) return;
      setState(() {
        _dictationPracticeOn = false;
        _earPolishOn = false;
        if (_studyTab == StudyModeTab.dictation) {
          _studyTab = StudyModeTab.subtitles;
        }
      });
    });
    _releaseGraphicsCache = PlayerGraphicsCache.acquire();
    state = PlayerMockState(initialStartTime: widget.initialStartTime);
    // Intent to play as soon as the decoder is ready (avoids a paused first frame).
    state.isPlaying = widget.autoPlay;
    _syncSettingsToState(ref.read(learningSettingsProvider));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _registerCompanionMediaHost();
    });
    ref.listenManual<String>(
      learningSettingsProvider.select(
        (LearningSettingsState settings) => settings.subtitleLetterCase,
      ),
      (String? previous, String next) => _syncTranscriptReader(),
    );
    ref.listenManual<AsyncValue<SubtitleChunkHighlighter>>(
      subtitleChunkHighlighterProvider,
      (
        AsyncValue<SubtitleChunkHighlighter>? previous,
        AsyncValue<SubtitleChunkHighlighter> next,
      ) {
        final SubtitleChunkHighlighter? highlighter = next.asData?.value;
        if (highlighter != null) {
          _retagSubtitleMarks(highlighter);
        }
      },
    );
    ref.listenManual<SubtitleCompletionStatusState>(
      subtitleCompletionStatusProvider,
      (
        SubtitleCompletionStatusState? previous,
        SubtitleCompletionStatusState next,
      ) {
        final SubtitleCompletionEpisodeUi? fill = next.forEpisode(
          widget.episodeId,
        );
        if (!mounted) {
          return;
        }
        // Queue file may lag behind enqueue — keep local in-progress UI.
        // Cloud-only EN jobs never write a local Whisper row; tracker still
        // means busy, so never leave the empty-state ASR placeholder blank.
        if (fill == null) {
          final CloudSubtitleJobTrack? cloud = CloudSubtitleJobTracker.instance
              .forEpisode(widget.episodeId);
          if (cloud != null &&
              (_englishFillInFlight ||
                  _bilingualPipelineLabel == null ||
                  (_bilingualPipelineLabel ?? '').trim().isEmpty)) {
            setState(() {
              _englishFillInFlight = cloud.needEnglish;
              _bilingualPhase = BilingualPipelinePhase.asrProofreading;
              _bilingualPipelineLabel = kSubtitleCloudGenerationQueuedLabel;
              _bilingualPipelineProgress =
                  progressFractionForGpuSubtitleJobState('queued');
              _bilingualShowAiComplete = false;
            });
          }
          return;
        }
        final SubtitleCompletionEpisodeUi? prevFill = previous?.forEpisode(
          widget.episodeId,
        );
        if (fill.status == SubtitleCompletionStatus.done) {
          // Pull fresh EN/ZH (+ karaoke words) onto the open player.
          if (prevFill != null &&
              prevFill.status != SubtitleCompletionStatus.done) {
            unawaited(_reloadAsrSentencesAfterCompletion());
          }
          if (_englishFillInFlight ||
              _bilingualPipelineLabel != null ||
              _bilingualPipelineProgress != null) {
            setState(() {
              _englishFillInFlight = false;
              _bilingualPipelineLabel = null;
              _bilingualPipelineProgress = null;
              _bilingualPhase = BilingualPipelinePhase.completed;
            });
          }
          return;
        }
        if (fill.isFailed && _englishFillInFlight) {
          setState(() => _englishFillInFlight = false);
        }
        if (fill.isActive || fill.isFailed) {
          final bool linesHaveEnglish =
              state.lines.isNotEmpty &&
              state.lines
                          .where(
                            (PlayerSubtitleLine l) =>
                                looksEnglish(l.english) &&
                                !looksChinese(l.english),
                          )
                          .length *
                      2 >=
                  state.lines.length;
          final bool linesHaveChinese =
              state.lines.isNotEmpty &&
              state.lines
                          .where(
                            (PlayerSubtitleLine l) => looksChinese(l.chinese),
                          )
                          .length *
                      2 >=
                  state.lines.length;
          // Softsubs already on screen — drop stale「云端字幕未就绪」chip.
          if (fill.isFailed &&
              (linesHaveEnglish || linesHaveChinese) &&
              (fill.displayLabel.contains('云端字幕未就绪') ||
                  fill.displayLabel.contains('请稍后下拉刷新'))) {
            SubtitleCompletionStatusHub.instance.reportProgress(
              widget.episodeId,
              '字幕已加载',
              status: SubtitleCompletionStatus.done,
              needEnglish: false,
              needChinese: false,
            );
            CloudSubtitleJobTracker.instance.clear(widget.episodeId);
            setState(() {
              _englishFillInFlight = false;
              _bilingualPipelineLabel = null;
              _bilingualPipelineProgress = null;
              _bilingualPhase = BilingualPipelinePhase.completed;
              _bilingualShowAiComplete = false;
            });
            return;
          }
          // Softsub/display Chinese already present — never keep「翻译中文」UI.
          if (fill.needChinese && linesHaveChinese && !fill.isFailed) {
            unawaited(_settleChineseFillIfAlreadyPresent());
            if (!fill.needEnglish) {
              return;
            }
          }
          final SubtitleFillProgressSummary? summary = next.activeFillProgress;
          // Prefer episode detailLabel — compactLabel like「已完成3（7%）/16」
          // wipes 英文/云端 keywords and made AI英文 think generation was idle.
          final String label = fill.isFailed
              ? fill.displayLabel
              : (summary?.detailLabel ?? fill.displayLabel);
          final double? progress = fill.isFailed
              ? null
              : (summary?.overallProgress ??
                    _progressFromProofreadLabel(fill.displayLabel) ??
                    fill.progressFraction ??
                    0.08);
          if (_bilingualPipelineLabel != label ||
              _bilingualPipelineProgress != progress) {
            setState(() {
              _bilingualPhase = fill.isFailed
                  ? BilingualPipelinePhase.idle
                  : BilingualPipelinePhase.asrProofreading;
              _bilingualPipelineLabel = label;
              _bilingualPipelineProgress = progress;
              _bilingualShowAiComplete = false;
            });
          }
        }
      },
    );
    PlayerSystemMediaControls.bind(
      onPlay: _handleSystemPlay,
      onPause: _handleSystemPause,
      onToggle: _handleTogglePlaying,
      onNext: _handleNextLine,
      onPrevious: _handlePreviousLine,
    );
    SubtitleCompletionScheduler.instance.setPlayerActive(false);
    _loadEpisodeResources();
  }

  void _syncSettingsToState(LearningSettingsState settings) {
    state
      ..selectSpeed(settings.playbackSpeed)
      ..subtitleDelayMs = settings.subtitleDelayMs
      ..setSubtitleMode(settings.subtitleMode);
  }

  void _registerCompanionMediaHost() {
    final CompanionMediaHostRegistry host =
        ref.read(companionMediaHostRegistryProvider);
    _mediaHost = host;
    host.pauseVideo = _pauseVideoForTeach;
    host.resumeVideo = _resumeVideoAfterTeach;
    host.currentVideoLaunch = () {
      if (!state.hasLines) return null;
      final int idx = state.activeLineIndex.clamp(0, state.lines.length - 1);
      return banxueLaunchFromSubtitle(
        line: state.lines[idx],
        episodeId: widget.episodeId,
        allLines: state.lines,
      );
    };
  }

  Future<void> _refreshKpBadges(List<PlayerSubtitleLine> lines) async {
    final VideoKpSidecar? sidecar =
        await videoKpSidecarLoader.loadForEpisodeId(widget.episodeId);
    if (!mounted) return;
    if (sidecar == null) {
      if (_kpCueStartMs.isNotEmpty) {
        setState(() => _kpCueStartMs = <int>{});
      }
      return;
    }
    final Set<int> next = sidecar.badgeStartMsForLines(
      lines.map(
        (PlayerSubtitleLine l) => (
          startMs: l.startMs,
          endMs: l.endMs,
          english: l.english,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _kpCueStartMs = next);
  }

  @override
  void dispose() {
    // WidgetRef is already detached at this point. Only release our own host.
    final host = _mediaHost;
    if (host != null && host.pauseVideo == _pauseVideoForTeach) {
      host.clearVideo();
    }
    final ear = _earController;
    final session = _earSession;
    if (ear != null && session != null) {
      scheduleMicrotask(() {
        unawaited(ear.closeIfCurrent(session));
      });
    }
    final Player? live = _videoPlayer;
    if (live != null) {
      unawaited(live.pause());
      unawaited(live.stop());
    }
    _playhead.dispose();
    SubtitleCompletionScheduler.instance.setPlayerActive(false);
    _aiSubtitleCancellationToken?.cancel();
    _englishFillCancellationToken?.cancel();
    _ocrPersistDebounce?.cancel();
    _dubWindowTimer?.cancel();
    unawaited(_dubPositionSubscription?.cancel());
    unawaited(_dubOverlayPlayer?.dispose());
    unawaited(_dubMixPlayer?.dispose());
    final List<PlayerSubtitleLine>? pending = _pendingOcrPersistLines;
    if (pending != null) {
      unawaited(_persistCompletedBilingualSubtitles(pending));
    }
    unawaited(_bilingualPipeline?.dispose());
    _bilingualPipeline = null;
    PlayerSystemMediaControls.unbind();
    unawaited(_disposeVideo().whenComplete(_releaseGraphicsCache));
    _transcriptReaderSession.dispose();
    _fullscreenStudyRevision.dispose();
    _fullscreenVideoRevision.dispose();
    super.dispose();
  }

  void _notifyFullscreenVideoHost() {
    if (!_isFullscreenOpen) {
      return;
    }
    _fullscreenVideoRevision.value++;
  }

  void _syncIdleSchedulerWithPlayback(bool isPlaying) {
    SubtitleCompletionScheduler.instance.setPlayerActive(isPlaying);
  }

  void _scheduleOcrSubtitlePersist(List<PlayerSubtitleLine> lines) {
    _pendingOcrPersistLines = lines;
    _ocrPersistDebounce?.cancel();
    _ocrPersistDebounce = Timer(const Duration(milliseconds: 700), () {
      final List<PlayerSubtitleLine>? pending = _pendingOcrPersistLines;
      _pendingOcrPersistLines = null;
      if (pending == null || !mounted) {
        return;
      }
      unawaited(_persistCompletedBilingualSubtitles(pending));
    });
  }

  Future<void> _loadEpisodeResources() async {
    final List<LibraryCourseData> courses = ref.read(libraryCatalogProvider);
    PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: courses,
      episodeId: widget.episodeId,
    );
    if (!resource.hasEpisode &&
        widget.episodeId.startsWith('oral_core_9000-')) {
      final LibraryCatalogNotifier catalog = ref.read(
        libraryCatalogProvider.notifier,
      );
      try {
        final series = await ref.read(oralCoreSeriesProvider.future);
        if (!mounted) return;
        await catalog.ensureOralCoreCourse(series);
      } catch (_) {
        // Existing playback fallbacks still apply if the course cannot load.
      }
      if (!mounted) return;
      resource = resolvePlayerCourseForEpisode(
        courses: ref.read(libraryCatalogProvider),
        episodeId: widget.episodeId,
      );
    }

    String? initialStartTime =
        widget.initialStartTime ??
        ((resource.episode?.completed ?? false)
            ? null
            : resource.episode?.progressTimeStr);
    _videoAsset = resource.videoAsset;

    if (widget.onlinePreview) {
      // 小鹦式开播：视频先流式起来，softsub 并行挂上，不堵首帧。
      state.positionMs = PlayerMockState.parseTimestampToMsPublic(initialStartTime) ?? 0;
      state.isPlaying = widget.autoPlay;
      setState(() => _isBootstrapping = false);
      final Future<void> videoInitFuture = _initVideo();
      unawaited(_attachCatalogSoftsubsForPreview(resource));
      await videoInitFuture;
      return;
    }

    // Explicit sentence links must win over remote resume.
    if (widget.initialStartTime == null) {
      // Cloud progress last-write-wins by updated_at (fallback: farther position).
      // Hard-cap so a slow/unreachable API cannot freeze「正在打开课程…」.
      try {
        final ProgressSyncService sync = ref.read(progressSyncServiceProvider);
        final Map<String, AcquireProgressDto> remote = await sync
            .pullIndexed()
            .timeout(const Duration(seconds: 2));
        final AcquireProgressDto? row = remote[widget.episodeId];
        final int localMs =
            PlayerMockState.parseTimestampToMsPublic(initialStartTime) ?? 0;
        final AcquireProgressDto? winner = await sync.pickWinner(
          lessonId: widget.episodeId,
          localPositionSec: localMs / 1000.0,
          remote: row,
        );
        if (winner != null) {
          initialStartTime = StudyBottomControls.formatClock(
            Duration(milliseconds: (winner.positionSec * 1000).round()),
          );
          await sync.rememberLocal(
            lessonId: widget.episodeId,
            positionSec: winner.positionSec,
            updatedAt: winner.updatedAt.toUtc(),
            completed: winner.completed,
          );
        }
      } catch (_) {}

    }
    if (!mounted) return;
    // Bilibili: pull official subs + force local MP4 before the player opens.
    String? enSub = resource.englishSubtitleAsset;
    String? zhSub = resource.chineseSubtitleAsset;
    if (!isUsableSubtitlePath(enSub) || !isUsableSubtitlePath(zhSub)) {
      final ({String? en, String? zh}) guessed = _guessOssSoftsubsBesideVideo(
        resource.videoAsset ?? resource.episode?.sourceUrl,
      );
      enSub ??= guessed.en;
      zhSub ??= guessed.zh;
    }
    // Netdisk: /api/imports/{id}/srt needs auth — pull to local files first so
    // the player does not treat softsubs as missing and start ASR.
    final LibraryCourseData? netdiskCourse = resource.course;
    if (netdiskCourse != null &&
        (netdiskCourse.id.startsWith('netdisk-series-') ||
            isNetdiskCourse(netdiskCourse))) {
      try {
        await materializeNetdiskSoftsubs(
          api: ref.read(acquireApiClientProvider),
          catalog: ref.read(libraryCatalogProvider.notifier),
          courseId: netdiskCourse.id,
          episode: resource.episode,
          importId:
              parseNetdiskImportIdFromUrl(resource.videoAsset) ??
              parseNetdiskImportIdFromUrl(enSub) ??
              parseNetdiskImportIdFromUrl(zhSub),
          // Never block 美剧开播 on Subliminal/Shooter (can hang 30–90s).
          allowOnlineFetch: false,
        ).timeout(const Duration(seconds: 8));
        resource = resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
        enSub = resource.englishSubtitleAsset;
        zhSub = resource.chineseSubtitleAsset;
      } catch (_) {}
    }
    // Never keep another episode's CC after 合集 local MP4 overwrite.
    final ({String? en, String? zh, bool dropped}) filtered =
        await _filterForeignSubtitles(
          resource: resource,
          enSub: enSub,
          zhSub: zhSub,
        );
    enSub = filtered.en;
    zhSub = filtered.zh;
    if (filtered.dropped) {
      resource = resolvePlayerCourseForEpisode(
        courses: ref.read(libraryCatalogProvider),
        episodeId: widget.episodeId,
      );
    }
    final bool multiBili =
        (resource.course?.episodes.length ?? 0) > 1 &&
        ((resource.course?.category == 'bilibili') ||
            (resource.course?.sourceLabel.toLowerCase().contains('bilibili') ??
                false) ||
            (resource.course?.id.startsWith('bilibili-') ?? false));
    final String? resyncKey = bilibiliEpisodeCacheKey(
      course: resource.course,
      episode: resource.episode,
      videoAsset: resource.videoAsset ?? _videoAsset,
      sourceUrl: resource.episode?.sourceUrl,
    );
    final bool needsResync =
        multiBili &&
        await consumeBilibiliSubtitleResyncNeeded(
          episodeId: widget.episodeId,
          sourceKey: resyncKey,
        );
    if (needsResync) {
      // ignore: avoid_print
      print(
        'bilibili.episode cold-resync ep=${widget.episodeId} key=$resyncKey '
        '(keep softsubs; user may regenerate manually)',
      );
      // Do not auto-wipe official softsubs or catalog links. Re-prepare may
      // refresh aligned CC; wrong files stay until the user regenerates.
      resource = resolvePlayerCourseForEpisode(
        courses: ref.read(libraryCatalogProvider),
        episodeId: widget.episodeId,
      );
    }
    // needsResync only marks the cold-open once — do not force prepare when
    // local official EN already exists (合集分集 numberStr ≠ multi-P ?p=).
    ({String? enPath, String? zhPath})? recoveredSubtitles;
    if (enSub == null || zhSub == null) {
      final ids = resolveBilibiliSharedSubtitleIds(
        course: resource.course,
        episode: resource.episode,
        videoAsset: resource.videoAsset,
      );
      if (ids != null) {
        recoveredSubtitles = await tryApplySharedBilibiliSubtitles(
          api: ref.read(acquireApiClientProvider),
          ids: ids,
          existingEnPath: enSub,
          existingZhPath: zhSub,
          expectedDurationSec: () {
            final int minutes = resource.episode?.durationMinutes ?? 0;
            return minutes > 0 ? minutes * 60 : null;
          }(),
        ).timeout(const Duration(seconds: 5), onTimeout: () => null);
        if (!mounted) return;
        enSub ??= recoveredSubtitles?.enPath;
        zhSub ??= recoveredSubtitles?.zhPath;
      }
    }
    if (_needsBilibiliPrepare(resource) &&
        isUsableLocalVideoPath(resource.videoAsset) &&
        !resource.course!.id.startsWith('bilibili-')) {
      if (mounted) {
        setState(() {
          _videoLoading = true;
          _videoErrorText = '正在准备 B 站本地视频与字幕…';
          _isBootstrapping = false;
        });
      }
      final BilibiliEpisodePrepareResult prepared =
          await _prepareBilibiliEpisodeAssets(resource);
      if (!mounted) {
        return;
      }
      // Prefer freshly prepared official tracks over recovered/shared packs
      // (shared bare-BV packs were a 合集串台 vector).
      if ((prepared.enSubtitlePath ?? '').isNotEmpty) {
        enSub = prepared.enSubtitlePath;
      } else {
        enSub ??= recoveredSubtitles?.enPath;
      }
      if ((prepared.zhSubtitlePath ?? '').isNotEmpty) {
        zhSub = prepared.zhSubtitlePath;
      } else {
        zhSub ??= recoveredSubtitles?.zhPath;
      }
      if ((prepared.localVideoPath ?? '').isNotEmpty) {
        _videoAsset = prepared.localVideoPath;
      }
      if ((prepared.note ?? '').isNotEmpty) {
        final String note = prepared.note!;
        setState(() => _videoErrorText = note);
        if ((prepared.localVideoPath ?? '').isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) {
              return;
            }
            final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
              context,
            );
            messenger.hideCurrentSnackBar();
            messenger.showSnackBar(
              SnackBar(
                content: Text(note),
                duration: const Duration(seconds: 4),
              ),
            );
          });
        }
      }
      // Refresh resource after catalog persist.
      resource = resolvePlayerCourseForEpisode(
        courses: ref.read(libraryCatalogProvider),
        episodeId: widget.episodeId,
      );
    }

    // Open the decoder while subtitle files load — less blank wait before play.
    int resumeMs =
        PlayerMockState.parseTimestampToMsPublic(initialStartTime) ?? 0;
    if (widget.courseId != null && widget.unitId != null) {
      final CourseUnitProgress progress = await CourseUnitProgress.load(
        widget.courseId!,
        widget.unitId!,
      );
      _courseWatchedMs = progress.watchedMs;
      final int start = widget.courseStartMs ?? 0;
      final int end = widget.courseEndMs ?? 0;
      if (widget.initialStartTime == null && progress.positionMs >= start && progress.positionMs < end) {
        resumeMs = progress.positionMs;
        initialStartTime = formatSrtTimestamp(resumeMs);
      }
    }
    if (resumeMs > 0) {
      state.positionMs = resumeMs;
    }
    if (widget.autoPlay) {
      state.isPlaying = true;
    }
    final Future<void> videoInitFuture = _initVideo();

    // Page-aware expectKey is the source of truth (not bare playingKey alone).
    final String? expectKey =
        bilibiliEpisodeCacheKey(
          course: resource.course,
          episode: resource.episode,
          videoAsset: _videoAsset ?? resource.videoAsset,
          sourceUrl: resource.episode?.sourceUrl,
        ) ??
        resyncKey;
    final String? sourceForAccept = bilibiliSourceForEpisode(
      course: resource.course,
      episode: resource.episode,
      videoAsset: _videoAsset ?? resource.videoAsset,
    );
    enSub = acceptEpisodeSubtitlePath(
      path: enSub,
      sourceUrl: sourceForAccept ?? resource.episode?.sourceUrl,
      course: resource.course,
      episode: resource.episode,
      videoAsset: _videoAsset ?? resource.videoAsset,
      sourceKey: expectKey,
    );
    zhSub = acceptEpisodeSubtitlePath(
      path: zhSub,
      sourceUrl: sourceForAccept ?? resource.episode?.sourceUrl,
      course: resource.course,
      episode: resource.episode,
      videoAsset: _videoAsset ?? resource.videoAsset,
      sourceKey: expectKey,
    );
    List<PlayerSubtitleLine> resolvedLines = const <PlayerSubtitleLine>[];
    bool officialEnglish = false;
    // Rediscover on-disk official softsubs when catalog/tracks were stale —
    // then re-gate so a wrong-page rediscovery cannot reattach 串台 CC.
    final String? officialSourceKey = _episodeSourceKey(resource) ?? expectKey;
    if (!isUsableSubtitlePath(enSub)) {
      enSub = acceptEpisodeSubtitlePath(
        path: await existingOfficialBilibiliSubtitle(
          idKey: officialSourceKey,
          fileName: 'en.srt',
        ),
        sourceUrl: sourceForAccept ?? resource.episode?.sourceUrl,
        course: resource.course,
        episode: resource.episode,
        videoAsset: _videoAsset ?? resource.videoAsset,
        sourceKey: officialSourceKey,
      );
    }
    if (!isUsableSubtitlePath(zhSub)) {
      zhSub = acceptEpisodeSubtitlePath(
        path: await existingOfficialBilibiliSubtitle(
          idKey: officialSourceKey,
          fileName: 'zh.srt',
        ),
        sourceUrl: sourceForAccept ?? resource.episode?.sourceUrl,
        course: resource.course,
        episode: resource.episode,
        videoAsset: _videoAsset ?? resource.videoAsset,
        sourceKey: officialSourceKey,
      );
    }
    if (isUsableSubtitlePath(enSub) || isUsableSubtitlePath(zhSub)) {
      unawaited(
        _persistBilibiliEpisodeAssets(
          resource: resource,
          enSubtitlePath: enSub,
          zhSubtitlePath: zhSub,
          sourceUrl: resource.episode?.sourceUrl,
        ),
      );
    }
    final SubtitleSourceDecision sourcePolicy =
        SubtitleSourcePolicy.decideEpisode(
          episode: resource.episode,
          course: resource.course,
          sourceUrl: resource.episode?.sourceUrl,
          videoAsset: resource.videoAsset ?? _videoAsset,
        );
    // Prefer official softsubs whenever present. Speech ASR only fills gaps.
    final bool preferSpeech = sourcePolicy.ignoreAllOfficialSoftsubs;
    final bool hardsubHint = SubtitleSourcePolicy.isHardsubHint(
      episode: resource.episode,
      course: resource.course,
      sourceUrl: resource.episode?.sourceUrl,
      videoAsset: resource.videoAsset ?? _videoAsset,
      title: resource.episode?.title,
    );
    if (isUsableSubtitlePath(enSub)) {
      try {
        final List<PlayerSubtitleLine> englishLines = await loadSubtitleLines(
          enSub!,
        );
        List<PlayerSubtitleLine> chineseLines = const <PlayerSubtitleLine>[];
        if (isUsableSubtitlePath(zhSub)) {
          chineseLines = await loadSubtitleLines(zhSub!);
        }
        resolvedLines = mergeSubtitleLines(
          englishLines: englishLines,
          chineseLines: chineseLines,
        );
        officialEnglish = resolvedLines.any(
          (PlayerSubtitleLine line) => isReliableOcrEnglish(line.english),
        );
      } catch (e) {
        // ignore: avoid_print
        print('bilibili.prepare load en/zh subs error: $e');
        resolvedLines = const <PlayerSubtitleLine>[];
      }
    } else if (isUsableSubtitlePath(zhSub) && !preferSpeech) {
      // Chinese-only official track (non-hardsub): show until Whisper/AI runs.
      try {
        resolvedLines = normalizeChineseOnlySubtitleLines(
          await loadSubtitleLines(zhSub!),
        );
      } catch (e) {
        // ignore: avoid_print
        print('bilibili.prepare load zh-only subs error: $e');
        resolvedLines = const <PlayerSubtitleLine>[];
      }
    }
    if (resolvedLines.isEmpty &&
        (resource.course?.id.startsWith('youtube-') ?? false)) {
      final id = YoutubeImport.extractVideoId(
        resource.episode?.sourceUrl ?? '',
      );
      if (id != null) {
        try {
          final api = ref.read(acquireApiClientProvider);
          final assets = await api.listPersonalImports().timeout(
            const Duration(seconds: 5),
          );
          final asset = assets
              .where(
                (item) =>
                    item.source == 'youtube' &&
                    item.externalId == id &&
                    item.hasEn,
              )
              .firstOrNull;
          if (asset != null) {
            final en = await api.fetchPersonalImportSrt(
              importId: asset.id,
              lang: 'en',
            );
            final zh = asset.hasZh
                ? await api.fetchPersonalImportSrt(
                    importId: asset.id,
                    lang: 'zh',
                  )
                : null;
            resolvedLines = mergeSubtitleLines(
              englishLines: parseSubtitleLines(en ?? ''),
              chineseLines: parseSubtitleLines(zh ?? ''),
            );
            officialEnglish = resolvedLines.isNotEmpty;
          }
        } catch (_) {
          // Playback remains available while cloud subtitles are unreachable.
        }
        if (!mounted) return;
      }
    }
    if (!preferSpeech &&
        !resolvedLines.any(
          (PlayerSubtitleLine line) => looksChinese(line.chinese),
        )) {
      final String? officialZh = await existingOfficialBilibiliSubtitle(
        idKey: officialSourceKey,
        fileName: 'zh.srt',
      );
      if (officialZh != null) {
        try {
          final List<PlayerSubtitleLine> zhOnly =
              normalizeChineseOnlySubtitleLines(
                await loadSubtitleLines(officialZh),
              );
          // Never wipe already-loaded English — merge ZH onto EN timeline.
          if (officialEnglish && resolvedLines.isNotEmpty) {
            resolvedLines = mergeSubtitleLines(
              englishLines: resolvedLines,
              chineseLines: zhOnly,
            );
          } else {
            resolvedLines = zhOnly;
          }
        } catch (e) {
          // ignore: avoid_print
          print('bilibili official zh load error: $e');
        }
      }
    }
    // Official Chinese cues are the timeline. Cached OCR must not replace them.
    if (_linesMissingEnglish(resolvedLines)) {
      final List<PlayerSubtitleLine>? persisted =
          await _loadPersistedBilingualSubtitleFiles();
      if (persisted != null && persisted.isNotEmpty) {
        final bool officialChinese = resolvedLines.any(
          (PlayerSubtitleLine line) => looksChinese(line.chinese),
        );
        final bool trustTranslation = await persistedEnglishIsZhTranslation(
          episodeId: widget.episodeId,
        );
        resolvedLines = officialChinese
            ? subtitleBaseFromOfficialChinese(
                officialChinese: resolvedLines,
                cachedLines: persisted,
                cachedEnglishIsTranslation: trustTranslation,
              )
            : persisted;
      }
    }
    Map<int, List<PlayerSubtitleLine>> asrFragments =
        const <int, List<PlayerSubtitleLine>>{};
    bool usingAsrSentences = false;
    bool strippedHardsubChinese = false;
    final MergedSubtitleBundle? asrBundle = await loadAsrSentenceSubtitles(
      episodeId: widget.episodeId,
      sourceKey: _episodeSourceKey(resource),
      videoFingerprint: videoFileFingerprint(
        _videoAsset ?? resource.videoAsset,
      ),
    );
    // Official softsubs win when present. ASR only fills when English is missing.
    if (asrBundle != null &&
        asrBundle.sentences.isNotEmpty &&
        !officialEnglish) {
      resolvedLines = asrBundle.sentenceLines;
      asrFragments = asrBundle.fragmentsBySentenceStartMs();
      usingAsrSentences = true;
      officialEnglish = false;
      final ({List<PlayerSubtitleLine> lines, bool strippedChinese}) repaired =
          await repairHardsubAsrDisplayLines(
            lines: resolvedLines,
            episodeId: widget.episodeId,
            videoPath: _videoAsset ?? resource.videoAsset,
            settings: ref.read(learningSettingsProvider),
            hardsub: hardsubHint,
            sourceKey: _episodeSourceKey(resource),
            bilibiliCookieHeader: ref
                .read(learningSettingsProvider)
                .resolvedBilibiliCookieHeader,
          );
      resolvedLines = repaired.lines;
      strippedHardsubChinese = repaired.strippedChinese;
      if (repaired.strippedChinese) {
        // ignore: avoid_print
        print(
          'bilibili.episode strip softsub ZH under hardsub ASR '
          'ep=${widget.episodeId}',
        );
      }
      // ASR English + official ZH softsub: always try merge when ZH is missing.
      if (!resolvedLines.any(
        (PlayerSubtitleLine l) => looksChinese(l.chinese),
      )) {
        String? officialZhPath = isUsableSubtitlePath(zhSub) ? zhSub : null;
        officialZhPath ??= await existingOfficialBilibiliSubtitle(
          idKey: officialSourceKey,
          fileName: 'zh.srt',
        );
        // Uppercased cache folders still hold the right zh.srt — try aliases.
        officialZhPath ??= await existingOfficialBilibiliSubtitle(
          idKey: (officialSourceKey ?? '').toUpperCase(),
          fileName: 'zh.srt',
        );
        if (isUsableSubtitlePath(officialZhPath)) {
          try {
            final List<PlayerSubtitleLine> zhOnly =
                normalizeChineseOnlySubtitleLines(
                  await loadSubtitleLines(officialZhPath!),
                );
            if (zhOnly.any((PlayerSubtitleLine l) => looksChinese(l.chinese))) {
              resolvedLines = mergeSubtitleLines(
                englishLines: resolvedLines,
                chineseLines: zhOnly,
              );
              strippedHardsubChinese = false;
              zhSub = officialZhPath;
            }
          } catch (e) {
            // ignore: avoid_print
            print('bilibili.episode merge official ZH onto ASR error: $e');
          }
        }
      }
    }
    _manualEnglishByStartMs
      ..clear()
      ..addAll(await loadManualEnglishLocks(episodeId: widget.episodeId));
    _manualChineseByStartMs
      ..clear()
      ..addAll(await loadManualChineseLocks(episodeId: widget.episodeId));
    _lineNotesByStartMs
      ..clear()
      ..addAll(await loadEpisodeLineNotes(episodeId: widget.episodeId));
    if (_manualEnglishByStartMs.isNotEmpty) {
      resolvedLines = keepManualEnglish(
        lines: resolvedLines,
        manualEnglishByStartMs: _manualEnglishByStartMs,
      );
    }
    if (_manualChineseByStartMs.isNotEmpty) {
      resolvedLines = keepManualChinese(
        lines: resolvedLines,
        manualChineseByStartMs: _manualChineseByStartMs,
      );
    }
    // Reject wrong official/AI CC before first paint (e.g. 3-min phone-review
    // AI-zh on a ~13-min English hardsub lesson). Prefer real video duration;
    // never wipe curated ECS skill-module SRTs via catalog placeholders.
    final String courseIdForSubs = resource.course?.id ?? '';
    final bool officialSkillSubs =
        OfficialSkillCourseMedia.isOfficialSkillSeries(courseIdForSubs) ||
        OfficialSkillCourseMedia.isOfficialSkillSeries(widget.episodeId);
    final bool hasReliableEn = resolvedLines.any(
      (PlayerSubtitleLine line) => isReliableOcrEnglish(line.english),
    );
    final bool chineseOnlySoft =
        resolvedLines.any(
          (PlayerSubtitleLine line) => looksChinese(line.chinese),
        ) &&
        !hasReliableEn;
    final bool dropDurationMismatch = shouldDropSoftsubsForDurationMismatch(
      officialSkillSeries: officialSkillSubs,
      videoDurationMs: _videoDuration.inMilliseconds,
      subtitleEndMs: subtitleLinesEndMs(resolvedLines),
    );
    final SubtitleSourceDecision loadDecision =
        SubtitleSourcePolicy.refineLoaded(
          base: sourcePolicy,
          hasReliableEnglish: hasReliableEn,
          chineseOnlySoft: chineseOnlySoft,
          durationMismatch: dropDurationMismatch,
          usingAsrSentences: usingAsrSentences,
        );
    if (loadDecision.dropLoadedSoftsubs && resolvedLines.isNotEmpty) {
      // ignore: avoid_print
      print(
        'bilibili.episode drop 串台 CC ep=${widget.episodeId} '
        'reason=${loadDecision.reason}',
      );
      resolvedLines = const <PlayerSubtitleLine>[];
      officialEnglish = false;
      usingAsrSentences = false;
      asrFragments = const <int, List<PlayerSubtitleLine>>{};
      unawaited(() async {
        try {
          await deletePersistedBilingualSubtitleFiles(
            episodeId: widget.episodeId,
          );
        } catch (_) {}
        final String courseId = resource.course?.id ?? '';
        // Never clear catalog softsub paths for official skill courses —
        // those point at ECS `/media/course/...` and must stay restorable.
        if (courseId.isNotEmpty &&
            !OfficialSkillCourseMedia.isOfficialSkillSeries(courseId) &&
            !OfficialSkillCourseMedia.isOfficialSkillSeries(widget.episodeId)) {
          try {
            await ref
                .read(libraryCatalogProvider.notifier)
                .updateEpisodeLocalMedia(
                  courseId: courseId,
                  episodeId: widget.episodeId,
                  clearSubtitles: true,
                );
          } catch (_) {}
        }
      }());
    }
    if (!mounted) {
      return;
    }

    if (courseIdForSubs.isNotEmpty && resolvedLines.length >= 8) {
      unawaited(ref.read(videoDifficultyProvider.notifier)
          .notePlayback(courseIdForSubs, resolvedLines));
    }
    setState(() {
      state
        ..loadLines(resolvedLines, initialStartTime: initialStartTime)
        ..setSubtitleMode(
          _linesMissingEnglish(resolvedLines)
              ? SubtitleDisplayMode.bilingual
              : SubtitleDisplayMode.normalize(
                  ref.read(learningSettingsProvider).subtitleMode,
                ),
        )
        ..isPlaying = widget.autoPlay && (_videoAsset?.isNotEmpty ?? false);
      if (widget.initialLoopSentence) {
        _loopSettings = const StudyLoopSettings(mode: StudyLoopMode.sentence);
        state.isLooping = true;
      }
      _usingAiSubtitles = usingAsrSentences;
      _usingAsrSentences = usingAsrSentences;
      _asrFragmentsBySentenceStartMs = asrFragments;
      _hasOfficialEnglish = officialEnglish;
      _referenceSubtitleLines = resolvedLines;
      _isBootstrapping = false;
      if (!usingAsrSentences &&
          !hasReliableEn &&
          !(resource.course?.id.startsWith('bilibili-') ?? false) &&
          !(resource.course?.id.startsWith('youtube-') ?? false)) {
        _bilingualPhase = BilingualPipelinePhase.asrProofreading;
        _bilingualPipelineLabel = '正在用语音补全英文字幕…';
        _bilingualShowAiComplete = false;
      } else if (strippedHardsubChinese ||
          (usingAsrSentences &&
              resolvedLines.isNotEmpty &&
              resolvedLines.every(
                (PlayerSubtitleLine l) => !looksChinese(l.chinese),
              ))) {
        _bilingualPhase = BilingualPipelinePhase.asrProofreading;
        _bilingualPipelineLabel = '导入后台补中文中…';
        _bilingualShowAiComplete = false;
      } else {
        _bilingualPhase = BilingualPipelinePhase.idle;
        _bilingualPipelineLabel = null;
        _bilingualShowAiComplete = false;
      }
    });
    unawaited(_syncEpisodeDueClips());
    unawaited(_refreshKpBadges(resolvedLines));
    if (resource.episode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
        ref.read(lastLearningEpisodeProvider.notifier).record(widget.episodeId);
        final String videoKey = widget.episodeId.trim();
        if (videoKey.isNotEmpty) {
          ref
              .read(learningActivityProvider.notifier)
              .recordVideoWatched(videoKey: videoKey);
          final AuthSessionState auth = ref.read(authSessionProvider);
          if (auth.isLoggedIn) {
            final LibraryEpisodeItem? ep = resource.episode;
            final String? sourceUrl = ep?.sourceUrl;
            final bool isBili =
                sourceUrl != null &&
                (sourceUrl.contains('bilibili.com') ||
                    sourceUrl.contains('b23.tv'));
            unawaited(() async {
              try {
                await ref
                    .read(acquireApiClientProvider)
                    .reportCommunityContentEngage(
                      day: DateTime.now().toIso8601String().substring(0, 10),
                      contentType: 'video',
                      contentKey: videoKey,
                      title: ep?.title ?? resource.course?.title ?? videoKey,
                      coverUrl:
                          ep?.coverImage ?? resource.course?.coverImage ?? '',
                      openUrl: sourceUrl ?? '',
                      source: isBili ? 'bilibili' : 'import',
                    );
              } catch (_) {}
            }());
          }
        }
        if (widget.videoPlanActivity == 'coach') {
          if (state.lines.any((line) => line.english.trim().isNotEmpty)) {
            unawaited(_openOralCoach(resource, state.activeLine));
          } else {
            _showMessage('本集暂无可用于交流的英文字幕');
          }
        } else if (widget.videoPlanActivity == 'shadowing' ||
            widget.videoPlanActivity == 'shadow' ||
            widget.videoPlanActivity == 'dub' ||
            widget.videoPlanActivity == 'dubbing') {
          if (state.hasLines) {
            unawaited(
              _openShadowingPractice(
                lineIndex: state.activeLineIndex,
                dubbing:
                    widget.videoPlanActivity == 'dub' ||
                    widget.videoPlanActivity == 'dubbing',
              ),
            );
          }
        }
      });
    }
    // Empty / missing sides → import queue Whisper. Existing Chinese is kept.
    final bool missingChineseSide =
        resolvedLines.isNotEmpty &&
        resolvedLines.every((PlayerSubtitleLine l) => !looksChinese(l.chinese));
    final bool hasChineseCoverage =
        resolvedLines.isNotEmpty &&
        resolvedLines
                    .where((PlayerSubtitleLine l) => looksChinese(l.chinese))
                    .length *
                2 >=
            resolvedLines.length;
    // Official/ASR already shows Chinese — clear stale「正在翻译中文」UI and
    // settle any leftover needChinese-only queue row for this episode.
    if (hasChineseCoverage) {
      unawaited(_settleChineseFillIfAlreadyPresent());
    }
    if ((!usingAsrSentences &&
            (resolvedLines.isEmpty ||
                _linesMissingEnglish(resolvedLines) ||
                missingChineseSide)) ||
        strippedHardsubChinese ||
        (usingAsrSentences && missingChineseSide)) {
      unawaited(_ensureImportTimeSubtitleCompletion());
    }
    if (needsResync) {
      unawaited(
        markBilibiliSubtitleResyncDone(
          episodeId: widget.episodeId,
          sourceKey: expectKey ?? resyncKey,
        ),
      );
    }
    await videoInitFuture;
    if (mounted &&
        _videoReady &&
        state.isPlaying != _videoPlayer?.state.playing) {
      _applyPlaybackMode();
    }
  }

  bool _needsBilibiliPrepare(PlayerCourseLookupResult resource) {
    final LibraryCourseData? course = resource.course;
    if (course == null) {
      return false;
    }
    final bool isBili =
        course.category == 'bilibili' ||
        course.sourceLabel.toLowerCase().contains('bilibili') ||
        course.id.startsWith('bilibili-');
    if (!isBili) {
      return false;
    }
    final bool isSeason = course.id.startsWith('bilibili-season-');
    final String? source = bilibiliSourceForEpisode(
      course: course,
      episode: resource.episode,
      videoAsset: resource.videoAsset,
    );
    // UGC 合集: numberStr is episode index, NOT multi-P ?p=.
    final int page = isSeason
        ? (BilibiliImport.extractPage(source ?? '') ?? 1)
        : (BilibiliImport.extractPage(source ?? '') ??
              int.tryParse(resource.episode?.numberStr ?? '') ??
              1);
    // Multi-P P2+ must re-pull page-scoped official CC (folder may look right
    // while still holding an older page-1 download).
    if (page > 1) {
      return true;
    }
    final bool hasLocalVideo = isUsableLocalVideoPath(resource.videoAsset);
    final bool hasEnglish = isUsableSubtitlePath(resource.englishSubtitleAsset);
    final bool hasChinese = isUsableSubtitlePath(resource.chineseSubtitleAsset);
    // Official skill modules: ECS softsubs → open immediately (stream video,
    // never download-before-play / never block on B站 CC prepare).
    final String courseId = resource.course?.id ?? '';
    final String episodeId = resource.episode?.id ?? widget.episodeId;
    final bool officialCloudSubs =
        (OfficialSkillCourseMedia.isOfficialSkillSeries(courseId) ||
            OfficialSkillCourseMedia.isOfficialSkillSeries(episodeId)) &&
        (hasEnglish || hasChinese);
    if (officialCloudSubs) {
      return false;
    }
    // Local + real English: open immediately. Local + Chinese-only still
    // prepare once so official EN can be pulled before falling back to translate.
    if (hasLocalVideo && hasEnglish) {
      return false;
    }
    if (hasLocalVideo && hasChinese && !hasEnglish) {
      return true;
    }
    return !hasLocalVideo || (!hasEnglish && !hasChinese);
  }

  Future<void> _persistBilibiliEpisodeAssets({
    required PlayerCourseLookupResult resource,
    String? localVideoPath,
    String? enSubtitlePath,
    String? zhSubtitlePath,
    String? sourceUrl,
    bool clearSubtitles = false,
  }) async {
    final LibraryCourseData? course = resource.course;
    final LibraryEpisodeItem? episode = resource.episode;
    if (course == null || episode == null) {
      return;
    }
    final bool hasEn = isUsableSubtitlePath(enSubtitlePath);
    final bool hasZh = isUsableSubtitlePath(zhSubtitlePath);
    final bool hasVideo = isUsableLocalVideoPath(localVideoPath);
    if (!hasEn &&
        !hasZh &&
        !hasVideo &&
        !clearSubtitles &&
        (sourceUrl == null || sourceUrl.trim().isEmpty)) {
      return;
    }
    // Per-episode update so concurrent 合集 background downloads are not wiped.
    await ref
        .read(libraryCatalogProvider.notifier)
        .updateEpisodeLocalMedia(
          courseId: course.id,
          episodeId: episode.id,
          videoAsset: hasVideo ? localVideoPath : null,
          sourceUrl: sourceUrl,
          enSubtitlePath: hasEn ? enSubtitlePath : null,
          zhSubtitlePath: hasZh ? zhSubtitlePath : null,
          videoMissing: hasVideo ? false : null,
          clearSubtitles: clearSubtitles,
        );
  }

  /// Drop 串台 softsubs whose timeline does not cover this video.
  Future<void> _rejectSubtitlesThatExceedVideo(Duration mediaDuration) async {
    if (!mounted || !state.hasLines || mediaDuration.inMilliseconds <= 0) {
      return;
    }
    if (_usingAsrSentences) {
      return;
    }
    final int endMs = subtitleLinesEndMs(state.lines);
    final int mediaMs = mediaDuration.inMilliseconds;
    if (!subtitleTimelineMismatchesMedia(
      subtitleEndMs: endMs,
      mediaDurationMs: mediaMs,
    )) {
      return;
    }
    // ignore: avoid_print
    print(
      'bilibili.episode drop mismatched-duration 串台 ep=${widget.episodeId} '
      'subEndMs=$endMs mediaMs=$mediaMs',
    );
    setState(() {
      state.loadLines(const <PlayerSubtitleLine>[]);
      _usingAiSubtitles = false;
      _usingAsrSentences = false;
      _asrFragmentsBySentenceStartMs = const <int, List<PlayerSubtitleLine>>{};
      _hasOfficialEnglish = false;
      _referenceSubtitleLines = const <PlayerSubtitleLine>[];
      _bilingualPhase = BilingualPipelinePhase.asrProofreading;
      _bilingualPipelineLabel = '检测到串台字幕，已清除，正在重新生成…';
      _bilingualPipelineProgress = 0.08;
      _englishFillInFlight = true;
    });
    unawaited(
      deletePersistedBilingualSubtitleFiles(episodeId: widget.episodeId),
    );
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final String courseId = resource.course?.id ?? '';
    if (courseId.isNotEmpty) {
      unawaited(
        ref
            .read(libraryCatalogProvider.notifier)
            .updateEpisodeLocalMedia(
              courseId: courseId,
              episodeId: widget.episodeId,
              clearSubtitles: true,
            ),
      );
    }
    unawaited(
      enqueueSubtitleCompletionForEpisode(
        episodeId: widget.episodeId,
        videoPath: _videoAsset ?? resource.videoAsset,
        zhSubtitlePath: null,
        enSubtitlePath: null,
        sourceUrl: resource.episode?.sourceUrl,
        course: resource.course,
        episode: resource.episode,
        chip: SubtitleFillChip.english,
        bilibiliCookieHeader: ref
            .read(learningSettingsProvider)
            .resolvedBilibiliCookieHeader,
      ),
    );
    SubtitleCompletionScheduler.instance.kick(delay: Duration.zero);
    _showMessage('检测到串台字幕，已自动清除并重新生成');
  }

  /// Online preview must still load catalog softsubs (OSS/authorized cards).
  Future<void> _attachCatalogSoftsubsForPreview(
    PlayerCourseLookupResult resource,
  ) async {
    String? enSub = resource.englishSubtitleAsset;
    String? zhSub = resource.chineseSubtitleAsset;
    if (!isUsableSubtitlePath(enSub) || !isUsableSubtitlePath(zhSub)) {
      final ({String? en, String? zh}) guessed = _guessOssSoftsubsBesideVideo(
        resource.videoAsset ?? resource.episode?.sourceUrl,
      );
      enSub ??= guessed.en;
      zhSub ??= guessed.zh;
    }
    if (!isUsableSubtitlePath(enSub) && !isUsableSubtitlePath(zhSub)) {
      return;
    }
    try {
      List<PlayerSubtitleLine> resolved = const <PlayerSubtitleLine>[];
      bool officialEnglish = false;
      if (isUsableSubtitlePath(enSub)) {
        final List<PlayerSubtitleLine> englishLines =
            await loadSubtitleLines(enSub!);
        List<PlayerSubtitleLine> chineseLines = const <PlayerSubtitleLine>[];
        if (isUsableSubtitlePath(zhSub)) {
          chineseLines = await loadSubtitleLines(zhSub!);
        }
        resolved = mergeSubtitleLines(
          englishLines: englishLines,
          chineseLines: chineseLines,
        );
        officialEnglish = resolved.any(
          (PlayerSubtitleLine line) => isReliableOcrEnglish(line.english),
        );
      } else if (isUsableSubtitlePath(zhSub)) {
        resolved = normalizeChineseOnlySubtitleLines(
          await loadSubtitleLines(zhSub!),
        );
      }
      if (!mounted || resolved.isEmpty) {
        return;
      }
      setState(() {
        state
          ..replaceLines(resolved)
          ..setSubtitleMode(
            SubtitleDisplayMode.normalize(
              ref.read(learningSettingsProvider).subtitleMode,
            ),
          );
        _hasOfficialEnglish = officialEnglish;
        _referenceSubtitleLines = resolved;
        _usingAiSubtitles = false;
        _usingAsrSentences = false;
      });
    } catch (e) {
      // ignore: avoid_print
      print('preview.softsub load error: $e');
    }
  }

  /// When catalog omitted softsub URLs, guess oss-redirect next to the mp4.
  ({String? en, String? zh}) _guessOssSoftsubsBesideVideo(String? videoPath) {
    final String raw = (videoPath ?? '').trim();
    if (!looksLikeApiContentMediaPath(raw)) {
      return (en: null, zh: null);
    }
    final Uri? uri = Uri.tryParse(raw);
    final String rel = uri?.queryParameters['rel'] ?? '';
    if (rel.isEmpty || !rel.toLowerCase().endsWith('.mp4')) {
      return (en: null, zh: null);
    }
    final String enRel = softsubRelBesideVideo(rel, 'en');
    final String zhRel = softsubRelBesideVideo(rel, 'zh');
    String? en;
    String? zh;
    if (enRel.isNotEmpty) {
      en = Uri(
        path: uri!.path.isEmpty ? '/api/content/media/oss-redirect' : uri.path,
        queryParameters: <String, String>{'rel': enRel},
      ).toString();
    }
    if (zhRel.isNotEmpty) {
      zh = Uri(
        path: uri!.path.isEmpty ? '/api/content/media/oss-redirect' : uri.path,
        queryParameters: <String, String>{'rel': zhRel},
      ).toString();
    }
    return (en: en, zh: zh);
  }

  /// Drop catalog/persisted CC that belongs to a different BV than this episode.
  Future<({String? en, String? zh, bool dropped})> _filterForeignSubtitles({
    required PlayerCourseLookupResult resource,
    required String? enSub,
    required String? zhSub,
  }) async {
    final String? source = bilibiliSourceForEpisode(
      course: resource.course,
      episode: resource.episode,
      videoAsset: resource.videoAsset ?? _videoAsset,
    );
    if (source == null || source.isEmpty) {
      return (en: enSub, zh: zhSub, dropped: false);
    }
    final bool enForeign =
        isUsableSubtitlePath(enSub) &&
        !bilibiliSubtitleBelongsToSource(subtitlePath: enSub, source: source);
    final bool zhForeign =
        isUsableSubtitlePath(zhSub) &&
        !bilibiliSubtitleBelongsToSource(subtitlePath: zhSub, source: source);
    if (!enForeign && !zhForeign) {
      // Still pin durable sourceUrl when missing.
      if ((resource.episode?.sourceUrl ?? '').trim().isEmpty) {
        await _persistBilibiliEpisodeAssets(
          resource: resource,
          sourceUrl: source,
        );
      }
      return (en: enSub, zh: zhSub, dropped: false);
    }
    // ignore: avoid_print
    print(
      'bilibili.episode ignore foreign subs for load ep=${widget.episodeId} '
      'source=$source enForeign=$enForeign zhForeign=$zhForeign '
      '(keep files/catalog; user may regenerate)',
    );
    // Session load only — do not delete files or clear catalog links.
    return (
      en: enForeign ? null : enSub,
      zh: zhForeign ? null : zhSub,
      dropped: true,
    );
  }

  Future<BilibiliEpisodePrepareResult> _prepareBilibiliEpisodeAssets(
    PlayerCourseLookupResult resource,
  ) async {
    final BilibiliImportService service = BilibiliImportService.withCookie(
      ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader,
    );
    LibraryCourseData? course = resource.course;
    if (course != null) {
      try {
        final LibraryCourseData? expanded = await expandBilibiliCourseIfNeeded(
          service: service,
          course: course,
        );
        if (expanded != null) {
          await ref
              .read(libraryCatalogProvider.notifier)
              .importCourse(expanded);
          course = expanded;
          resource = resolvePlayerCourseForEpisode(
            courses: ref.read(libraryCatalogProvider),
            episodeId: widget.episodeId,
          );
          // If the old single-episode id vanished, prefer the episode that
          // already holds the imported local MP4 — not always index 0.
          if (resource.course == null) {
            final String fallbackId = _preferredExpandedEpisodeId(expanded);
            resource = resolvePlayerCourseForEpisode(
              courses: ref.read(libraryCatalogProvider),
              episodeId: fallbackId,
            );
          }
        }
      } catch (e) {
        // ignore: avoid_print
        print('bilibili.prepare expand pages error: $e');
      }
    }
    final LibraryCourseData? resolvedCourse = resource.course ?? course;
    final bool isSeason =
        resolvedCourse?.id.startsWith('bilibili-season-') ?? false;
    final String? rawSource =
        bilibiliSourceForEpisode(
          course: resolvedCourse,
          episode: resource.episode,
          videoAsset: resource.videoAsset,
        ) ??
        _bilibiliRecoverSource(resource.videoAsset ?? '') ??
        // Course description is ONE BV — never reuse it for other 合集分集.
        (isSeason
            ? null
            : _bilibiliRecoverSource(resolvedCourse?.description ?? ''));
    if (rawSource == null || rawSource.isEmpty) {
      return const BilibiliEpisodePrepareResult(
        note: '无法识别本集 B 站来源（合集分集需各自 BV）',
      );
    }
    String source = rawSource;
    // Catalog may hold uppercased BVs (view/playurl → 啥都木有). Repair via
    // aid= on the URL or UGC season archives, then persist the canonical URL.
    try {
      final String repaired = await repairBilibiliSourceCase(
        service: service,
        source: source,
        course: resolvedCourse,
        episode: resource.episode,
      );
      if (repaired != source) {
        // ignore: avoid_print
        print(
          'bilibili.prepare repaired source $source -> $repaired '
          'ep=${widget.episodeId}',
        );
        source = repaired;
        await _persistBilibiliEpisodeAssets(
          resource: resource,
          sourceUrl: repaired,
        );
      }
    } catch (e) {
      // ignore: avoid_print
      print('bilibili.prepare source repair error: $e');
    }
    String? currentVideoAsset = resource.videoAsset;
    if (!isUsableLocalVideoPath(currentVideoAsset)) {
      try {
        final String? cached = await service.findExistingLocalCache(source);
        if (isUsableLocalVideoPath(cached)) {
          currentVideoAsset = cached;
          await _persistBilibiliEpisodeAssets(
            resource: resource,
            localVideoPath: cached,
            sourceUrl: source,
          );
        }
      } catch (_) {}
    }
    final BilibiliEpisodePrepareResult prepared = await prepareBilibiliEpisode(
      service: service,
      source: source,
      currentVideoAsset: currentVideoAsset,
      existingEnSubtitlePath: resource.englishSubtitleAsset,
      existingZhSubtitlePath: resource.chineseSubtitleAsset,
      onProgress: (String message) {
        if (!mounted) {
          return;
        }
        setState(() => _videoErrorText = message);
      },
      onSubtitlesReady:
          ({
            required String? enSubtitlePath,
            required String? zhSubtitlePath,
            String? note,
          }) async {
            await _persistBilibiliEpisodeAssets(
              resource: resource,
              enSubtitlePath: enSubtitlePath,
              zhSubtitlePath: zhSubtitlePath,
              sourceUrl: source,
            );
          },
    );
    await _persistBilibiliEpisodeAssets(
      resource: resource,
      localVideoPath: prepared.localVideoPath,
      enSubtitlePath: prepared.enSubtitlePath,
      zhSubtitlePath: prepared.zhSubtitlePath,
      sourceUrl: source,
    );
    return prepared;
  }

  bool _downloadingOnlineEpisode = false;

  Future<void> _downloadCurrentOnlineEpisode(
    LibraryCourseData course,
    LibraryEpisodeItem episode,
  ) async {
    if (_downloadingOnlineEpisode) return;
    _downloadingOnlineEpisode = true;
    final source = episode.sourceUrl ?? episode.videoAsset ?? '';
    final catalog = ref.read(libraryCatalogProvider.notifier);
    _showMessage('开始下载本集，可继续在线播放');
    try {
      final String? path;
      if (course.id.startsWith('youtube-')) {
        final id = YoutubeImport.extractVideoId(source);
        path = id == null
            ? null
            : await const YoutubeImportService().downloadLocalVideo(id);
      } else {
        path = await BilibiliImportService.withCookie(
          ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader,
        ).ensureLocalCacheForAsr(source);
      }
      if (path == null) throw StateError('无可用下载源');
      await catalog.updateEpisodeLocalMedia(
        courseId: course.id,
        episodeId: episode.id,
        videoAsset: path,
        videoMissing: false,
      );
      if (mounted) _showMessage('本集已下载，下次打开将优先使用本地视频');
    } catch (error) {
      if (mounted) _showMessage('下载失败：$error');
    } finally {
      _downloadingOnlineEpisode = false;
    }
  }

  Future<void> _initVideo() async {
    diagnostics.playback(video: true);
    await _disposeVideo();
    if (!mounted) return;

    if (_videoAsset == null || _videoAsset!.isEmpty) {
      setState(() {
        _videoReady = false;
        _videoLoading = false;
        _videoErrorText = null;
        _videoDuration = Duration.zero;
        _videoPosition = Duration.zero;
      });
      _applyPlaybackMode();
      return;
    }

    final bool isBilibili = BilibiliImport.isWatchPageUrl(_videoAsset!);
    setState(() {
      _videoReady = false;
      _videoLoading = true;
      _videoErrorText = isBilibili ? '正在解析 B 站视频…' : null;
    });

    final LibraryCourseData? netdiskCourseLookup =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        ).course;
    final bool isNetdiskStream =
        isNetdiskPlayUrl(_videoAsset) ||
        (netdiskCourseLookup != null && isNetdiskCourse(netdiskCourseLookup));
    // Large demuxer cache for progressive HTTP / OSS — local 2h MKV must stay small.
    final bool wantsLargeBuffer = isBilibili ||
        isNetdiskPlayUrl(_videoAsset) ||
        looksLikeApiContentMediaPath(_videoAsset);
    // Kill any still-disposing previous study player before opening another.
    await StudyPlaybackCoordinator.stopAll();
    if (!mounted) return;
    UiStallWatchdog.mark('player.create');
    final Stopwatch _createWatch = Stopwatch()..start();
    final Player player = createStudyVideoPlayer(
      largeNetworkBuffer: wantsLargeBuffer,
    );
    // Own the player before opening media so leaving during initialization
    // also releases its decoder and native video output.
    _videoPlayer = player;
    // 登记到视频闸门：被新页面盖住或切后台时统一暂停，避免后台继续出声。
    FrameJankMeter.span('player.createPlayer', _createWatch.elapsedMicroseconds);
    VideoPlaybackGuard.instance.attach(player);
    StudyPlaybackCoordinator.claim(player);
    final int initialPositionMs = state.positionMs;

    try {
      final VideoController controller = VideoController(
        player,
        configuration: studyVideoControllerConfiguration(),
      );
      _videoController = controller;
      if (isNetdiskStream && mounted) {
        setState(() => _videoErrorText = '正在连接网盘视频…');
      }
      UiStallWatchdog.mark('player.resolve');
      final ({String uri, Map<String, String>? headers}) media =
          await _resolvePlayableMedia(
            _videoAsset!,
            onProgress: isBilibili
                ? (double? _, String message) {
                    if (!mounted || !identical(_videoPlayer, player)) {
                      return;
                    }
                    setState(() => _videoErrorText = message);
                  }
                : (isNetdiskStream
                      ? (double? _, String message) {
                          if (!mounted || !identical(_videoPlayer, player)) {
                            return;
                          }
                          setState(() => _videoErrorText = message);
                        }
                      : null),
          ).timeout(
            Duration(minutes: isBilibili ? 8 : (isNetdiskStream ? 45 : 1)),
            onTimeout: () => throw StateError(
              isBilibili
                  ? '缓存 B 站视频超时，请检查网络后重试'
                  : (isNetdiskStream ? '本集下载超时，请检查网络后重试或点「先下后学」' : '视频加载超时'),
            ),
          );
      if (!mounted || !identical(_videoPlayer, player)) return;
      UiStallWatchdog.mark('player.openMedia');
      // 打开链路的单行汇总：五个时间戳一次写出去，避免多行被并发写撕掉后
      // 无法还原「5.7 秒花在哪一步」。
      final Stopwatch _openSw = Stopwatch()..start();
      final List<String> _openSegs = <String>[];
      final bool playingLocalFile =
          !(media.uri.startsWith('http://') ||
              media.uri.startsWith('https://'));
      setState(() {
        _videoErrorText = isBilibili
            ? '正在连接播放器…'
            : (isNetdiskStream && !playingLocalFile ? '正在缓冲画面…' : null);
      });
      // 先把「正在缓冲」这帧真正画出去，再做可能同步阻塞的 open，
      // 用户至少能看到反馈，而不是一块没反应的画面。
      await WidgetsBinding.instance.endOfFrame;
      _openSegs.add('paint=${_openSw.elapsedMilliseconds}');
      UiStallWatchdog.mark('open.waitInit');
      await waitForVideoInitialization(() async {
        _openSegs.add('waitInit=${_openSw.elapsedMilliseconds}');
        UiStallWatchdog.mark('open.mpvOpen');
        await player.open(
          Media(
            createPlayerMediaUri(media.uri),
            httpHeaders: media.headers ?? const <String, String>{},
          ),
          play: false,
        );
      }, timeout: Duration(seconds: isBilibili || isNetdiskStream ? 45 : 20));
      _openSegs.add('mpvOpen=${_openSw.elapsedMilliseconds}');
      if (!mounted || !identical(_videoPlayer, player)) return;
      UiStallWatchdog.mark('open.tuning');
      await applyStudyPlaybackTuning(player, network: !playingLocalFile);
      // Netdisk MKV: wait for real video size so we do not play audio-only black.
      await waitForPlayerReady(
        player,
        timeout: Duration(
          seconds: isBilibili ? 30 : (isNetdiskStream ? 60 : 20),
        ),
        // OSS/HTTPS often reports duration before the picture size. Mounting
        // the surface then leaves a white frame while audio plays.
        requireVideoSize: !playingLocalFile,
      );
      _openSegs.add('tuning=${_openSw.elapsedMilliseconds}');
      if (!mounted || !identical(_videoPlayer, player)) return;
      UiStallWatchdog.mark('open.readyWait');
      // Hardsubs stay in-frame; never let mpv/libass softsubs cover them.
      await suppressPlayerSoftSubtitles(player);
      await player.setRate(state.playbackRate);
      await player.setVolume(_volumeLevel * 100);
      if (!mounted || !identical(_videoPlayer, player)) return;

      _videoDuration = player.state.duration;
      _videoPosition = player.state.position;
      _syncVideoAspectRatio(player.state.width, player.state.height);
      // Seeking mid-file over Baidu progressive HTTP before the first frame
      // is what causes long black video + audio. Seek only after video is ready.
      if (initialPositionMs > 0) {
        final bool videoReady =
            (player.state.width ?? 0) > 0 && (player.state.height ?? 0) > 0;
        if (videoReady || playingLocalFile || !isNetdiskStream) {
          await player.seek(Duration(milliseconds: initialPositionMs));
        }
      }
      // Avoid pause→play stutter on open: start immediately when autoplay is on.
      final bool shouldPlay = widget.autoPlay || state.isPlaying;
      if (shouldPlay) {
        state.isPlaying = true;
        await player.play();
      } else {
        await player.pause();
      }
      _videoPosition = player.state.position;
      if (!mounted || !identical(_videoPlayer, player)) return;
      _attachVideoListeners(player);
      PlayerSystemMediaControls.updatePlaybackState(isPlaying: shouldPlay);
      final List<SubtitleTrack> embeddedTracks = embeddedSubtitleTracks(
        player.state.tracks.subtitle,
      );
      _openSegs.add('readyWait=${_openSw.elapsedMilliseconds}');
      FrameJankMeter.note('open.trace ${_openSegs.join(' ')}');
      UiStallWatchdog.mark('player.ready');
      if (!_spannedVideoReady) {
        _spannedVideoReady = true;
        FrameJankMeter.span(
          'player.videoReady',
          _openWatch.elapsedMilliseconds * 1000,
        );
      }
      setState(() {
        _embeddedSubtitleTracks = embeddedTracks;
        _selectedEmbeddedSubtitleId = null;
        _videoReady = true;
        _videoLoading = false;
        _videoErrorText = null;
        if (shouldPlay) {
          state.isPlaying = true;
        }
      });
      _notifyFullscreenVideoHost();
      if (isNetdiskStream) {
        _prefetchNextNetdiskEpisode();
      }
      final bool hasEmbeddedSoft = embeddedTracks.isNotEmpty;
      if ((!state.hasLines || _referenceSubtitleLines.isEmpty) &&
          hasEmbeddedSoft) {
        unawaited(_loadEmbeddedReferenceAndCachedAiSubtitles(embeddedTracks));
      } else if ((!state.hasLines || _linesMissingEnglish(state.lines)) &&
          !state.lines.any(
            (PlayerSubtitleLine line) => looksChinese(line.chinese),
          )) {
        // A timed Chinese track stays the subtitle. Do not replace it with
        // an OCR/ASR cache.
        unawaited(_loadCachedAiSubtitles(validateReferenceSignature: false));
      }
      if (!mounted) return;
      // Do not start live OCR/ZH→EN fill on open — import queue owns completion.
      unawaited(_ensureImportTimeSubtitleCompletion());
    } catch (error) {
      diagnostics.playback(video: true, failed: true);
      if (identical(_videoPlayer, player)) await _disposeVideo();
      if (!mounted) {
        return;
      }
      setState(() {
        _videoPlayer = null;
        _videoController = null;
        _videoReady = false;
        _videoLoading = false;
        _videoErrorText = _videoLoadErrorMessage(error, _videoAsset);
      });
      _notifyFullscreenVideoHost();
      _applyPlaybackMode();
      unawaited(_ensureImportTimeSubtitleCompletion());
    }
  }

  Future<({String uri, Map<String, String>? headers})> _resolvePlayableMedia(
    String source, {
    void Function(double? progress, String message)? onProgress,
  }) async {
    final String raw = source.trim();
    // Feed may hand back a server-relative media path; players need absolute.
    final String trimmed = (raw.startsWith('/api/') || raw.startsWith('/media/'))
        ? '${Endpoints.normalizeBaseUrl(Endpoints.baseUrl).replaceAll(RegExp(r'/$'), '')}$raw'
        : raw;
    // OSS / API media must stream (createPlayerMediaUri absolutizes). Treating
    // `/api/content/media/oss-redirect?…` as a local File throws and never plays.
    if (looksLikeApiContentMediaPath(trimmed)) {
      return (uri: trimmed, headers: null);
    }
    final bool looksLocal =
        trimmed.isNotEmpty &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://') &&
        !OfficialSkillCourseMedia.looksLikeEcsMediaPath(trimmed);
    final youtubeId = looksLocal ? null : YoutubeImport.extractVideoId(trimmed);
    if (youtubeId != null) {
      final uri = await const YoutubeImportService().resolvePlaybackUrl(
        youtubeId,
      );
      return (uri: uri, headers: null);
    }
    if (looksLocal) {
      final File local = File(trimmed);
      if (local.existsSync() && local.lengthSync() > 64 * 1024) {
        return (uri: trimmed, headers: null);
      }
    }
    // Homepage skill modules: stream ECS video when present (no download).
    final PlayerCourseLookupResult ecsLookup = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final String? ecsStream = await tryResolveEcsCourseVideoStream(
      course: ecsLookup.course,
      episode: ecsLookup.episode,
      currentSource: trimmed,
    );
    if (ecsStream != null) {
      onProgress?.call(1, '正在秒播…');
      return (uri: ecsStream, headers: null);
    }
    // Missing ECS object: never open a 404 /media URL; fall back to sourceUrl.
    String candidate = trimmed;
    if (OfficialSkillCourseMedia.looksLikeEcsMediaPath(trimmed) ||
        ((trimmed.startsWith('http://') || trimmed.startsWith('https://')) &&
            trimmed.contains('/media/course/'))) {
      final String? fallback = ecsLookup.episode?.sourceUrl?.trim();
      if (fallback != null && fallback.isNotEmpty) {
        candidate = fallback;
      }
    }
    if (looksLikeApiContentMediaPath(candidate)) {
      return (uri: candidate, headers: null);
    }
    final bool candidateLocal =
        candidate.isNotEmpty &&
        !candidate.startsWith('http://') &&
        !candidate.startsWith('https://') &&
        !OfficialSkillCourseMedia.looksLikeEcsMediaPath(candidate) &&
        !looksLikeApiContentMediaPath(candidate);
    // Netdisk: download current episode first for smooth local play; stream only
    // as fallback. Progressive MKV over Baidu is the main stutter/black source.
    if (isNetdiskPlayUrl(candidate)) {
      final PlayerCourseLookupResult lookup = resolvePlayerCourseForEpisode(
        courses: ref.read(libraryCatalogProvider),
        episodeId: widget.episodeId,
      );
      final ({String uri, Map<String, String>? headers}) resolved =
          await prepareNetdiskEpisodeForSmoothPlayback(
            playUrl: candidate,
            preferredLocalPath: lookup.episode?.videoAsset,
            onProgress: onProgress,
          );
      if (!(resolved.uri.startsWith('http://') ||
          resolved.uri.startsWith('https://'))) {
        if (mounted) {
          setState(() => _videoAsset = resolved.uri);
        }
        final PlayerCourseLookupResult res = resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
        final String? courseId = res.course?.id;
        final String? episodeId = res.episode?.id;
        if (courseId != null && episodeId != null) {
          unawaited(
            ref
                .read(libraryCatalogProvider.notifier)
                .updateEpisodeLocalMedia(
                  courseId: courseId,
                  episodeId: episodeId,
                  videoAsset: resolved.uri,
                  videoMissing: false,
                ),
          );
        }
      }
      return resolved;
    }
    if (!candidateLocal &&
        !BilibiliImport.isWatchPageUrl(candidate) &&
        !BilibiliImport.looksLikeBilibiliInput(candidate)) {
      return (uri: candidate, headers: null);
    }

    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    if (candidateLocal) {
      final youtubeId = YoutubeImport.extractVideoId(
        resource.episode?.sourceUrl ?? '',
      );
      if (youtubeId != null) {
        final uri = await const YoutubeImportService().resolvePlaybackUrl(
          youtubeId,
        );
        return (uri: uri, headers: null);
      }
    }
    final String? biliSource =
        bilibiliSourceForEpisode(
          course: resource.course,
          episode: resource.episode,
          videoAsset: resource.videoAsset ?? candidate,
        ) ??
        _bilibiliRecoverSource(candidate);
    if (biliSource == null) {
      if (candidateLocal) {
        throw StateError('本地视频文件不存在，且无法从课程信息恢复 B 站链接');
      }
      return (uri: candidate, headers: null);
    }

    try {
      final BilibiliImportService service = BilibiliImportService.withCookie(
        ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader,
      );
      final PlayerCourseLookupResult lookup = resolvePlayerCourseForEpisode(
        courses: ref.read(libraryCatalogProvider),
        episodeId: widget.episodeId,
      );
      final String playSource = await repairBilibiliSourceCase(
        service: service,
        source: biliSource,
        course: lookup.course,
        episode: lookup.episode,
      );
      // Prefer the import cache before resolvePlayable starts a CDN download.
      final String? cached = await service.findExistingLocalCache(playSource);
      if (isUsableLocalVideoPath(cached)) {
        await _persistLocalBilibiliVideo(cached!);
        if (mounted) {
          setState(() => _videoAsset = cached);
        }
        onProgress?.call(1, '使用已缓存视频');
        return (uri: cached, headers: null);
      }
      final BilibiliPlayableMedia media = await service
          .resolvePlayableForPlayback(playSource, onProgress: onProgress);
      // Always write the cache/local path back so the next open skips prepare
      // and does not look like a fresh download.
      if (media.isLocalFile) {
        await _persistLocalBilibiliVideo(media.uri);
        if (mounted) {
          setState(() => _videoAsset = media.uri);
        }
      }
      return (uri: media.uri, headers: media.headers);
    } catch (error) {
      throw StateError('B站视频无法播放：$error');
    }
  }

  String _preferredExpandedEpisodeId(LibraryCourseData expanded) {
    if (expanded.episodes.isEmpty) {
      return widget.episodeId;
    }
    for (final LibraryEpisodeItem episode in expanded.episodes) {
      if (isUsableLocalVideoPath(episode.videoAsset) && !episode.videoMissing) {
        return episode.id;
      }
    }
    return expanded.episodes.first.id;
  }

  String? _bilibiliRecoverSource(String source) {
    if (BilibiliImport.isWatchPageUrl(source) ||
        BilibiliImport.looksLikeBilibiliInput(source)) {
      return source;
    }
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final LibraryCourseData? course = resource.course;
    if (course == null) {
      return null;
    }
    final bool isSeason = course.id.startsWith('bilibili-season-');
    final String? fromEpisode = bilibiliSourceForEpisode(
      course: course,
      episode: resource.episode,
      videoAsset: resource.videoAsset ?? source,
    );
    if (fromEpisode != null && fromEpisode.isNotEmpty) {
      return fromEpisode;
    }
    // Course description is ONE BV — never reuse it for 合集分集.
    if (isSeason) {
      return null;
    }
    final String description = course.description.trim();
    if (BilibiliImport.looksLikeBilibiliInput(description)) {
      return description;
    }
    if (course.id.startsWith('bilibili-')) {
      final String idKey = course.id.substring('bilibili-'.length);
      if (idKey.startsWith('BV') || idKey.startsWith('av')) {
        return idKey;
      }
    }
    return null;
  }

  Future<void> _persistLocalBilibiliVideo(String localPath) async {
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final String? courseId = resource.course?.id;
    final String? episodeId = resource.episode?.id;
    if (courseId == null ||
        courseId.isEmpty ||
        episodeId == null ||
        episodeId.isEmpty) {
      return;
    }
    final String? current = resource.episode?.videoAsset?.trim();
    if (current == localPath) {
      return;
    }
    await ref
        .read(libraryCatalogProvider.notifier)
        .updateEpisodeLocalMedia(
          courseId: courseId,
          episodeId: episodeId,
          videoAsset: localPath,
          videoMissing: false,
        );
  }

  Future<String> _resolveAsrVideoPath(String source) async {
    // Prefer any already-downloaded episode MP4 — never re-resolve short links
    // when the catalog (or live playback asset) already points at a local file.
    final String? catalogLocal = _catalogLocalVideoPath();
    if (catalogLocal != null) {
      return catalogLocal;
    }
    if (isUsableLocalVideoPath(source)) {
      return source;
    }
    if (isUsableLocalVideoPath(_videoAsset)) {
      return _videoAsset!.trim();
    }

    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final String? biliSource =
        bilibiliSourceForEpisode(
          course: resource.course,
          episode: resource.episode,
          videoAsset: resource.videoAsset ?? _videoAsset ?? source,
        ) ??
        _bilibiliRecoverSource(source) ??
        _bilibiliRecoverSource(_videoAsset ?? '') ??
        _bilibiliRecoverSource(resource.course?.description ?? '');

    final String input = (biliSource != null && biliSource.trim().isNotEmpty)
        ? biliSource.trim()
        : source;
    final bool needsBilibiliCache =
        BilibiliImport.isWatchPageUrl(input) ||
        BilibiliImport.looksLikeBilibiliInput(input) ||
        input.startsWith('http://127.0.0.1');
    if (!needsBilibiliCache) {
      if (isUsableLocalVideoPath(input)) {
        return input;
      }
      throw StateError('本地视频不可用，无法语音识别');
    }
    // Short links / season ids must already be BV/av here — refuse raw b23.
    if (BilibiliImport.isShortLink(input) &&
        BilibiliImport.extractIds(input) == null) {
      throw StateError('B 站短链无法解析。请确认分集已下载到本地后再生成，或改用「重新识别」翻译补全。');
    }
    if (mounted) {
      setState(() => _aiSubtitleProgressText = '正在下载视频供语音识别…');
    }
    return BilibiliImportService.withCookie(
      ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader,
    ).ensureLocalCacheForAsr(
      input,
      onProgress: (double? _, String message) {
        if (!mounted) return;
        setState(() => _aiSubtitleProgressText = message);
      },
    );
  }

  String? _catalogLocalVideoPath() {
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    if (isUsableLocalVideoPath(resource.videoAsset)) {
      return resource.videoAsset!.trim();
    }
    if (isUsableLocalVideoPath(_videoAsset)) {
      return _videoAsset!.trim();
    }
    return null;
  }

  String _videoLoadErrorMessage(Object error, String? source) {
    String text = error
        .toString()
        .replaceFirst('Bad state: ', '')
        .replaceFirst('Exception: ', '')
        .replaceFirst('B站视频无法播放：', '');
    // Collapse noisy DioException walls of text into a short status.
    final RegExp statusCode = RegExp(r'status code of (\d+)');
    final Match? codeMatch = statusCode.firstMatch(text);
    if (text.contains('DioException') && codeMatch != null) {
      text = '网络错误 HTTP ${codeMatch.group(1)}';
    } else if (text.length > 80) {
      text = '${text.substring(0, 77)}...';
    }
    if (source != null &&
        YoutubeImport.isYoutubeUrl(source) &&
        source.startsWith('http')) {
      return 'YouTube 无法播放，请检查网络能否访问 YouTube。$text';
    }
    if (text.contains('B站') ||
        (source != null && BilibiliImport.isWatchPageUrl(source))) {
      return 'B站视频无法播放：$text';
    }
    return '视频加载失败：$text';
  }

  Future<void> _loadEmbeddedSubtitleReference(
    List<SubtitleTrack> tracks,
  ) async {
    final String? videoPath = _videoAsset;
    if (videoPath == null) return;
    final List<PlayerSubtitleLine> lines =
        await extractEmbeddedEnglishSubtitles(
          videoPath: videoPath,
          tracks: tracks,
        );
    if (!mounted || lines.isEmpty) return;
    final bool fillPanel = !state.hasLines;
    setState(() {
      if (_referenceSubtitleLines.isEmpty) {
        _referenceSubtitleLines = lines;
      }
      // Soft embedded tracks should drive the study list (shadowing / follow).
      if (fillPanel) {
        final int positionMs = state.positionMs;
        state
          ..loadLines(lines)
          ..seekToMilliseconds(positionMs);
        _hasOfficialEnglish = lines.any(
          (PlayerSubtitleLine line) => isReliableOcrEnglish(line.english),
        );
        _usingAiSubtitles = false;
      }
    });
  }

  Future<void> _loadEmbeddedReferenceAndCachedAiSubtitles(
    List<SubtitleTrack> tracks,
  ) async {
    try {
      await _loadEmbeddedSubtitleReference(tracks);
      if (!mounted || state.hasLines || _generatingAiSubtitles) return;
      await _loadCachedAiSubtitles(
        validateReferenceSignature: _referenceSubtitleLines.isNotEmpty,
      );
    } catch (_) {
      // Reference subtitles are optional and must not block video playback.
    }
  }

  Future<void> _loadCachedAiSubtitles({
    bool validateReferenceSignature = true,
  }) async {
    final String? videoPath = _videoAsset;
    if (videoPath == null || !mounted) return;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final String? cached = await const AsrSubtitleCache().read(
      episodeId: widget.episodeId,
      videoPath: videoPath,
      settings: settings,
      referenceSignature: _referenceSubtitleLines.isEmpty
          ? null
          : subtitleReferenceSignature(_referenceSubtitleLines),
      validateReferenceSignature: validateReferenceSignature,
    );
    if (cached == null || !mounted) return;
    final List<PlayerSubtitleLine> lines = parseSubtitleLines(cached);
    if (lines.isEmpty) return;
    // Incomplete Chinese-only caches must NOT replace official/seed lines —
    // that was re-applying broken AI subs after「切回原始字幕」and blocking EN fill.
    if (BilingualSubtitlePipeline.shouldAutoStart(lines)) {
      if (mounted && _videoReady) {
        unawaited(_ensureImportTimeSubtitleCompletion());
      }
      return;
    }
    final int positionMs = state.positionMs;
    setState(() {
      state
        ..loadLines(lines, wordDefinitions: parseSubtitleGlossary(cached))
        ..seekToMilliseconds(positionMs)
        ..setSubtitleMode(settings.subtitleMode);
      _usingAiSubtitles = true;
    });
  }

  /// After import-queue Whisper/translate finishes, refresh the open player.
  Future<void> _reloadAsrSentencesAfterCompletion() async {
    if (!mounted) {
      return;
    }
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final String? videoPath = _videoAsset ?? resource.videoAsset;
    final MergedSubtitleBundle? asrBundle = await loadAsrSentenceSubtitles(
      episodeId: widget.episodeId,
      sourceKey: _episodeSourceKey(resource),
      videoFingerprint: videoFileFingerprint(videoPath),
    );
    if (!mounted || asrBundle == null || asrBundle.sentences.isEmpty) {
      return;
    }
    // Keep official softsubs on screen when the catalog still points at them.
    final String? catalogEn = resource.englishSubtitleAsset;
    final bool catalogHasOfficialEn =
        isUsableSubtitlePath(catalogEn) &&
        !(catalogEn ?? '').contains('episode_subtitles');
    if (catalogHasOfficialEn || _hasOfficialEnglish) {
      return;
    }
    List<PlayerSubtitleLine> lines = asrBundle.sentenceLines;
    final bool hardsubHint = SubtitleSourcePolicy.isHardsubHint(
      episode: resource.episode,
      course: resource.course,
      sourceUrl: resource.episode?.sourceUrl,
      videoAsset: videoPath ?? resource.videoAsset,
      title: resource.episode?.title,
    );
    if (hardsubHint) {
      final ({List<PlayerSubtitleLine> lines, bool strippedChinese}) repaired =
          await repairHardsubAsrDisplayLines(
            lines: lines,
            episodeId: widget.episodeId,
            videoPath: videoPath,
            settings: ref.read(learningSettingsProvider),
            hardsub: true,
            sourceKey: _episodeSourceKey(resource),
            bilibiliCookieHeader: ref
                .read(learningSettingsProvider)
                .resolvedBilibiliCookieHeader,
          );
      lines = repaired.lines;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      state.replaceLines(lines);
      _usingAiSubtitles = true;
      _usingAsrSentences = true;
      _asrFragmentsBySentenceStartMs = asrBundle.fragmentsBySentenceStartMs();
      _referenceSubtitleLines = lines;
      _hasOfficialEnglish = false;
    });
  }

  /// Subtitles are completed at import time. Opening the player only re-queues
  /// unfinished work and surfaces status — it must not ZH→EN / OCR-fill live.
  Future<void> _settleChineseFillIfAlreadyPresent() async {
    if (!mounted) {
      return;
    }
    if (_bilingualPipelineLabel != null &&
        (_bilingualPipelineLabel!.contains('翻译中文') ||
            _bilingualPipelineLabel!.contains('补中文') ||
            _bilingualPipelineLabel!.contains('重译中文') ||
            _bilingualPipelineLabel!.contains('中英字幕'))) {
      setState(() {
        _bilingualPipelineLabel = null;
        _bilingualPipelineProgress = null;
        _bilingualPhase = BilingualPipelinePhase.completed;
        _bilingualShowAiComplete = false;
      });
    }
    try {
      final SubtitleCompletionQueue store = SubtitleCompletionQueue.shared;
      final List<SubtitleCompletionJob> jobs = await store.loadJobs();
      SubtitleCompletionJob? job;
      for (final SubtitleCompletionJob row in jobs) {
        if (row.episodeId == widget.episodeId) {
          job = row;
          break;
        }
      }
      if (job == null) {
        return;
      }
      final bool active =
          job.status == SubtitleCompletionStatus.pending ||
          job.status == SubtitleCompletionStatus.running ||
          job.status == SubtitleCompletionStatus.failed;
      if (!active || !job.needChinese) {
        return;
      }
      // Official/display Chinese already covers this episode — stop ZH fill.
      await store.clearSatisfiedNeeds(widget.episodeId, clearChinese: true);
      SubtitleCompletionStatusHub.instance.notifyChanged();
      if (mounted) {
        final bool stillEnglish = job.needEnglish;
        ref
            .read(subtitleCompletionStatusProvider.notifier)
            .reportProgress(
              widget.episodeId,
              stillEnglish ? '正在用语音生成英文字幕…' : '字幕已补全',
              needEnglish: stillEnglish,
              needChinese: false,
              status: stillEnglish
                  ? SubtitleCompletionStatus.running
                  : SubtitleCompletionStatus.done,
            );
        if (!stillEnglish &&
            (_bilingualPipelineLabel != null ||
                _bilingualPipelineProgress != null)) {
          setState(() {
            _bilingualPipelineLabel = null;
            _bilingualPipelineProgress = null;
            _bilingualPhase = BilingualPipelinePhase.completed;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _ensureImportTimeSubtitleCompletion() async {
    if (widget.onlinePreview || !mounted) {
      return;
    }
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final courseId = resource.course?.id ?? '';
    if (courseId.startsWith('youtube-') || courseId.startsWith('bilibili-')) {
      return;
    }
    final String? videoPath = _videoAsset ?? resource.videoAsset;
    if (!isUsableLocalVideoPath(videoPath)) {
      return;
    }
    final String? sourceKey = bilibiliEpisodeCacheKey(
      course: resource.course,
      episode: resource.episode,
      videoAsset: videoPath,
      sourceUrl: resource.episode?.sourceUrl,
    );
    final SubtitleSourceDecision fillPolicy =
        SubtitleSourcePolicy.decideEpisode(
          episode: resource.episode,
          course: resource.course,
          sourceUrl: resource.episode?.sourceUrl,
          videoAsset: videoPath,
        );
    final SubtitleCompletionNeed need = await detectSubtitleCompletionNeed(
      episodeId: widget.episodeId,
      zhSubtitlePath: fillPolicy.ignoreAllOfficialSoftsubs
          ? null
          : resource.chineseSubtitleAsset,
      enSubtitlePath: fillPolicy.ignoreAllOfficialSoftsubs
          ? null
          : resource.englishSubtitleAsset,
      sourceKey: sourceKey,
      videoPath: videoPath,
      ignoreOfficialChinese:
          fillPolicy.ignoreOfficialChinese ||
          fillPolicy.ignoreAllOfficialSoftsubs,
    );
    if (!need.any) {
      if (mounted &&
          (_bilingualPipelineLabel != null ||
              _bilingualPhase == BilingualPipelinePhase.ocrRunning ||
              _bilingualPhase == BilingualPipelinePhase.asrProofreading)) {
        setState(() {
          _bilingualPipelineLabel = null;
          _bilingualPipelineProgress = null;
          _bilingualPhase = BilingualPipelinePhase.completed;
          _bilingualShowAiComplete = false;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _bilingualPhase = BilingualPipelinePhase.asrProofreading;
        _bilingualShowAiComplete = false;
        _bilingualPipelineProgress = 0;
        _englishFillInFlight = need.needEnglish || need.needProofread;
        // Speech owns English — never advertise ZH→EN on open.
        _bilingualPipelineLabel = need.needProofread && !need.needEnglish
            ? '导入后台语音校对英文中…'
            : (need.needEnglish && need.needChinese
                  ? '导入后台语音补全中英字幕中…'
                  : (need.needEnglish ? '导入后台语音补英文中…' : '导入后台补中文中…'));
      });
    }
    await enqueueSubtitleCompletionForEpisode(
      episodeId: widget.episodeId,
      videoPath: videoPath,
      zhSubtitlePath: resource.chineseSubtitleAsset,
      enSubtitlePath: resource.englishSubtitleAsset,
      sourceUrl: resource.episode?.sourceUrl,
      course: resource.course,
      episode: resource.episode,
      bilibiliCookieHeader: ref
          .read(learningSettingsProvider)
          .resolvedBilibiliCookieHeader,
    );
    SubtitleCompletionScheduler.instance.kick(delay: Duration.zero);
  }

  Future<void> _maybeStartBilingualPipeline({
    bool forRegenerate = false,
  }) async {
    if (!mounted || _generatingAiSubtitles) {
      return;
    }
    final String? rawVideoPath = _videoAsset;
    if (rawVideoPath == null || rawVideoPath.isEmpty || !_videoReady) {
      return;
    }
    String videoPath = rawVideoPath;
    // Whisper needs a local MP4. Prefer the import cache over a CDN URL.
    if (!isUsableLocalVideoPath(videoPath)) {
      try {
        final String local = await _resolveAsrVideoPath(videoPath);
        if (isUsableLocalVideoPath(local)) {
          videoPath = local;
          if (mounted) {
            setState(() => _videoAsset = local);
          }
        }
      } catch (_) {}
    }
    // Opening the player must NOT ZH→EN or OCR-fill live. Import queue owns
    // missing-side fill + speech proofread;「重新识别」uses ASR only.
    if (!forRegenerate) {
      await _ensureImportTimeSubtitleCompletion();
      return;
    }
    // Incomplete AI/OCR caches used to set this true and skip fill forever.
    _usingAiSubtitles = false;
    await _bilingualPipeline?.dispose();
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final BilingualSubtitlePipeline pipeline = BilingualSubtitlePipeline(
      episodeId: widget.episodeId,
      videoPath: videoPath,
      settings: settings,
      player: _videoPlayer,
      getLines: () => state.lines,
      setLines: (List<PlayerSubtitleLine> lines) {
        if (!mounted) {
          return;
        }
        final List<PlayerSubtitleLine> kept = _withManualEnglish(lines);
        setState(() {
          state.replaceLines(
            kept,
            preferredSubtitleMode: SubtitleDisplayMode.bilingual,
          );
          _referenceSubtitleLines = kept;
        });
        // Debounced local save: OCR English timed to the video clock.
        _scheduleOcrSubtitlePersist(kept);
      },
      onNeedTranslationFallback: () {
        // Import queue owns missing-side fill; player OCR only upgrades hardsubs.
        unawaited(_ensureImportTimeSubtitleCompletion());
      },
      onPhaseChanged: (BilingualPipelinePhase phase) {
        if (!mounted) {
          return;
        }
        setState(() {
          _bilingualPhase = phase;
          _bilingualShowAiComplete = phase == BilingualPipelinePhase.ocrSlow;
          if (phase == BilingualPipelinePhase.completed) {
            final bool stillMissing = BilingualSubtitlePipeline.shouldAutoStart(
              state.lines,
            );
            // Never mark AI-complete while the list is still Chinese-only.
            _usingAiSubtitles = !stillMissing;
            _bilingualPipelineLabel = stillMissing ? '英文字幕仍不完整' : null;
            _bilingualPipelineProgress = null;
            _bilingualShowAiComplete = stillMissing;
          } else if (phase == BilingualPipelinePhase.cancelled) {
            _bilingualPipelineLabel = null;
            _bilingualPipelineProgress = null;
            _bilingualShowAiComplete = false;
          }
        });
        if (phase == BilingualPipelinePhase.ocrSlow &&
            _linesMissingEnglish(state.lines)) {
          unawaited(_ensureImportTimeSubtitleCompletion());
        }
      },
      onProgress: (String label) {
        if (!mounted) {
          return;
        }
        setState(() {
          _bilingualPipelineLabel = label;
          _bilingualPipelineProgress =
              _progressFromProofreadLabel(label) ?? _bilingualPipelineProgress;
        });
      },
      onProofreadProgress: (double value) {
        if (!mounted) {
          return;
        }
        setState(() => _bilingualPipelineProgress = value.clamp(0.0, 1.0));
      },
      onBilingualReady: (List<PlayerSubtitleLine> lines) async {
        await _persistCompletedBilingualSubtitles(_withManualEnglish(lines));
        if (mounted) {
          _showMessage('双语字幕已保存到本机，下次打开不用重译');
        }
      },
    );
    _bilingualPipeline = pipeline;
    setState(() {
      _bilingualPhase = BilingualPipelinePhase.asrProofreading;
      _bilingualPipelineLabel = '语音校对：正在准备…';
      _bilingualPipelineProgress = 0;
      _bilingualShowAiComplete = false;
    });
    await pipeline.startOcr(
      isPlaying: () => state.isPlaying || _videoIsPlaying,
      positionMs: () => _videoPosition.inMilliseconds > 0
          ? _videoPosition.inMilliseconds
          : state.positionMs,
      proofreadExisting: true,
    );
  }

  String? _episodeSourceKey([PlayerCourseLookupResult? resource]) {
    final PlayerCourseLookupResult resolved =
        resource ??
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    return bilibiliEpisodeCacheKey(
      course: resolved.course,
      episode: resolved.episode,
      videoAsset: resolved.videoAsset ?? _videoAsset,
      sourceUrl: resolved.episode?.sourceUrl,
    );
  }

  Future<List<PlayerSubtitleLine>?>
  _loadPersistedBilingualSubtitleFiles() async {
    try {
      final String? sourceKey = _episodeSourceKey();
      // 合集 without a BV fingerprint must not reuse unscoped EN/ZH caches.
      final bool isSeason =
          resolvePlayerCourseForEpisode(
            courses: ref.read(libraryCatalogProvider),
            episodeId: widget.episodeId,
          ).course?.id.startsWith('bilibili-season-') ??
          false;
      if (isSeason && (sourceKey == null || sourceKey.isEmpty)) {
        await deletePersistedBilingualSubtitleFiles(
          episodeId: widget.episodeId,
        );
        return null;
      }
      final PersistedBilingualSubtitleFiles? files =
          await locatePersistedBilingualSubtitleFiles(
            episodeId: widget.episodeId,
            sourceKey: sourceKey,
            videoFingerprint: videoFileFingerprint(
              _videoAsset ??
                  resolvePlayerCourseForEpisode(
                    courses: ref.read(libraryCatalogProvider),
                    episodeId: widget.episodeId,
                  ).videoAsset,
            ),
          );
      if (files == null) {
        return null;
      }
      if (!isUsableSubtitlePath(files.englishPath) ||
          !isUsableSubtitlePath(files.chinesePath)) {
        return null;
      }
      final List<PlayerSubtitleLine> merged =
          mergePartialEnglishOntoChineseBase(
            chineseLines: await loadSubtitleLines(files.chinesePath),
            englishLines: await loadSubtitleLines(files.englishPath),
            allowIndexFallback: false,
          );
      final bool hasAnyEnglish = merged.any(
        (PlayerSubtitleLine line) => looksEnglish(line.english),
      );
      if (merged.isEmpty || !hasAnyEnglish) {
        return null;
      }
      return merged;
    } catch (_) {
      return null;
    }
  }

  bool _linesMissingEnglish(List<PlayerSubtitleLine> lines) {
    if (lines.isEmpty) {
      return true;
    }
    final MissingSubtitleSide missing = detectMissingSubtitleSide(lines);
    return missing == MissingSubtitleSide.english ||
        missing == MissingSubtitleSide.both;
  }

  /// Burned-in / 字幕版 MKV with no soft files — empty UI should not say「没有字幕」.
  bool _emptySubtitleHardsubHint({
    LibraryEpisodeItem? episode,
    LibraryCourseData? course,
  }) {
    if (state.hasLines || _embeddedSubtitleTracks.isNotEmpty) {
      return false;
    }
    final bool hasSoft =
        isUsableSubtitlePath(episode?.enSubtitleAsset) ||
        isUsableSubtitlePath(episode?.cnSubtitleAsset);
    if (hasSoft) {
      return false;
    }
    final String? videoAsset = _videoAsset ?? episode?.videoAsset;
    return SubtitleSourcePolicy.looksLikeNetdiskHardsub(
          episode: episode,
          course: course,
          videoAsset: videoAsset,
          sourceUrl: episode?.sourceUrl,
          hasSoftsubFiles: false,
          hasEmbeddedSoftTracks: false,
        ) ||
        SubtitleSourcePolicy.isHardsubHint(
          episode: episode,
          course: course,
          sourceUrl: episode?.sourceUrl,
          videoAsset: videoAsset,
          title: episode?.title,
        );
  }

  SubtitleCompletionStatusState? _subtitleCompletionStatus() {
    try {
      return ref.read(subtitleCompletionStatusProvider);
    } catch (_) {
      // A failed status provider must not replace the player with the
      // release error screen.
      return null;
    }
  }

  bool _isEnglishSubtitleGenerationBusy() {
    if (_generatingAiSubtitles || _englishFillInFlight) {
      return true;
    }
    if (CloudSubtitleJobTracker.instance.forEpisode(widget.episodeId) != null) {
      return true;
    }
    final bool phaseBusy =
        _bilingualPhase == BilingualPipelinePhase.asrProofreading ||
        _bilingualPhase == BilingualPipelinePhase.ocrRunning ||
        _bilingualPhase == BilingualPipelinePhase.ocrSlow ||
        _bilingualPhase == BilingualPipelinePhase.translating;
    if (phaseBusy &&
        (_bilingualPipelineProgress != null ||
            (_bilingualPipelineLabel ?? '').trim().isNotEmpty)) {
      return true;
    }
    final SubtitleCompletionEpisodeUi? fill = _subtitleCompletionStatus()
        ?.forEpisode(widget.episodeId);
    if (fill == null) {
      return false;
    }
    final String fillLabel = (fill.label ?? fill.displayLabel).trim();
    final bool englishishLabel =
        fillLabel.contains('英文') ||
        fillLabel.contains('语音') ||
        fillLabel.contains('云端') ||
        fillLabel.contains('识别') ||
        fillLabel.contains('ASR');
    if (!fill.isActive) {
      return false;
    }
    return fill.needEnglish ||
        englishishLabel ||
        _linesMissingEnglish(state.lines);
  }

  bool get _aiEnglishActionDisabled =>
      _isBootstrapping ||
      _submittingAiEnglish ||
      _isEnglishSubtitleGenerationBusy();

  Future<void> _handleAiEnglishAction() async {
    if (!mounted || _aiEnglishActionDisabled) return;
    setState(() => _submittingAiEnglish = true);
    try {
      if (!state.hasLines) {
        final available = await _ensureOfficialReferenceSubtitles();
        if (!mounted) return;
        if (available.isNotEmpty) {
          setState(() => state.replaceLines(available));
          _showMessage('已加载 B 站软字幕');
          return;
        }
      }
      if (!state.hasLines || _linesMissingEnglish(state.lines)) {
        if (state.hasLines) {
          final bool confirmed =
              await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('生成英文字幕？'),
                  content: const Text('本集已有字幕。确认后开始生成英文字幕。'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('开始生成'),
                    ),
                  ],
                ),
              ) ??
              false;
          if (!confirmed || !mounted) return;
        }
        await _restartEnglishFillFromChineseAndOcr();
      } else {
        await _handleResetEpisodeSubtitles(SubtitleResetSide.english);
      }
    } finally {
      if (mounted) setState(() => _submittingAiEnglish = false);
    }
  }

  String _englishGenerationBusyMessage() {
    final SubtitleCompletionEpisodeUi? fill = ref
        .read(subtitleCompletionStatusProvider)
        .forEpisode(widget.episodeId);
    final String live = (fill?.displayLabel ?? _bilingualPipelineLabel ?? '')
        .trim();
    if (live.isNotEmpty) {
      return '英文字幕生成中：$live';
    }
    return '英文字幕正在生成中，请稍候（无需重复点击）';
  }

  /// Progress chip for empty-list / busy English generation (cloud or local).
  ({String text, double? value, String preview})
  _englishGenerationProgressUi() {
    final SubtitleCompletionEpisodeUi? fill = ref
        .read(subtitleCompletionStatusProvider)
        .forEpisode(widget.episodeId);
    final CloudSubtitleJobTrack? cloud = CloudSubtitleJobTracker.instance
        .forEpisode(widget.episodeId);
    final String? ai = _aiSubtitleProgressText?.trim();
    final String? pipe = _bilingualPipelineLabel?.trim();
    final String? fillLabel = fill?.displayLabel.trim();
    final String text;
    if (ai != null &&
        ai.isNotEmpty &&
        !ai.contains('检查官方字幕') &&
        !ai.contains('拉取 B 站官方')) {
      text = ai;
    } else if (pipe != null && pipe.isNotEmpty) {
      text = pipe;
    } else if (fillLabel != null && fillLabel.isNotEmpty) {
      text = fillLabel;
    } else if (cloud != null) {
      text = kSubtitleCloudGenerationQueuedLabel;
    } else {
      text = '云端正在生成英文字幕…';
    }
    final double? value =
        _aiSubtitleProgressValue ??
        _bilingualPipelineProgress ??
        fill?.progressFraction ??
        (cloud != null
            ? progressFractionForGpuSubtitleJobState('queued')
            : progressFractionFromSubtitleLabel(text));
    final String? preview = _aiSubtitlePreviewText?.trim();
    final String previewText = (preview != null && preview.isNotEmpty)
        ? preview
        : (isSubtitleCloudGenerationQueuedLabel(text) || cloud != null
              ? '云端 5060 Ti 识别中，完成后会出现可跟读字幕'
              : '语音识别进行中，完成后会出现可跟读字幕列表');
    return (text: text, value: value, preview: previewText);
  }

  void _ensureEnglishGenerationProgressVisible() {
    if (!mounted) {
      return;
    }
    final ({String text, double? value, String preview}) ui =
        _englishGenerationProgressUi();
    if (_bilingualPipelineLabel == ui.text &&
        _bilingualPipelineProgress == ui.value) {
      return;
    }
    setState(() {
      _bilingualPhase = BilingualPipelinePhase.asrProofreading;
      _bilingualPipelineLabel = ui.text;
      _bilingualPipelineProgress = ui.value;
      _bilingualShowAiComplete = false;
    });
  }

  Future<void> _persistCompletedBilingualSubtitles(
    List<PlayerSubtitleLine> lines,
  ) async {
    final String? videoPath = _videoAsset;
    if (videoPath == null || videoPath.isEmpty) {
      return;
    }
    final int englishHits = lines
        .where((PlayerSubtitleLine line) => looksEnglish(line.english))
        .length;
    if (englishHits <= 0) {
      return;
    }
    final bool complete = !_linesMissingEnglish(lines);
    // JSON ASR cache is only reused when fully bilingual (loader rejects holes).
    if (complete) {
      final LearningSettingsState settings = ref.read(learningSettingsProvider);
      final String content = const JsonEncoder.withIndent('  ').convert(
        <String, Object?>{
          'version': 1,
          'language': 'en',
          'pipeline': 'bilingual_persist',
          'lines': lines
              .map(
                (PlayerSubtitleLine line) => <String, Object?>{
                  'startTime': line.startTime,
                  'english': line.english,
                  'chinese': line.chinese,
                  'startMs': line.startMs,
                  'endMs': line.endMs,
                  'words': line.words
                      .map(
                        (PlayerSubtitleWord w) => <String, Object?>{
                          'text': w.text,
                          'startMs': w.startMs,
                          'endMs': w.endMs,
                          if (w.confidence != null) 'confidence': w.confidence,
                        },
                      )
                      .toList(growable: false),
                },
              )
              .toList(growable: false),
        },
      );
      await const AsrSubtitleCache().write(
        episodeId: widget.episodeId,
        videoPath: videoPath,
        content: content,
        settings: settings,
        referenceSignature:
            'pipeline=bilingual_persist|${subtitleReferenceSignature(lines)}',
      );
    }
    // Partial or complete: write EN/ZH .srt so the next open reuses English holes.
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final PersistedBilingualSubtitleFiles? files =
        await persistBilingualSubtitleFiles(
          episodeId: widget.episodeId,
          lines: lines,
          sourceKey: _episodeSourceKey(resource),
          videoFingerprint: videoFileFingerprint(videoPath),
          translatedFromChinese: lines.any(
            (PlayerSubtitleLine line) => looksChinese(line.chinese),
          ),
        );
    if (files == null) {
      return;
    }
    // Only attach complete pairs to the catalog path — partial EN is shorter
    // than ZH and would drop cues via mergeSubtitleLines.
    if (!complete) {
      return;
    }
    await _persistBilibiliEpisodeAssets(
      resource: resource,
      enSubtitlePath: files.englishPath,
      zhSubtitlePath: files.chinesePath,
      sourceUrl: bilibiliSourceForEpisode(
        course: resource.course,
        episode: resource.episode,
        videoAsset: resource.videoAsset ?? _videoAsset,
      ),
    );
  }

  Future<void> _handleAiCompleteSubtitles() async {
    final BilingualSubtitlePipeline? pipeline = _bilingualPipeline;
    if (pipeline == null || _generatingAiSubtitles) {
      return;
    }
    setState(() {
      _generatingAiSubtitles = true;
      _aiSubtitleProgressText = '正在 AI 补全…';
      _bilingualShowAiComplete = false;
    });
    try {
      await pipeline.runAiComplete();
      if (!mounted) {
        return;
      }
      await _persistCompletedBilingualSubtitles(state.lines);
      if (!mounted) {
        return;
      }
      setState(() {
        _usingAiSubtitles = true;
        _bilingualPipelineLabel = null;
        _bilingualShowAiComplete = false;
      });
      _showMessage('双语字幕已补全，已保存到本机（下次打开不用重译）');
    } catch (error) {
      if (!mounted) {
        return;
      }
      final String message = humanizeAsrSubtitleError(error);
      setState(() {
        _aiSubtitleErrorText = message;
        _bilingualShowAiComplete = true;
        _bilingualPipelineLabel = message;
      });
      _showMessage(message);
    } finally {
      if (mounted) {
        setState(() {
          _generatingAiSubtitles = false;
          _aiSubtitleProgressText = null;
        });
      }
    }
  }

  Future<void> _handleCancelBilingualPipeline() async {
    await _bilingualPipeline?.cancel();
    if (!mounted) {
      return;
    }
    setState(() {
      _bilingualPhase = BilingualPipelinePhase.cancelled;
      _bilingualPipelineLabel = null;
      _bilingualShowAiComplete = false;
    });
  }

  Future<void> _disposeVideo() async {
    _cancelVideoSubscriptions();
    if (_videoPlayer == null) {
      await _videoDisposal;
      return;
    }

    final Player player = _videoPlayer!;
    _videoPlayer = null;
    VideoPlaybackGuard.instance.detach(player);
    StudyPlaybackCoordinator.release(player);
    _videoController = null;
    _videoIsPlaying = false;
    _videoDisposal = () async {
      try {
        await player.pause();
      } catch (_) {}
      try {
        await player.stop();
      } catch (_) {}
      try {
        await player.dispose();
      } catch (_) {
        // Ignore cleanup failures, disposal is best effort.
      }
      StudyPlaybackCoordinator.markDisposed(player);
    }();
    await _videoDisposal;
  }

  void _attachVideoListeners(Player player) {
    _videoTracksSubscription = player.stream.tracks.listen((Tracks tracks) {
      if (!mounted || !identical(_videoPlayer, player)) return;
      final List<SubtitleTrack> subtitles = embeddedSubtitleTracks(
        tracks.subtitle,
      );
      // Never paint softsubs on the video surface (hardsubs already burn in;
      // learners read the list under the player). Force-disable every update.
      _selectedEmbeddedSubtitleId = null;
      unawaited(suppressPlayerSoftSubtitles(player));
      if (listEquals(_embeddedSubtitleTracks, subtitles)) return;
      setState(() {
        _embeddedSubtitleTracks = subtitles;
      });
    });
    _videoPositionSubscription = player.stream.position.listen(
      _onVideoProgress,
    );
    _videoDurationSubscription = player.stream.duration.listen((
      Duration duration,
    ) {
      if (!mounted) {
        return;
      }
      setState(() {
        _videoDuration = duration;
      });
      // Re-check whenever duration is known — first event often arrives before
      // lines load, so a one-shot "became known" flag missed 3-min 串台 CC.
      if (duration.inMilliseconds >= 120000 && state.hasLines) {
        unawaited(_rejectSubtitlesThatExceedVideo(duration));
      }
    });
    _videoPlayingSubscription = player.stream.playing.listen((bool playing) {
      _videoIsPlaying = playing;
      final Player? mix = _dubMixPlayer;
      if (mix != null) unawaited(playing ? mix.play() : mix.pause());
      _syncIdleSchedulerWithPlayback(playing);
    });
    _videoCompletedSubscription = player.stream.completed.listen((
      bool completed,
    ) {
      if (!completed) {
        return;
      }
      if (_loopSettings.mode == StudyLoopMode.full ||
          _loopSettings.mode == StudyLoopMode.ab) {
        unawaited(_applyLoopRestart());
        return;
      }
      _stopVideo();
      // Episodes end on a page: speak with this episode's lines, or take the
      // word cards. Looping modes restart above, so they never land here.
      unawaited(_openEpisodeFinishPage());
    });
    _syncTranscriptReader();
    _videoWidthSubscription = player.stream.width.listen((int? width) {
      _syncVideoAspectRatio(width, player.state.height);
    });
    _videoHeightSubscription = player.stream.height.listen((int? height) {
      _syncVideoAspectRatio(player.state.width, height);
    });
  }

  void _cancelVideoSubscriptions() {
    unawaited(_videoPositionSubscription?.cancel());
    unawaited(_videoDurationSubscription?.cancel());
    unawaited(_videoPlayingSubscription?.cancel());
    unawaited(_videoCompletedSubscription?.cancel());
    unawaited(_videoWidthSubscription?.cancel());
    unawaited(_videoHeightSubscription?.cancel());
    unawaited(_videoTracksSubscription?.cancel());
    _videoPositionSubscription = null;
    _videoDurationSubscription = null;
    _videoPlayingSubscription = null;
    _videoCompletedSubscription = null;
    _videoWidthSubscription = null;
    _videoHeightSubscription = null;
    _videoTracksSubscription = null;
  }

  void _syncVideoAspectRatio(int? width, int? height) {
    if (!mounted ||
        width == null ||
        height == null ||
        width <= 0 ||
        height <= 0) {
      return;
    }
    final double nextAspectRatio = width / height;
    if ((_videoAspectRatio - nextAspectRatio).abs() < 0.001) {
      return;
    }
    setState(() {
      _videoAspectRatio = nextAspectRatio;
    });
  }

  void _armScrub(int targetMs) {
    _scrubTargetMs = targetMs;
    _scrubArmedAt = DateTime.now();
  }

  /// Player position events lag a scrub and would pull the highlighted cue
  /// back to the old time. Keep the scrubbed cue until the playhead arrives.
  bool _ignoreStaleScrubPosition(Duration position) {
    final int? target = _scrubTargetMs;
    final DateTime? armedAt = _scrubArmedAt;
    if (target == null || armedAt == null) {
      return false;
    }
    final bool caughtUp = (position.inMilliseconds - target).abs() <= 200;
    final bool expired =
        DateTime.now().difference(armedAt) > const Duration(milliseconds: 1500);
    if (!caughtUp && !expired) {
      return true;
    }
    _scrubTargetMs = null;
    _scrubArmedAt = null;
    return false;
  }

  int? get _effectiveDubStartMs =>
      _dubRangeStartMs ?? widget.courseStartMs;

  int? get _effectiveDubEndMs => _dubRangeEndMs ?? widget.courseEndMs;

  bool get _hasDubRange {
    final int? start = _effectiveDubStartMs;
    final int? end = _effectiveDubEndMs;
    return start != null && end != null && end > start;
  }

  String _formatDubClock(int ms) {
    final int s = (ms ~/ 1000).clamp(0, 99 * 3600);
    final int m = s ~/ 60;
    final int r = s % 60;
    return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
  }

  String get _dubRangeLabel {
    if (!_hasDubRange) return '未设定';
    return '${_formatDubClock(_effectiveDubStartMs!)}–${_formatDubClock(_effectiveDubEndMs!)}';
  }

  /// English cues that overlap the 趣配音 A–B window (or all cues if unset).
  List<PlayerSubtitleLine> _dubbableLinesInRange() {
    final List<PlayerSubtitleLine> all = _dubbableSubtitleLines();
    if (!_hasDubRange) return all;
    final int start = _effectiveDubStartMs!;
    final int end = _effectiveDubEndMs!;
    return all
        .where(
          (PlayerSubtitleLine line) =>
              line.endMs > start && line.startMs < end,
        )
        .toList(growable: false);
  }

  void _applyAbAsDubRange() {
    if (!_loopSettings.hasAbRange) {
      _showMessage('请先用 AB 设好 A 点和 B 点');
      return;
    }
    final int start = _loopSettings.abStartMs!;
    final int end = _loopSettings.abEndMs!;
    setState(() {
      _dubRangeStartMs = start;
      _dubRangeEndMs = end;
    });
    final int count = _dubbableLinesInRange().length;
    _showMessage(
      count == 0
          ? '已设趣配音区间 $_dubRangeLabel · 区间内暂无英文字幕'
          : '已设趣配音区间 $_dubRangeLabel · 共 $count 句待配',
    );
    if (state.hasLines) {
      unawaited(_openShadowingPractice(dubbing: true));
    }
  }

  Future<void> _adjustDubRange() async {
    final StudyLoopSettings? next = await showStudyLoopSheet(
      context,
      initial: _hasDubRange
          ? StudyLoopSettings(
              mode: StudyLoopMode.ab,
              abStartMs: _effectiveDubStartMs,
              abEndMs: _effectiveDubEndMs,
            )
          : _loopSettings,
      currentPositionMs: _videoPosition.inMilliseconds,
    );
    if (!mounted || next == null) return;
    setState(() {
      _loopSettings = next;
      if (next.hasAbRange) {
        _dubRangeStartMs = next.abStartMs;
        _dubRangeEndMs = next.abEndMs;
      }
    });
    if (next.hasAbRange) {
      _showMessage('趣配音区间已改为 $_dubRangeLabel');
      final int? start = next.abStartMs;
      if (start != null) {
        final Duration target = Duration(milliseconds: start);
        setState(() {
          _videoPosition = target;
          state.positionMs = start;
        });
        await _videoPlayer?.seek(target);
      }
    }
  }

  void _saveCoursePosition(int positionMs, {bool force = false}) {
    final String? courseId = widget.courseId;
    final String? unitId = widget.unitId;
    if (courseId == null || unitId == null) return;
    final int start = _effectiveDubStartMs ?? widget.courseStartMs ?? 0;
    final int end = _effectiveDubEndMs ?? widget.courseEndMs ?? 0;
    if (end <= start || positionMs < start || positionMs > end) return;
    final int? last = _courseLastPositionMs;
    if (_videoIsPlaying && last != null) {
      final int delta = positionMs - last;
      if (delta > 0 && delta <= 1500) _courseWatchedMs += delta;
    }
    _courseLastPositionMs = positionMs;
    if (force || (positionMs - _courseLastSavedMs).abs() >= 2000) {
      _courseLastSavedMs = positionMs;
      unawaited(
        CourseUnitProgress.save(
          courseId,
          unitId,
          CourseUnitProgress(
            positionMs: positionMs,
            watchedMs: _courseWatchedMs,
          ),
        ),
      );
    }
  }

  void _onVideoProgress(Duration position) {
    if (!mounted || _ignoreStaleScrubPosition(position)) {
      return;
    }
    final Stopwatch tickWatch = Stopwatch()..start();

    final int? courseEnd = _effectiveDubEndMs;
    final int? courseStart = _effectiveDubStartMs;
    if (courseEnd != null &&
        courseStart != null &&
        courseEnd > courseStart &&
        position.inMilliseconds >= courseEnd) {
      if (_videoIsPlaying) {
        _saveCoursePosition(courseEnd, force: true);
        unawaited(_videoPlayer?.pause());
        unawaited(_videoPlayer?.seek(Duration(milliseconds: courseEnd)));
        setState(() {
          _videoPosition = Duration(milliseconds: courseEnd);
          state.positionMs = courseEnd;
          state.isPlaying = false;
        });
      }
      return;
    }
    if (courseStart != null &&
        position.inMilliseconds < courseStart - 400 &&
        _videoReady) {
      unawaited(_videoPlayer?.seek(Duration(milliseconds: courseStart)));
      return;
    }
    _saveCoursePosition(position.inMilliseconds);

    final bool wasPlaying = _videoIsPlaying;
    bool lineChanged = false;
    bool loopRestarted = false;

    if (wasPlaying &&
        _loopSettings.mode == StudyLoopMode.ab &&
        _loopSettings.hasAbRange &&
        position.inMilliseconds >= _loopSettings.abEndMs!) {
      unawaited(_applyLoopRestart());
      return;
    }

    // 句末暂停 / 跟读：听完末词（含宽限）后停在句首，方便影子跟读再开口。
    if (wasPlaying &&
        state.pauseAtSentenceEnd &&
        state.hasLines &&
        !state.isLooping &&
        state.shouldPauseAtSentenceEnd(position.inMilliseconds)) {
      final int lineIndex = state.activeLineIndex;
      final Duration start = Duration(
        milliseconds: state.videoStartMsForLine(lineIndex),
      );
      setState(() {
        _videoPosition = start;
        state.positionMs = start.inMilliseconds;
        state.isPlaying = false;
      });
      PlayerSystemMediaControls.updatePlaybackState(isPlaying: false);
      unawaited(_videoPlayer?.pause());
      unawaited(_videoPlayer?.seek(start));
      return;
    }

    // 跳过句间空白：当前句结束后若与下一句间隔 >800ms，直接跳到下一句头。
    if (wasPlaying &&
        _skipSilenceOn &&
        state.hasLines &&
        !state.isLooping &&
        !state.pauseAtSentenceEnd &&
        _loopSettings.mode == StudyLoopMode.off) {
      final int idx = state.activeLineIndex;
      if (idx >= 0 && idx < state.lines.length - 1) {
        final PlayerSubtitleLine current = state.lines[idx];
        final int nextIdx = _favoritesOnly
            ? _nearestFavoriteLineIndex(from: idx, forward: true)
            : idx + 1;
        if (nextIdx > idx) {
          final PlayerSubtitleLine next = state.lines[nextIdx];
          final int gap = next.startMs - current.endMs;
          if (gap > 800 && position.inMilliseconds >= current.endMs) {
            final Duration target = Duration(milliseconds: next.startMs);
            setState(() {
              state.selectLine(nextIdx);
              _videoPosition = target;
              state.positionMs = next.startMs;
            });
            _syncTranscriptReader();
            unawaited(_videoPlayer?.seek(target));
            _recordCurrentSentenceStudy();
            return;
          }
        }
      }
    }

    final int prevWord = state.currentWordIndex;
    final int ms = position.inMilliseconds;
    loopRestarted = state.restartLoopAtTimestamp(ms);
    Duration nextPosition = position;
    if (loopRestarted) {
      nextPosition = Duration(milliseconds: state.positionMs);
    } else {
      lineChanged = state.syncWithTimestamp(ms);
    }
    final bool wordChanged = state.currentWordIndex != prevWord;
    // Scrubber listens to [_playhead]. Rebuilding this screen every 200ms
    // was redrawing the subtitle list and dropping frames.
    final bool uiDue = lineChanged || loopRestarted || wordChanged;
    _videoPosition = nextPosition;
    if (uiDue) {
      if (PERF_MUTE_WORD_UI) {
        FrameJankMeter.spanAccum('perf.mutedWordUi', 1);
      } else if (wordChanged && !lineChanged && !loopRestarted) {
        // 只有词位置变了：视频、顶栏、控制条都不用重建，只通知高亮。
        FrameJankMeter.spanAccum('perf.wordTickOnly', 1);
        _wordUiTick.value = state.currentWordIndex;
      } else {
        FrameJankMeter.spanAccum('perf.pageRebuild', 1);
        setState(() {});
      }
    }
    _syncTranscriptReader();

    if (wasPlaying) {
      _trackPlayProgress(position);
      final Stopwatch epWatch = Stopwatch()..start();
      unawaited(
        ref
            .read(libraryCatalogProvider.notifier)
            .updateEpisodeProgress(
              episodeId: widget.episodeId,
              position: position,
              duration: _videoDuration,
            ),
      );
      FrameJankMeter.spanAccum('progress.epupdate', epWatch.elapsedMicroseconds);
    }

    if (loopRestarted) {
      _lastTrackedVideoPosition = Duration(milliseconds: state.positionMs);
      if (_loopSettings.mode == StudyLoopMode.sentence &&
          (_loopSettings.intervalSec > 0 || _loopSettings.countLimit > 0)) {
        unawaited(_applyLoopRestart());
        return;
      }
      unawaited(_videoPlayer?.seek(_videoPosition));
      return;
    }

    if (lineChanged && wasPlaying) {
      _recordCurrentSentenceStudy();
      _recordCurrentLineWords();
    }

    if (!state.hasLines) {
      FrameJankMeter.spanAccum('progress.tick', tickWatch.elapsedMicroseconds);
      return;
    }
    FrameJankMeter.spanAccum('progress.tick', tickWatch.elapsedMicroseconds);
  }

  List<PlayerSubtitleLine> _withManualEnglish(List<PlayerSubtitleLine> lines) {
    return keepManualChinese(
      lines: keepManualEnglish(
        lines: lines,
        manualEnglishByStartMs: _manualEnglishByStartMs,
      ),
      manualChineseByStartMs: _manualChineseByStartMs,
    );
  }

  Future<void> _editEnglishLine(int index, String english) async {
    if (!mounted || index < 0 || index >= state.lines.length) {
      return;
    }
    await _editSubtitleLine(index, english, state.lines[index].chinese);
  }

  bool _resegmentingSubtitles = false;

  ShadowingSegmentationLevel _shadowingSegmentationLevel([
    PlayerCourseLookupResult? courseContext,
  ]) {
    final PlayerCourseLookupResult resource =
        courseContext ??
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    final String? courseId = resource.course?.id ?? widget.courseId;
    final String? contentCefr = courseId == null || courseId.isEmpty
        ? null
        : ref.read(videoDifficultyProvider)[courseId]?.cefr;
    return ShadowingSegmentationLevel.resolve(
      learnerCefr: ref.read(adaptiveLearnerCefrProvider),
      contentCefr: contentCefr,
      vocabularyEstimate: ref.read(estimatedVocabularyProvider),
    );
  }

  Future<void> _applyCefrAutoSegment() async {
    if (!state.hasLines || _resegmentingSubtitles) {
      return;
    }
    final ShadowingSegmentationLevel level = _shadowingSegmentationLevel();
    final List<PlayerSubtitleLine> snapshot = state.lines;
    final List<PlayerSubtitleLine> next = applyCefrWordBudgetToLines(
      snapshot,
      level: level,
      formatTime: _formatTimestamp,
    );
    if (next.length == snapshot.length &&
        List<int>.generate(next.length, (int i) => i).every(
          (int i) =>
              next[i].startMs == snapshot[i].startMs &&
              next[i].endMs == snapshot[i].endMs &&
              next[i].english == snapshot[i].english &&
              next[i].chinese == snapshot[i].chinese,
        )) {
      _showMessage(
        '自动分段已开：${level.cefrLabel} 目标 ${level.preferredMin}–${level.preferredMax} 词；当前断句合适。长按可 AI 拆分/合并',
      );
      return;
    }
    _resegmentingSubtitles = true;
    _stopVideo();
    _showMessage('正在按 ${level.cefrLabel}（${level.preferredMin}–${level.preferredMax} 词）重分段…');
    try {
      await persistManualSubtitleEdits(
        episodeId: widget.episodeId,
        lines: next,
        sourceKey: _episodeSourceKey(),
        videoPath: _videoAsset,
      );
      if (!mounted || !identical(snapshot, state.lines)) {
        return;
      }
      setState(() {
        state.replaceLines(
          next,
          preferredSubtitleMode: SubtitleDisplayMode.bilingual,
        );
        _referenceSubtitleLines = next;
      });
      unawaited(_syncManualSubtitlesToCloud(next));
      _showMessage(
        '已按 ${level.cefrLabel} 重分段为 ${next.length} 句（目标 ${level.preferredMin}–${level.preferredMax} 词）',
      );
    } catch (_) {
      if (mounted) {
        _showMessage('自动分段失败，请稍后重试');
      }
    } finally {
      _resegmentingSubtitles = false;
    }
  }

  Future<void> _resegmentSubtitleLines(int index, int count) async {
    if (_resegmentingSubtitles ||
        index < 0 ||
        index + count > state.lines.length)
      return;
    final List<PlayerSubtitleLine> snapshot = state.lines;
    final List<PlayerSubtitleLine> source = snapshot.sublist(
      index,
      index + count,
    );
    _resegmentingSubtitles = true;
    _stopVideo();
    _showMessage('AI 正在处理字幕…');
    try {
      final List<PlayerSubtitleLine> replacement = await resegmentSubtitles(
        source: source,
        merge: count > 1,
        level: _shadowingSegmentationLevel(),
        settings: ref.read(learningSettingsProvider),
        formatTime: _formatTimestamp,
      );
      if (!mounted || !identical(snapshot, state.lines)) return;
      if (identical(replacement, source)) {
        _showMessage('本句已符合当前级别的跟读长度');
        return;
      }
      final List<PlayerSubtitleLine> next = List<PlayerSubtitleLine>.of(
        snapshot,
      )..replaceRange(index, index + count, replacement);
      await persistManualSubtitleEdits(
        episodeId: widget.episodeId,
        lines: next,
        sourceKey: _episodeSourceKey(),
        videoPath: _videoAsset,
      );
      if (!mounted || !identical(snapshot, state.lines)) return;
      setState(() {
        state.replaceLines(
          next,
          preferredSubtitleMode: SubtitleDisplayMode.bilingual,
        );
        _referenceSubtitleLines = next;
      });
      unawaited(_syncManualSubtitlesToCloud(next));
      _showMessage('字幕已保存');
    } catch (_) {
      if (mounted) _showMessage('字幕处理失败，请检查 AI 设置后重试');
    } finally {
      _resegmentingSubtitles = false;
    }
  }

  Future<void> _editSubtitleLine(
    int index,
    String english,
    String chinese,
  ) async {
    final String trimmedEn = english.trim();
    final String trimmedZh = chinese.trim();
    if (!mounted ||
        index < 0 ||
        index >= state.lines.length ||
        (trimmedEn.isEmpty && trimmedZh.isEmpty)) {
      return;
    }
    _stopVideo();
    final PlayerSubtitleLine current = state.lines[index];
    final String nextEnglish = trimmedEn.isEmpty
        ? current.english.trim()
        : trimmedEn;
    final String nextChinese = trimmedZh.isEmpty
        ? current.chinese.trim()
        : trimmedZh;
    if (nextEnglish.isNotEmpty) {
      _manualEnglishByStartMs[current.startMs] = nextEnglish;
    }
    if (nextChinese.isNotEmpty) {
      _manualChineseByStartMs[current.startMs] = nextChinese;
    }
    final List<PlayerSubtitleLine> next = List<PlayerSubtitleLine>.of(
      state.lines,
    );
    next[index] = PlayerSubtitleLine(
      startTime: current.startTime,
      english: nextEnglish.isEmpty ? current.english : nextEnglish,
      chinese: nextChinese,
      startMs: current.startMs,
      endMs: current.endMs,
      words: current.words,
    );
    setState(() {
      state.replaceLines(
        next,
        preferredSubtitleMode: SubtitleDisplayMode.bilingual,
      );
      _referenceSubtitleLines = next;
    });
    await persistManualSubtitleEdits(
      episodeId: widget.episodeId,
      lines: next,
      sourceKey: _episodeSourceKey(),
      videoPath: _videoAsset,
    );
    unawaited(_syncManualSubtitlesToCloud(next));
    if (mounted) {
      _showMessage('已保存手工字幕，并同步云端字幕库');
    }
  }

  Future<void> _syncManualSubtitlesToCloud(
    List<PlayerSubtitleLine> lines, {
    String sourceOrigin = 'mixed',
  }) async {
    final AuthSessionState auth = ref.read(authSessionProvider);
    if (!auth.isLoggedIn) {
      return;
    }
    final ({LibraryCourseData course, LibraryEpisodeItem episode})? hit =
        findCatalogEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    await syncEpisodeSubtitleLinesToCloud(
      api: ref.read(acquireApiClientProvider),
      isLoggedIn: true,
      lines: lines,
      sourceKey: _episodeSourceKey(),
      sourceUrl:
          hit?.episode.sourceUrl ?? _bilibiliRecoverSource(_videoAsset ?? ''),
      course: hit?.course,
      episode: hit?.episode,
      durationSec: (hit?.episode.durationMinutes ?? 0) > 0
          ? hit!.episode.durationMinutes * 60
          : null,
      sourceOrigin: sourceOrigin,
    );
  }

  /// 逐行校对：听一句、改一句、留一条笔记，退出时一次写回。
  Future<void> _openProofreadWizard() async {
    if (state.lines.isEmpty) {
      _showMessage('还没有可校对的字幕');
      return;
    }
    final List<PlayerSubtitleLine> before = List<PlayerSubtitleLine>.of(
      state.lines,
    );
    final Map<int, String> notesBefore = Map<int, String>.of(
      _lineNotesByStartMs,
    );
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    final SubtitleProofreadResult? result =
        await Navigator.of(context).push<SubtitleProofreadResult>(
          MaterialPageRoute<SubtitleProofreadResult>(
            builder: (_) => SubtitleProofreadScreen(
              lines: before,
              initialNotes: notesBefore,
              onPlayLine: (PlayerSubtitleLine line) async {
                await _videoPlayer?.pause();
                await _videoPlayer?.seek(
                  Duration(milliseconds: line.startMs),
                );
                await _videoPlayer?.play();
              },
              onStopPlayback: () => unawaited(_videoPlayer?.pause()),
              onCollectWord: (String word) =>
                  _handleCollectWord(word, courseContext),
            ),
          ),
        );
    if (!mounted || result == null) return;

    final Map<int, String> locks = <int, String>{};
    for (int i = 0; i < result.lines.length && i < before.length; i++) {
      final PlayerSubtitleLine next = result.lines[i];
      if (next.english.trim() != before[i].english.trim()) {
        locks[next.startMs] = next.english.trim();
      }
    }
    if (locks.isNotEmpty) {
      final Map<int, String> merged = <int, String>{
        ...await loadManualEnglishLocks(episodeId: widget.episodeId),
        ...locks,
      };
      await saveManualEnglishLocks(
        episodeId: widget.episodeId,
        locks: merged,
      );
    }
    final Map<int, String> zhLocks = <int, String>{};
    for (int i = 0; i < result.lines.length && i < before.length; i++) {
      final PlayerSubtitleLine next = result.lines[i];
      if (next.chinese.trim() != before[i].chinese.trim()) {
        zhLocks[next.startMs] = next.chinese.trim();
      }
    }
    if (zhLocks.isNotEmpty) {
      final Map<int, String> mergedZh = <int, String>{
        ...await loadManualChineseLocks(episodeId: widget.episodeId),
        ...zhLocks,
      };
      await saveManualChineseLocks(
        episodeId: widget.episodeId,
        locks: mergedZh,
      );
    }
    setState(() {
      state.replaceLines(
        result.lines,
        preferredSubtitleMode: state.subtitleMode,
      );
      _lineNotesByStartMs
        ..clear()
        ..addAll(result.notes);
      if (result.openWordCards) {
        _studyTab = StudyModeTab.wordCards;
      }
    });
    if (result.notes.length != notesBefore.length ||
        result.notes.entries.any(
          (MapEntry<int, String> e) => notesBefore[e.key] != e.value,
        )) {
      await saveEpisodeLineNotes(
        episodeId: widget.episodeId,
        notes: _lineNotesByStartMs,
      );
    }
    if (mounted) {
      final int changed = locks.length + zhLocks.length;
      _showMessage(changed == 0 ? '校对完成' : '已保存 $changed 处修改');
    }
  }

  Future<void> _editLineNote(int index, String note) async {
    if (!mounted || index < 0 || index >= state.lines.length) {
      return;
    }
    final PlayerSubtitleLine current = state.lines[index];
    final String trimmed = note.trim();
    setState(() {
      if (trimmed.isEmpty) {
        _lineNotesByStartMs.remove(current.startMs);
      } else {
        _lineNotesByStartMs[current.startMs] = trimmed;
      }
    });
    await saveEpisodeLineNotes(
      episodeId: widget.episodeId,
      notes: _lineNotesByStartMs,
    );
    if (mounted) {
      _showMessage(trimmed.isEmpty ? '已清除笔记' : '已保存笔记');
    }
  }

  void _stopVideo() {
    if (!state.isPlaying) {
      return;
    }
    setState(() {
      state.isPlaying = false;
    });
    unawaited(_videoPlayer?.pause());
  }

  /// Episode finish page. The learner's choice comes back as a result.
  Future<void> _openEpisodeFinishPage() async {
    if (_finishPageOpen || !mounted || _isBootstrapping) {
      return;
    }
    _finishPageOpen = true;
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    try {
      final EpisodeFinishResult? result = await Navigator.of(context)
          .push<EpisodeFinishResult>(
            MaterialPageRoute<EpisodeFinishResult>(
              builder: (_) => EpisodeFinishPage(
                episodeId: widget.episodeId,
                courseTitle: courseContext.course?.title ?? '',
                episodeTitle: courseContext.episode?.title ?? '',
                lines: state.lines,
              ),
            ),
          );
      if (!mounted || result == null) {
        return;
      }
      final EpisodeWordCard? card = result.card;
      if (card == null) {
        await _replayEpisodeFromStart();
        return;
      }
      _handleJumpToWordCard(card);
    } finally {
      _finishPageOpen = false;
    }
  }

  Future<void> _replayEpisodeFromStart() async {
    if (!mounted) {
      return;
    }
    setState(() {
      state.selectLine(0);
      state.isPlaying = true;
      _videoPosition = Duration.zero;
      state.positionMs = 0;
    });
    PlayerSystemMediaControls.updatePlaybackState(isPlaying: true);
    await _videoPlayer?.seek(Duration.zero);
    await _videoPlayer?.play();
  }

  /// Prefer catalog-local media so Android MediaExtractor can cut a WAV.
  String? _assessmentVideoSource() => _localPlayableVideoPath() ?? _videoAsset;

  PronunciationTargetSelection _selectPronunciationForLine(int index) =>
      selectPronunciationTarget(
        state: state,
        videoSource: _assessmentVideoSource(),
        videoReady: _videoReady,
        videoDuration: _videoDuration,
        subtitleIndex: index,
      );

  String? _pronunciationUnavailableReasonForLine(int index) =>
      _selectPronunciationForLine(index).unavailableReason;

  void _handleAssessLine(int index) {
    final PronunciationTargetSelection selection =
        _selectPronunciationForLine(index);
    if (selection.target == null) {
      _showMessage(
        selection.unavailableReason ??
            _pronunciationUnavailableReasonForLine(index) ??
            '当前句暂不可跟读。',
      );
      return;
    }
    unawaited(_openShadowingPractice(lineIndex: index));
  }

  void _handleAssessVisibleLine() {
    final PronunciationTargetSelection selection = selectPronunciationTarget(
      state: state,
      videoSource: _assessmentVideoSource(),
      videoReady: _videoReady,
      videoDuration: _videoDuration,
    );
    final PronunciationAssessmentTarget? target = selection.target;
    if (target == null) {
      _showMessage(selection.unavailableReason ?? '当前句暂不可跟读。');
      return;
    }
    unawaited(_openPronunciationAssessment(target));
  }

  Future<void> _openPronunciationAssessment(
    PronunciationAssessmentTarget target,
  ) async {
    if (_pronunciationDialogActive) return;
    _pronunciationDialogActive = true;
    setState(() => state.isPlaying = false);
    PlayerSystemMediaControls.updatePlaybackState(isPlaying: false);
    try {
      await _videoPlayer?.pause();
      try {
        await ref.read(wordPronunciationServiceProvider).stop();
      } catch (_) {}
      if (!mounted) return;
      await showPronunciationAssessmentDialog(
        context,
        target: target,
        episodeId: widget.episodeId,
      );
    } catch (_) {
      if (mounted) _showMessage('无法暂停当前视频，暂时不能开始录音。');
    } finally {
      _pronunciationDialogActive = false;
      if (mounted) setState(() {});
    }
  }

  void _applyPlaybackMode() {
    PlayerSystemMediaControls.updatePlaybackState(isPlaying: state.isPlaying);
    if (!state.isPlaying) {
      unawaited(_videoPlayer?.pause());
      return;
    }

    if (_videoAsset == null || _videoErrorText != null) {
      setState(() {
        state.isPlaying = false;
      });
      unawaited(_videoPlayer?.pause());
      return;
    }

    if (_videoLoading || _videoPlayer == null || !_videoReady) {
      return;
    }

    if (state.hasLines) {
      unawaited(_videoPlayer!.seek(Duration(milliseconds: state.positionMs)));
    }
    unawaited(_videoPlayer!.setRate(state.playbackRate));
    unawaited(_videoPlayer!.play());
  }

  void _seekToActiveLine() {
    if (_videoPlayer == null || !state.hasLines) {
      return;
    }
    // Apply the same stale-position protection as a timeline scrub.
    final int targetMs = state.videoStartMsForLine(state.activeLineIndex);
    _armScrub(targetMs);
    _videoPosition = Duration(milliseconds: targetMs);
    unawaited(_videoPlayer!.seek(_videoPosition));
  }

  void _goToLine(int index) {
    setState(() {
      state
        ..selectLine(index)
        ..isPlaying = true;
    });
    _syncTranscriptReader();
    _seekToActiveLine();
    _recordCurrentSentenceStudy();
    _lastTrackedVideoPosition = _currentVideoPosition();
    _applyPlaybackMode();
  }

  void _handleSeek(double progress) {
    final double safeProgress = progress.clamp(0.0, 1.0);

    setState(() {
      if (_videoDuration.inMilliseconds > 0) {
        final int targetMs = (_videoDuration.inMilliseconds * safeProgress)
            .round();
        _videoPosition = Duration(milliseconds: targetMs);
        _armScrub(targetMs);
        if (state.hasLines) {
          state.seekToMilliseconds(targetMs);
        }
        _lastTrackedVideoPosition = Duration(milliseconds: targetMs);
        if (_videoPlayer != null) {
          unawaited(_videoPlayer!.seek(Duration(milliseconds: targetMs)));
        }
      } else {
        if (!state.hasLines) {
          return;
        }
        final int maxIndex = state.lines.length - 1;
        final int targetIndex = (safeProgress * maxIndex).round().clamp(
          0,
          maxIndex,
        );
        state.selectLine(targetIndex);
        state.timelineFollowEpoch += 1;
        _recordCurrentSentenceStudy();
      }
    });
    _syncTranscriptReader();
    _applyPlaybackMode();
  }

  void _handleSeekBySeconds(int deltaSeconds) {
    if (_videoDuration.inMilliseconds > 0) {
      final int targetMs =
          (_videoPosition.inMilliseconds + (deltaSeconds * 1000)).clamp(
            0,
            _videoDuration.inMilliseconds,
          );
      _handleSeek(targetMs / _videoDuration.inMilliseconds);
      return;
    }
    if (state.lines.isEmpty) {
      return;
    }
    final int targetMs = (state.positionMs + (deltaSeconds * 1000)).clamp(
      state.lines.first.startMs,
      state.lines.last.endMs,
    );
    setState(() {
      state.seekToMilliseconds(targetMs);
    });
    _syncTranscriptReader();
    _seekToActiveLine();
    _lastTrackedVideoPosition = Duration(milliseconds: state.positionMs);
    _applyPlaybackMode();
  }

  @visibleForTesting
  void debugHandleVideoProgress(Duration position) =>
      _onVideoProgress(position);

  @visibleForTesting
  ValueListenable<TranscriptReaderProgress> get debugTranscriptReaderProgress =>
      _transcriptReaderSession.progress;

  void _syncTranscriptReader() {
    if (!state.hasLines) return;
    _transcriptReaderSession.updateProgress(
      subtitleLetterCase: ref.read(learningSettingsProvider).subtitleLetterCase,
      lineIndex: state.activeLineIndex,
      wordIndex: state.currentWordIndex,
      loopingLineIndex: state.isLooping ? state.activeLineIndex : null,
    );
  }

  Future<void> _handleOpenTranscriptReader({
    required String courseTitle,
    required String episodeTitle,
  }) async {
    final TranscriptReaderSnapshot snapshot =
        await buildTranscriptReaderSnapshot(
          subtitleLetterCase: ref
              .read(learningSettingsProvider)
              .subtitleLetterCase,
          courseTitle: courseTitle,
          episodeTitle: episodeTitle,
          lines: state.lines,
          activeLineIndex: state.activeLineIndex,
          currentWordIndex: state.currentWordIndex,
          loopingLineIndex: state.isLooping ? state.activeLineIndex : null,
          generatedMeanings: state.generatedWordDefinitions,
          dictionary: ref.read(offlineWordDictionaryProvider),
        );
    if (!mounted) return;
    final LearningSettingsState lookupSettings = ref.read(
      learningSettingsProvider,
    );
    final WordLookupService lookupService = ref.read(wordLookupServiceProvider);
    try {
      await _transcriptReaderSession.open(
        context: context,
        snapshot: snapshot,
        lookupWord:
            ({required String rawWord, required String contextSentence}) =>
                lookupService.lookupWord(
                  rawWord: rawWord,
                  contextSentence: contextSentence,
                  settings: lookupSettings,
                ),
        translateSentence: (String sentence) => lookupService.translateSentence(
          sentence: sentence,
          settings: lookupSettings,
        ),
        playFullTranscript: _handlePlayFullTranscript,
        toggleLineLoop: (int lineIndex) async {
          _handleLoopFromLine(lineIndex);
        },
      );
    } catch (_) {
      _showMessage('无法打开逐词全文，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final Stopwatch buildWatch = Stopwatch()..start();
    if (_isFullscreenOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_isFullscreenOpen) {
          return;
        }
        _fullscreenStudyRevision.value++;
        _fullscreenVideoRevision.value++;
      });
    }
    final ThemeMode themeMode = ref.watch(themeLogicProvider).themeMode;
    final Brightness platformBrightness = MediaQuery.platformBrightnessOf(
      context,
    );
    final Brightness studyBrightness = switch (themeMode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platformBrightness,
    };
    final StudyShellColors studyColors = studyBrightness == Brightness.light
        ? StudyShellColors.light
        : StudyShellColors.dark;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final bool compactPlayer = screenWidth < 700;
    final double playerHorizontalPadding = compactPlayer ? 0 : 12;
    final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: courses,
          episodeId: widget.episodeId,
        );
    final PlayerSubtitleLine activeLine = state.hasLines
        ? state.visibleLine ?? _emptySubtitleLine
        : _emptySubtitleLine;
    final PronunciationTargetSelection visibleAssessment =
        selectPronunciationTarget(
          state: state,
          videoSource: _assessmentVideoSource(),
          videoReady: _videoReady,
          videoDuration: _videoDuration,
        );
    final LibraryCourseData? course = courseContext.course;
    final LibraryEpisodeItem? episode = courseContext.episode;
    final LearningSettingsState settings = ref.watch(learningSettingsProvider);
    final bool bingeMode =
        settings.isBingeWatchMode && widget.videoPlanActivity == null;
    final Set<String> savedVocabularyWords =
        SubtitleVocabularyHighlight.savedWordsFromBook(
          ref.watch(wordBookProvider),
        );
    final Set<String> learnedVocabularyWords = ref.watch(
      learnedVocabularyProvider,
    );
    final Set<String> keyVocabularyWords = ref.watch(recommendedWordsProvider);
    final SubtitleChunkHighlighter? chunkHighlighter = ref
        .watch(subtitleChunkHighlighterProvider)
        .asData
        ?.value;
    final bool canGenerateAiSubtitles =
        (_videoAsset?.isNotEmpty ?? false) && !_usingAiSubtitles;
    final bool emptySubtitleHardsubHint = _emptySubtitleHardsubHint(
      episode: episode,
      course: course,
    );
    final Size window = MediaQuery.sizeOf(context);
    final bool wideIosPlayer =
        Theme.of(context).platform == TargetPlatform.iOS &&
        window.width >= 800 &&
        window.width > window.height;
    // Drama/netdisk stay portrait; only iPad-wide or explicit fullscreen=1.
    final bool landscapeFirst = wideIosPlayer || widget.autoOpenFullscreen;
    // Wait until video is ready (or failed) so landscape does not open on a
    // frozen videoReady=false black surface while audio already plays.
    if (landscapeFirst &&
        !_didAutoOpenFullscreen &&
        !_isBootstrapping &&
        (_videoReady || (_videoErrorText != null && !_videoLoading))) {
      _didAutoOpenFullscreen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        _handleOpenFullscreen(course?.episodes ?? const <LibraryEpisodeItem>[]);
      });
    }
    FrameJankMeter.span('player.build.prep', buildWatch.elapsedMicroseconds);
    final Uri libraryDetailUri = Uri(
      path: SGRoute.library.route,
      queryParameters: <String, String>{
        'view': 'detail',
        if (course != null) 'courseId': course.id,
        'episodeId': widget.episodeId,
      },
    );

    final Widget pageTree = Theme(
      data: Theme.of(context).copyWith(brightness: studyBrightness),
      child: Scaffold(
        backgroundColor: studyColors.background,
        body: AppLoadingOverlay(
          isLoading: _isBootstrapping,
          message: '正在打开课程...',
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Column(
                children: <Widget>[
                  StudyTopBar(
                    videoOptions: course == null || episode == null
                        ? null
                        : PlayerVideoOptions(
                            key: ValueKey<String>(episode.id),
                            catalog: ref.read(libraryCatalogProvider.notifier),
                            course: course,
                            episode: episode,
                            player: _videoPlayer,
                            cookie: settings.resolvedBilibiliCookieHeader,
                            onEnableCourseMode: () {
                              unawaited(
                                showEnableCourseModeSheet(
                                  context: context,
                                  ref: ref,
                                  type: CoursePlanType.video,
                                  sourceId: widget.episodeId,
                                  title:
                                      course?.title ??
                                      episode?.title ??
                                      '视频课程',
                                  subtitleLines: state.lines,
                                ),
                              );
                            },
                          ),
                    title: episode?.customTitle == true
                        ? episode!.title
                        : (course?.title ?? episode?.title ?? '爱快英语'),
                    lessonBadge: course == null || episode == null
                        ? null
                        : '${episode.numberStr}/${course.totalEpisodes} · ${ref.watch(videoDifficultyProvider.select((VideoDifficultyState value) => audienceLabel(course, value[course.id])))}',
                    onBack: () {
                      if (context.canPop()) {
                        context.pop();
                        return;
                      }
                      context.go(libraryDetailUri.toString());
                    },
                    isFavorite:
                        state.hasLines &&
                        _isLineBookmarked(state.activeLineIndex),
                    onFavorite: () =>
                        _handleToggleEpisodeFavorite(courseContext),
                    onOpenSubtitleSearch: _openSubtitleSearch,
                    onEnableCourseMode: () {
                      unawaited(
                        showEnableCourseModeSheet(
                          context: context,
                          ref: ref,
                          type: CoursePlanType.video,
                          sourceId: widget.episodeId,
                          title: course?.title ?? episode?.title ?? '视频课程',
                          subtitleLines: state.lines,
                        ),
                      );
                    },
                    watchModeLabel: settings.playerWatchMode,
                    onToggleWatchMode: () {
                      final String next = settings.isBingeWatchMode
                          ? '精听'
                          : '追剧';
                      ref
                          .read(learningSettingsProvider.notifier)
                          .setPlayerWatchMode(next);
                      if (next == '追剧') {
                        setState(() {
                          state.pauseAtSentenceEnd = false;
                          _hardsubMosaicEnabled = false;
                        });
                        _showMessage('追剧模式：少打断，点「精听」回到学习壳');
                      } else {
                        _showMessage('精听模式：字幕 / 跟读 / 听写 / 背单词');
                      }
                    },
                  ),
                  if (course != null &&
                      episode != null &&
                      (course.id.startsWith('bilibili-') ||
                          course.id.startsWith('youtube-')))
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        BilibiliCollectionReservation(
                          key: ValueKey<String>(
                            'player-reserve-${course.id}-${episode.id}',
                          ),
                          source: episode.sourceUrl ?? episode.videoAsset ?? '',
                          courseId: course.id,
                        ),
                        if (!isUsableLocalVideoPath(episode.videoAsset))
                          TextButton(
                            onPressed: () => unawaited(
                              _downloadCurrentOnlineEpisode(course, episode),
                            ),
                            child: const Text('下载本集到本地'),
                          ),
                        if (course.episodes.length > 1 &&
                            !courseHasAllLocalVideos(course) &&
                            isMultiEpisodeBilibiliCourse(course))
                          TextButton(
                            onPressed: () => unawaited(
                              downloadBilibiliCollectionForWatchUrl(
                                context,
                                ref,
                                watchUrl:
                                    episode.sourceUrl ??
                                    episode.videoAsset ??
                                    '',
                              ),
                            ),
                            child: const Text('下载全部合集'),
                          ),
                        if (course.id.startsWith('youtube-') &&
                            course.episodes.length > 1 &&
                            !courseHasAllLocalVideos(course))
                          TextButton(
                            onPressed: () => unawaited(
                              downloadYoutubeCollection(context, ref, course),
                            ),
                            child: const Text('下载全部合集'),
                          ),
                        if (widget.onlinePreview &&
                            !episodeHasBilingualStudySubtitles(episode) &&
                            !courseHasBilingualStudySubtitles(course))
                          Text(
                            course.episodes.length > 1
                                ? '在线播放试看 · 可预约字幕'
                                : '在线播放 · 可预约字幕',
                          ),
                      ],
                    ),
                  if (course != null &&
                      episode != null &&
                      episodeNeedsYoutubeLadder(course, episode))
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        playerHorizontalPadding,
                        0,
                        playerHorizontalPadding,
                        6,
                      ),
                      child: Text(
                        kYoutubeLadderLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (course != null &&
                      episode != null &&
                      course.episodes.length > 1)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        playerHorizontalPadding,
                        4,
                        playerHorizontalPadding,
                        4,
                      ),
                      child: PlayerEpisodeStrip(
                        episodes: course.episodes,
                        activeEpisodeId: episode.id,
                        onOpenEpisode: (LibraryEpisodeItem next) {
                          if (next.id == episode.id) return;
                          context.goNamed(
                            SGRoute.player.name,
                            pathParameters: <String, String>{
                              'episodeId': next.id,
                            },
                            queryParameters: <String, String>{
                              'courseId': course.id,
                              'autoplay': '1',
                            },
                          );
                        },
                      ),
                    ),
                  if (WatchSwipeSession.handles(episode?.id ?? '') &&
                      (WatchSwipeSession.hasNext ||
                          WatchSwipeSession.hasPrevious))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '不喜欢就上滑，换一条',
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        0,
                        compactPlayer ? 2 : 6,
                        0,
                        0,
                      ),
                      child: Column(
                        children: <Widget>[
                          Flexible(
                            flex: bingeMode ? 1 : 0,
                            fit: bingeMode ? FlexFit.tight : FlexFit.loose,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: playerHorizontalPadding,
                              ),
                              child: CompositedTransformTarget(
                                link: _shadowToolbarLink,
                                // clipBehavior none so the follower can paint on the
                                // video edge; actual toolbar is in a root OverlayEntry.
                                child: PlayerVideoPanel(
                                  episodeId: widget.episodeId,
                                  onFeedSwipe: WatchSwipeSession.handles(
                                    widget.episodeId,
                                  )
                                      ? (WatchSwipeMove move) {
                                          final WatchSwipeStop? stop =
                                              WatchSwipeSession.step(move);
                                          if (stop == null || !context.mounted) {
                                            return;
                                          }
                                          context.pushReplacementNamed(
                                            SGRoute.player.name,
                                            pathParameters: <String, String>{
                                              'episodeId': stop.episodeId,
                                            },
                                            queryParameters: <String, String>{
                                              'courseId': stop.courseId,
                                              'autoplay': '1',
                                            },
                                          );
                                        }
                                      : null,
                                  showSceneHeader: false,
                                  hideOverlayControls: true,
                                  paintSubtitlesOnVideo: false,
                                  hardsubMosaicEnabled: _hardsubMosaicEnabled,
                                  hardsubMosaicBand: _hardsubMosaicBand,
                                  onHardsubMosaicBandChanged:
                                      (HardsubMosaicBand band) {
                                        setState(
                                          () => _hardsubMosaicBand = band,
                                        );
                                      },
                                  onHardsubMosaicDismiss: () {
                                    setState(
                                      () => _hardsubMosaicEnabled = false,
                                    );
                                  },
                                  line: activeLine,
                                  isPlaying: state.isPlaying,
                                  speed: state.speed,
                                  subtitleMode: state.subtitleMode,
                                  subtitleModes: state.availableSubtitleModes,
                                  embeddedSubtitleTracks:
                                      _embeddedSubtitleTracks,
                                  selectedEmbeddedSubtitleId:
                                      _selectedEmbeddedSubtitleId,
                                  currentWordIndex: state.currentWordIndex,
                                  highlightWords: settings.highlightWords,
                                  subtitleLetterCase:
                                      settings.subtitleLetterCase,
                                  fontSize: settings.fontSize,
                                  fontScale: settings.fontScale,
                                  onSelectFontSize: ref
                                      .read(learningSettingsProvider.notifier)
                                      .setFontSize,
                                  subtitleWordHighlightStyle:
                                      settings.subtitleWordHighlightStyle,
                                  subtitleWordHighlightBorderWidth:
                                      settings.subtitleWordHighlightBorderWidth,
                                  savedVocabularyWords: savedVocabularyWords,
                                  learnedVocabularyWords:
                                      learnedVocabularyWords,
                                  keyVocabularyWords: keyVocabularyWords,
            onContextGoalReached: _handleContextGoalReached,
                                  chunkHighlighter: chunkHighlighter,
                                  isShadowing: state.isShadowing,
                                  isLooping: state.isLooping,
                                  isMuted: _isMuted,
                                  volumeLevel: _volumeLevel,
                                  onTogglePlaying: _handleTogglePlaying,
                                  onPreviousLine: _handlePreviousLine,
                                  onReplayLine: _handleReplayLine,
                                  onNextLine: _handleNextLine,
                                  onSeekBackward: () =>
                                      _handleSeekBySeconds(-10),
                                  onSeekForward: () => _handleSeekBySeconds(10),
                                  activeIndex: state.activeLineIndex,
                                  totalLines: state.lines.length,
                                  onSelectLine: _goToLine,
                                  onSeek: _handleSeek,
                                  onSpeedSelected: _handleSpeedSelected,
                                  onSelectSubtitleMode: _handleSetSubtitleMode,
                                  onSelectSubtitleLetterCase: _usingAiSubtitles
                                      ? ref
                                            .read(
                                              learningSettingsProvider.notifier,
                                            )
                                            .setSubtitleLetterCase
                                      : null,
                                  onSelectEmbeddedSubtitle:
                                      _handleSelectEmbeddedSubtitle,
                                  onToggleShadowing: _handleToggleShadowing,
                                  onToggleLoop: _handleToggleLoop,
                                  onToggleMuted: _handleToggleMuted,
                                  onVolumeChanged: _handleVolumeChanged,
                                  onSubtitleLookupOpen: _stopVideo,
                                  // Always enter 跟读 when the episode has cues —
                                  // never gate on subtitle display mode / duration.
                                  onAssessVisibleLine: state.hasLines
                                      ? () => unawaited(_openShadowingPractice())
                                      : null,
                                  assessmentUnavailableReason: state.hasLines
                                      ? null
                                      : (emptySubtitleHardsubHint
                                            ? '画面内为硬字幕，请先用语音识别生成可跟读字幕'
                                            : '当前没有可跟读的字幕'),
                                  onCollectWord: (String word) =>
                                      _handleCollectWord(word, courseContext),
                                  onCollectWordAtTime:
                                      (String word, String time) =>
                                          _handleCollectWord(
                                            word,
                                            courseContext,
                                            time,
                                          ),
                                  onFavoriteWord: _handleFavoriteWord,
                                  onPronounce: _stopVideo,
                                  onToggleFullscreen: () =>
                                      _handleOpenFullscreen(
                                        course?.episodes ??
                                            const <LibraryEpisodeItem>[],
                                      ),
                                  videoSurface: _isFullscreenOpen
                                      ? null
                                      : _buildVideoSurface(),
                                  videoAspectRatio: _videoAspectRatio,
                                  videoReady: _videoReady,
                                  videoLoading: _videoLoading,
                                  videoDuration: _videoDuration,
                                  videoPosition: _videoPosition,
                                  playhead: _playhead,
                                  videoErrorText: _videoErrorText,
                                  showAiGenerateSubtitles:
                                      canGenerateAiSubtitles,
                                  onGenerateAiSubtitles:
                                      _isEnglishSubtitleGenerationBusy()
                                      ? null
                                      : _handleGenerateAiSubtitles,
                                ),
                              ),
                            ),
                          ),
                          if (_videoErrorText != null &&
                              !_videoLoading &&
                              !(_videoErrorText!.startsWith('正在')))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                              child: Text(
                                _videoErrorText!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: StudyShellColors.of(context).favorite,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          if (!bingeMode && !_isFullscreenOpen) ...<Widget>[
                            SizedBox(height: compactPlayer ? 4 : 8),
                            StudyModeActiveHeader(
                              value: _studyTab,
                              onBackToSubtitles: () => _selectStudyTab(
                                StudyModeTab.subtitles,
                                courseContext,
                                activeLine,
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  0,
                                  12,
                                  4,
                                ),
                                child: _buildStudyTabBody(
                                  courseContext: courseContext,
                                  settings: settings,
                                  canGenerateAiSubtitles:
                                      canGenerateAiSubtitles,
                                  emptySubtitleHardsubHint:
                                      emptySubtitleHardsubHint,
                                  visibleAssessment: visibleAssessment,
                                  activeLine: activeLine,
                                  savedVocabularyWords: savedVocabularyWords,
                                  learnedVocabularyWords:
                                      learnedVocabularyWords,
                                  keyVocabularyWords: keyVocabularyWords,
                                  onContextGoalReached:
                                      _handleContextGoalReached,
                                  chunkHighlighter: chunkHighlighter,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  MergedLearnPlayerChrome(
                    subtitleMode: state.subtitleMode,
                    speed: state.speed,
                    isPlaying: state.isPlaying,
                    isLooping: _loopSettings.isLooping || state.isLooping,
                    abLoopActive: _loopSettings.mode == StudyLoopMode.ab,
                    favoritesOnly: _favoritesOnly,
                    autoSegmentOn: _autoSegmentOn,
                    skipSilenceOn: _skipSilenceOn,
                    earPolishOn: _earPolishOn,
                    dictationPracticeOn: _dictationPracticeOn,
                    hardsubMosaicEnabled: _hardsubMosaicEnabled,
                    position: _videoPosition,
                    duration: _videoDuration,
                    showSearch: false,
                    onSelectSubtitleMode: _handleSetSubtitleMode,
                    onCycleSpeed: _handleCycleSpeed,
                    onSpeedSelected: _handleSpeedSelected,
                    onTogglePlaying: _effectiveTogglePlaying,
                    onPrevLine: _handlePreviousLine,
                    onNextLine: _handleNextLine,
                    onSeek: _handleSeek,
                    onOpenScriptBook: () {
                      unawaited(() async {
                        final String videoTitle = () {
                          final String epTitle = (episode?.title ?? '').trim();
                          if (epTitle.isNotEmpty &&
                              episode?.customTitle == true) {
                            return epTitle;
                          }
                          final String courseTitle =
                              (course?.title ?? '').trim();
                          if (courseTitle.isNotEmpty) return courseTitle;
                          if (epTitle.isNotEmpty) return epTitle;
                          return '爱快英语';
                        }();
                        final String cover = course == null
                            ? (episode?.coverImage ?? '').trim()
                            : displayCoverForCourse(
                                course: course,
                                episode: episode,
                              );
                        final String? action = await openScriptBookScreen(
                          context,
                          courseTitle: course?.title ?? 'AcquireEnglish',
                          episodeTitle: episode == null
                              ? 'Episode'
                              : 'Episode ${episode.numberStr}',
                          courseTitleZh: videoTitle,
                          episodeTitleZh: videoTitle,
                          coverPath: cover.isEmpty ? null : cover,
                          lines: state.lines,
                        );
                        if (!mounted || action == null) return;
                        if (action == 'dictation' ||
                            action.startsWith('dictation:')) {
                          final int? lineIndex = action.contains(':')
                              ? int.tryParse(action.split(':').last)
                              : null;
                          if (lineIndex != null &&
                              lineIndex >= 0 &&
                              lineIndex < state.lines.length) {
                            _handleDictationLine(lineIndex);
                          } else {
                            if (!await _allowVideoMemberFeature() || !mounted) {
                              return;
                            }
                            setState(() {
                              _dictationPracticeOn = true;
                              _studyTab = StudyModeTab.dictation;
                            });
                            _showMessage('已进入听写练习');
                          }
                        } else if (action == 'practice' ||
                            action.startsWith('practice:')) {
                          final int? lineIndex = action.contains(':')
                              ? int.tryParse(action.split(':').last)
                              : null;
                          if (lineIndex != null &&
                              lineIndex >= 0 &&
                              lineIndex < state.lines.length) {
                            _handlePracticeLine(lineIndex);
                          } else if (state.hasLines) {
                            _handlePracticeLine(state.activeLineIndex);
                          } else {
                            setState(() => _studyTab = StudyModeTab.practice);
                            _showMessage('已进入练习');
                          }
                        } else if (action == 'vocab') {
                          if (!context.mounted) return;
                          final List<PlayerSubtitleLine> lines = state.lines;
                          final int? hit = await context.push<int>(
                            SubtitleVocabFreqScreen.route,
                            extra: SubtitleVocabFreqArgs(
                              title: course?.title ?? '',
                              lines: lines,
                            ),
                          );
                          if (mounted && hit != null && identical(lines, state.lines)) {
                            _locateSubtitleLine(hit);
                          }
                        }
                      }());
                    },
                    onToggleFavoritesOnly: () {
                      setState(() => _favoritesOnly = !_favoritesOnly);
                      _showMessage(
                        _favoritesOnly
                            ? '仅收藏句：上下句只跳收藏'
                            : '已关闭仅收藏句',
                      );
                    },
                    onToggleAutoSegment: () {
                      final bool turningOn = !_autoSegmentOn;
                      setState(() => _autoSegmentOn = turningOn);
                      if (!turningOn) {
                        _showMessage('已关闭自动分段');
                        return;
                      }
                      unawaited(_applyCefrAutoSegment());
                    },
                    onToggleSkipSilence: () {
                      setState(() => _skipSilenceOn = !_skipSilenceOn);
                      _showMessage(_skipSilenceOn ? '已开启跳过空白' : '已关闭跳过空白');
                    },
                    onOpenShangMethod: () => unawaited(_openShangMethod()),
                    onToggleEarPolish: () => unawaited(_toggleEarPolish()),
                    onToggleDictationPractice: () =>
                        unawaited(_toggleDictationPractice()),
                    onOpenVip: () => context.push(SGRoute.membership.route),
                    onRecordAssess: state.hasLines
                        ? () => unawaited(_openShadowingPractice())
                        : () => _showMessage('当前没有可跟读的字幕'),
                    onOpenSettings: _handleOpenLoopSheet,
                    onToggleRepeat: _handleToggleSentenceLoop,
                    onToggleAbLoop: _handleToggleAbLoop,
                    onToggleHardsubMosaic: _studyTab == StudyModeTab.coach
                        ? (_) {}
                        : _setHardsubMosaicEnabled,
                  ),
                ],
              ),
              if (!bingeMode &&
                  !_isFullscreenOpen &&
                  !ref.watch(companionBallEnabledProvider))
                Positioned(
                  right: _coachOrbOffset.dx,
                  bottom: _coachOrbOffset.dy,
                  child: GestureDetector(
                    onPanUpdate: (DragUpdateDetails d) {
                      setState(() {
                        _coachOrbOffset = Offset(
                          (_coachOrbOffset.dx - d.delta.dx).clamp(8, 280),
                          (_coachOrbOffset.dy - d.delta.dy).clamp(80, 640),
                        );
                      });
                    },
                    onTap: () => unawaited(
                      _openAskMeSheet(courseContext, activeLine),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      elevation: 6,
                      shape: const CircleBorder(),
                      child: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.95),
                            width: 2.5,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: AppDesignTokens.brandGreenDark.withValues(
                                alpha: 0.35,
                              ),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Builder(
                          builder: (BuildContext context) {
                            final DigitalHumanPersona persona =
                                settings.selectedDigitalHuman;
                            return Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                Image.asset(
                                  persona.assetPath,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => ColoredBox(
                                    color: AppDesignTokens.brandGreenDark,
                                    child: Center(
                                      child: Text(
                                        persona.displayName.isNotEmpty
                                            ? persona.displayName[0]
                                            : '?',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 20,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.only(
                                      bottom: 2,
                                      top: 1,
                                    ),
                                    color: Colors.black.withValues(alpha: 0.45),
                                    child: const Text(
                                      '问我',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              if (_showListenTip && !_isBootstrapping)
                TutorialOverlay(
                  onDismiss: () {
                    setState(() => _showListenTip = false);
                    unawaited(markPlayerListenTipSeen());
                  },
                ),
            ],
          ),
        ),
      ),
    );
    FrameJankMeter.span('player.build.tree', buildWatch.elapsedMicroseconds);
    return pageTree;
  }

  /// Orb「问我」: 伴学 → proactive teach; else choice sheet.
  Future<void> _openAskMeSheet(
    PlayerCourseLookupResult courseContext,
    PlayerSubtitleLine activeLine,
  ) async {
    if (ref.read(companionBallProvider).mode.shouldProactiveTeach) {
      await _openBanxueTeach(activeLine, force: true);
      return;
    }
    final String? action = await showCompanionAskChoiceSheet(context);
    if (!mounted || action == null) return;
    if (action == 'companion') {
      await _openCompanionAsk(activeLine);
      return;
    }
    if (action == 'oral') {
      await _openOralCoach(courseContext, activeLine);
    }
  }

  Future<void> _pauseVideoForTeach() async {
    setState(() => state.isPlaying = false);
    PlayerSystemMediaControls.updatePlaybackState(isPlaying: false);
    await _videoPlayer?.pause();
  }

  Future<void> _resumeVideoAfterTeach() async {
    if (!mounted) return;
    setState(() => state.isPlaying = true);
    _applyPlaybackMode();
  }

  Future<void> _openBanxueTeach(
    PlayerSubtitleLine activeLine, {
    required bool force,
  }) async {
    final String excerpt = activeLine.english.trim();
    if (excerpt.isEmpty) {
      if (force) _showMessage('本集暂无可用于伴读的英文字幕');
      return;
    }
    await openBanxueTeachForVideo(
      context,
      ref,
      launch: banxueLaunchFromSubtitle(
        line: activeLine,
        episodeId: widget.episodeId,
        allLines: state.lines,
      ),
      pauseVideo: _pauseVideoForTeach,
      resumeVideo: _resumeVideoAfterTeach,
      force: force,
    );
  }

  Future<void> _openCompanionAsk(PlayerSubtitleLine activeLine) async {
    await _pauseVideoForTeach();
    if (!mounted) return;
    final String excerpt = activeLine.english.trim();
    if (excerpt.isEmpty) {
      _showMessage('本集暂无可用于伴读的英文字幕');
      return;
    }
    final int index = state.lines.indexOf(activeLine);
    final ImmersiveTutorLaunchContext launch =
        ImmersiveTutorLaunchContext.fromSubtitleLine(
      line: activeLine,
      episodeId: widget.episodeId,
      allLines: state.lines,
      nearbyRadius: kBanxueNearbyRadius,
    );
    final String chinese = activeLine.chinese.trim();
    await openCompanionPassage(
      context,
      CompanionPassage(
        '当前字幕',
        <String>[
          excerpt,
          if (chinese.isNotEmpty) chinese,
          launch.contextPassage,
        ].join('\n'),
        type: 'episode',
        id: widget.episodeId,
        page: CompanionPage(
          title: '当前字幕',
          number: index < 0 ? 1 : index + 1,
          total: state.lines.length,
          unit: '句',
        ),
      ),
    );
  }

  Future<void> _openOralCoach(
    PlayerCourseLookupResult courseContext,
    PlayerSubtitleLine activeLine,
  ) async {
    if (_oralCoachOpen) return;
    _oralCoachOpen = true;
    try {
      setState(() => state.isPlaying = false);
      PlayerSystemMediaControls.updatePlaybackState(isPlaying: false);
      await _videoPlayer?.pause();
      if (!mounted) return;
      final String courseTitle = courseContext.course?.title ?? '';
      final String episodeTitle = courseContext.episode?.title ?? '';
      final String topicSummary = <String>[
        if (courseTitle.trim().isNotEmpty) courseTitle.trim(),
        if (episodeTitle.trim().isNotEmpty) episodeTitle.trim(),
      ].join(' · ');
      final int lineIndex = state.lines.indexOf(activeLine);
      final String excerpt = lineIndex < 0
          ? _oralCoachSubtitleExcerpt(state.lines)
          : _oralCoachSubtitleExcerpt(
              state.lines.skip((lineIndex - 3).clamp(0, lineIndex)).take(
                lineIndex < 3 ? lineIndex + 4 : 7,
              ).where((PlayerSubtitleLine line) => line != activeLine).toList(),
            );
      final String currentLine = activeLine.english.trim();
      final Widget coach = StudyOralCoachTab(
        topicSummary: currentLine.isNotEmpty
            ? '当前句 · $currentLine'
            : (topicSummary.isNotEmpty ? topicSummary : '本集视频'),
        articleExcerpt: <String>[
          if (currentLine.isNotEmpty) currentLine,
          if (excerpt.trim().isNotEmpty) excerpt.trim(),
        ].join('\n'),
        courseTitle: courseTitle,
        episodeTitle: episodeTitle,
        hasTranscript: excerpt.isNotEmpty || currentLine.isNotEmpty,
        episodeId: courseContext.episode?.id ?? widget.episodeId,
        // Close the loop: video line → scenario speak → later review weak items.
        initialScenarioId: 'video_line',
        hintEnable: true,
        embedded: true,
      );
      // In-player companion sheet — keep the video page underneath.
      final double sheetHeight = MediaQuery.sizeOf(context).height * 0.78;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: AppDesignTokens.appWhite,
        builder: (BuildContext sheetContext) {
          return SizedBox(
            height: sheetHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '口语数字人',
                          style: TextStyle(
                            color: AppDesignTokens.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: Icon(
                          Icons.close_rounded,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: coach),
              ],
            ),
          );
        },
      );
    } finally {
      _oralCoachOpen = false;
    }
  }

  void _selectStudyTab(
    StudyModeTab tab,
    PlayerCourseLookupResult courseContext,
    PlayerSubtitleLine activeLine,
  ) {
    if (tab == StudyModeTab.dictation) {
      unawaited(_enterDictationPractice());
      return;
    }
    if (tab == StudyModeTab.coach) {
      unawaited(_openOralCoach(courseContext, activeLine));
      return;
    }
    if (tab == StudyModeTab.shadowing) {
      setState(() {
        _studyPlanStep = StudyPlanStep.output;
        _studyPlanDone.add(StudyPlanStep.intensive);
      });
      unawaited(_openShadowingPractice());
      return;
    }
    setState(() {
      _studyTab = tab;
      // Dictation still auto-enables mosaic; other tabs
      // keep the user's current choice.
      if (tab == StudyModeTab.dictation) {
        _hardsubMosaicEnabled = true;
      }
      if (tab == StudyModeTab.subtitles) {
        _studyPlanStep = StudyPlanStep.intensive;
      } else if (tab == StudyModeTab.dictation) {
        _studyPlanStep = StudyPlanStep.output;
        _studyPlanDone.add(StudyPlanStep.intensive);
      } else if (tab == StudyModeTab.practice) {
        _studyPlanStep = StudyPlanStep.output;
        _studyPlanDone.add(StudyPlanStep.intensive);
      } else if (tab == StudyModeTab.wordCards) {
        _studyPlanStep = StudyPlanStep.review;
      }
    });
  }

  Widget _buildFullscreenStudyPanel(
    PlayerCourseLookupResult courseContext,
    Set<String> savedVocabularyWords,
    Set<String> learnedVocabularyWords,
    Set<String> keyVocabularyWords,
    SubtitleChunkHighlighter? chunkHighlighter,
  ) {
    return ValueListenableBuilder<int>(
      valueListenable: _fullscreenStudyRevision,
      builder: (context, _, child) {
        if (!mounted) return const SizedBox.shrink();
        final PlayerSubtitleLine activeLine =
            state.visibleLine ?? _emptySubtitleLine;
        return Column(
          children: <Widget>[
            StudyModeActiveHeader(
              value: _studyTab,
              onBackToSubtitles: () => _selectStudyTab(
                StudyModeTab.subtitles,
                courseContext,
                activeLine,
              ),
            ),
            Expanded(
              child: _buildStudyTabBody(
                courseContext: courseContext,
                settings: ref.read(learningSettingsProvider),
                canGenerateAiSubtitles:
                    (_videoAsset?.isNotEmpty ?? false) && !_usingAiSubtitles,
                visibleAssessment: selectPronunciationTarget(
                  state: state,
                  videoSource: _assessmentVideoSource(),
                  videoReady: _videoReady,
                  videoDuration: _videoDuration,
                ),
                activeLine: activeLine,
                savedVocabularyWords: savedVocabularyWords,
                learnedVocabularyWords: learnedVocabularyWords,
                keyVocabularyWords: keyVocabularyWords,
                onContextGoalReached: _handleContextGoalReached,
                chunkHighlighter: chunkHighlighter,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStudyTabBody({
    required PlayerCourseLookupResult courseContext,
    required LearningSettingsState settings,
    required bool canGenerateAiSubtitles,
    bool emptySubtitleHardsubHint = false,
    required PronunciationTargetSelection visibleAssessment,
    required PlayerSubtitleLine activeLine,
    required Set<String> savedVocabularyWords,
    required Set<String> learnedVocabularyWords,
    required Set<String> keyVocabularyWords,
    ValueChanged<String>? onContextGoalReached,
    SubtitleChunkHighlighter? chunkHighlighter,
  }) {
    final bool englishGenBusy = _isEnglishSubtitleGenerationBusy();
    final ({String text, double? value, String preview})? englishGenUi =
        englishGenBusy ? _englishGenerationProgressUi() : null;
    final ReadingFrequencyLexicon? freqLexicon = ref
        .watch(readingFrequencyLexiconProvider)
        .asData
        ?.value;
    final String? activeDifficultyLabel = () {
      final String en = activeLine.english.trim();
      if (en.isEmpty || freqLexicon == null || freqLexicon.topWords.isEmpty) {
        return null;
      }
      final VideoDifficultyEstimate estimate = estimateSentenceDifficulty(
        englishText: en,
        topFrequencyWords: freqLexicon.topWords,
      );
      return dualDifficultyLabel(estimate.cefr);
    }();
    switch (_studyTab) {
      case StudyModeTab.subtitles:
        if (state.hasLines) {
          return PlayerTranscriptPanel(
            episodeId: widget.episodeId,
            lines: state.lines,
            activeIndex: state.activeLineIndex,
            activeDifficultyLabel: activeDifficultyLabel,
            kpCueStartMs: _kpCueStartMs,
            timelineFollowEpoch: state.timelineFollowEpoch,
            locateEpoch: _subtitleLocateEpoch,
            subtitleMode: state.subtitleMode,
            currentWordIndex: state.currentWordIndex,
            wordHighlight: _wordUiTick,
            fontScale: settings.fontScale,
            highlightWords: settings.highlightWords,
            subtitleLetterCase: settings.subtitleLetterCase,
            subtitleWordHighlightStyle: settings.subtitleWordHighlightStyle,
            subtitleWordHighlightBorderWidth:
                settings.subtitleWordHighlightBorderWidth,
            fragmentsBySentenceStartMs: _usingAsrSentences
                ? _asrFragmentsBySentenceStartMs
                : const <int, List<PlayerSubtitleLine>>{},
            savedVocabularyWords: savedVocabularyWords,
            learnedVocabularyWords: learnedVocabularyWords,
            keyVocabularyWords: keyVocabularyWords,
            onContextGoalReached: onContextGoalReached,
            chunkHighlighter: chunkHighlighter,
            onTapLine: _goToLine,
            onCollectWord: (String word) =>
                _handleCollectWord(word, courseContext),
            onCollectWordAtTime: (String word, String time) =>
                _handleCollectWord(word, courseContext, time),
            onFavoriteWord: _handleFavoriteWord,
            onBookmarkLine: (int index) =>
                _handleBookmarkLine(index, courseContext),
            isLineBookmarked: _isLineBookmarked,
            onLoopFromLine: _handleLoopFromLine,
            onDictationLine: _handleDictationLine,
            onPracticeLine: _handlePracticeLine,
            onAiExplain: _handleAiExplain,
            onAssessLine: _handleAssessLine,
            pronunciationUnavailableReasonForLine:
                _pronunciationUnavailableReasonForLine,
            loopingLineIndex: state.isLooping ? state.activeLineIndex : null,
            isPlaying: state.isPlaying,
            onTogglePlaying: _handleTogglePlaying,
            onPronounce: _stopVideo,
            onStartProofread: state.hasLines
                ? () => unawaited(_openProofreadWizard())
                : null,
            onRerecognizeEnglish: _aiEnglishActionDisabled
                ? null
                : () => unawaited(_handleAiEnglishAction()),
            onRerecognizeChinese: !_generatingAiSubtitles
                ? () => unawaited(
                    _handleResetEpisodeSubtitles(SubtitleResetSide.chinese),
                  )
                : null,
            onRegenerateAiLine: _usingAiSubtitles
                ? _handleRegenerateAiLine
                : null,
            onEditEnglishLine: _editEnglishLine,
            onEditSubtitleLine: _editSubtitleLine,
            onResegment: _resegmentSubtitleLines,
            onEditLineNote: _editLineNote,
            lineNotesByStartMs: _lineNotesByStartMs,
            studyDarkStyle: true,
            blindListening:
                _blindListening ||
                SubtitleDisplayMode.isBlind(state.subtitleMode),
            showAiGenerateSubtitles: canGenerateAiSubtitles,
            emptySubtitleHardsubHint: emptySubtitleHardsubHint,
            embeddedSoftTrackCount: _embeddedSubtitleTracks.length,
            generatingAiSubtitles: englishGenBusy,
            aiSubtitleProgressValue:
                englishGenUi?.value ?? _aiSubtitleProgressValue,
            aiSubtitleProgressText:
                englishGenUi?.text ?? _aiSubtitleProgressText,
            aiSubtitlePreviewText:
                englishGenUi?.preview ?? _aiSubtitlePreviewText,
            aiSubtitleErrorText: _aiSubtitleErrorText,
            onGenerateAiSubtitles: englishGenBusy
                ? null
                : _handleGenerateAiSubtitles,
            bilingualPipelineLabel: _bilingualPipelineLabel,
            bilingualPipelineProgressValue: _bilingualPipelineProgress,
            showAiCompleteButton: _bilingualShowAiComplete,
            onAiComplete: _bilingualShowAiComplete
                ? _handleAiCompleteSubtitles
                : null,
            onCancelBilingualPipeline:
                _bilingualPhase == BilingualPipelinePhase.asrProofreading ||
                    _bilingualPhase == BilingualPipelinePhase.ocrRunning ||
                    _bilingualPhase == BilingualPipelinePhase.ocrSlow
                ? _handleCancelBilingualPipeline
                : null,
            onDictionaryOpened: _handleDictionaryOpened,
            onDictionaryClosed: _handleDictionaryClosed,
          );
        }
        if (canGenerateAiSubtitles || englishGenBusy) {
          return PlayerSubtitleList(
            episodeId: widget.episodeId,
            lines: const <PlayerSubtitleLine>[],
            activeIndex: 0,
            subtitleMode: '双语',
            currentWordIndex: 0,
            fontScale: settings.fontScale,
            highlightWords: settings.highlightWords,
            subtitleLetterCase: settings.subtitleLetterCase,
            savedVocabularyWords: savedVocabularyWords,
            learnedVocabularyWords: learnedVocabularyWords,
            keyVocabularyWords: keyVocabularyWords,
            onContextGoalReached: onContextGoalReached,
            chunkHighlighter: chunkHighlighter,
            onTapLine: (_) {},
            onCollectWord: (_) {},
            onBookmarkLine: (_) {},
            onLoopFromLine: (_) {},
            onDictationLine: (_) {},
            onPracticeLine: (_) {},
            onAiExplain: (_) {},
            onPronounce: _stopVideo,
            showAiGenerateSubtitles: true,
            emptySubtitleHardsubHint: emptySubtitleHardsubHint,
            embeddedSoftTrackCount: _embeddedSubtitleTracks.length,
            generatingAiSubtitles: englishGenBusy,
            aiSubtitleProgressValue:
                englishGenUi?.value ??
                _aiSubtitleProgressValue ??
                _bilingualPipelineProgress,
            aiSubtitleProgressText:
                englishGenUi?.text ??
                _aiSubtitleProgressText ??
                _bilingualPipelineLabel ??
                kSubtitleCloudGenerationQueuedLabel,
            aiSubtitlePreviewText:
                englishGenUi?.preview ??
                _aiSubtitlePreviewText ??
                '云端 5060 Ti 识别中，完成后会出现可跟读字幕',
            aiSubtitleErrorText: _aiSubtitleErrorText,
            onGenerateAiSubtitles: englishGenBusy
                ? null
                : _handleGenerateAiSubtitles,
            bilingualPipelineLabel: _bilingualPipelineLabel,
            bilingualPipelineProgressValue: _bilingualPipelineProgress,
            showAiCompleteButton: _bilingualShowAiComplete,
            onAiComplete: _bilingualShowAiComplete
                ? _handleAiCompleteSubtitles
                : null,
            onCancelBilingualPipeline:
                _bilingualPhase == BilingualPipelinePhase.asrProofreading ||
                    _bilingualPhase == BilingualPipelinePhase.ocrRunning ||
                    _bilingualPhase == BilingualPipelinePhase.ocrSlow
                ? _handleCancelBilingualPipeline
                : null,
            studyDarkStyle: true,
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
          children: <Widget>[
            const SizedBox(height: 24),
            Text(
              emptySubtitleHardsubHint
                  ? '画面内已有字幕（硬字幕）\n点「语音识别」生成可跟读的词级字幕'
                  : (_embeddedSubtitleTracks.isNotEmpty
                        ? '检测到内嵌字幕轨\n点「语音识别」生成可学习字幕，或稍后再试提取'
                        : '当前剧集没有可用字幕或视频\n导入本地视频后可用语音识别生成字幕'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.5,
                color: StudyShellTokens.textSecondary,
              ),
            ),
          ],
        );
      case StudyModeTab.shadowing:
        // Dedicated practice page owns 跟读/配音; do not replace subtitle list.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _studyTab != StudyModeTab.shadowing) {
            return;
          }
          setState(() => _studyTab = StudyModeTab.subtitles);
          if (state.hasLines) {
            unawaited(_openShadowingPractice());
          }
        });
        return const SizedBox.shrink();
      case StudyModeTab.coach:
        // Coach opens as a modal (press-hold simplex). Keep a bridge panel
        // so the study tab never looks like a dead end.
        final StudyShellColors coachColors = StudyShellColors.of(context);
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.record_voice_over_rounded,
                  color: coachColors.accent,
                  size: 36,
                ),
                const SizedBox(height: 10),
                Text(
                  '数字人按住开口',
                  style: TextStyle(
                    color: coachColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '围绕当前句练习，松开结束；不走全双工抢话',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: coachColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: coachColors.accent,
                    foregroundColor: coachColors.accentOn,
                  ),
                  onPressed: () =>
                      unawaited(_openOralCoach(courseContext, activeLine)),
                  icon: const Icon(Icons.mic_rounded, size: 18),
                  label: const Text('打开数字人'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _openEpisodeReview,
                  child: const Text('本集进复习'),
                ),
              ],
            ),
          ),
        );
      case StudyModeTab.dictation:
        if (!_dictationPracticeOn) {
          final StudyShellColors colors = StudyShellColors.of(context);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.edit_note_rounded, color: colors.accent, size: 36),
                  const SizedBox(height: 10),
                  Text(
                    '听写练习已关闭',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '点底部工具条「听写·关」开关即可重新打开',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.accentOn,
                    ),
                    onPressed: () => unawaited(_enterDictationPractice()),
                    child: const Text('打开听写练习'),
                  ),
                ],
              ),
            ),
          );
        }
        final List<DictationQueueItem> queue = ref.watch(
          dictationQueueProvider,
        );
        final bool usingQueue = _dictationQueueMode && queue.isNotEmpty;
        final PlayerSubtitleLine dictationLine;
        if (usingQueue) {
          final DictationQueueItem item =
              queue[_dictationQueueIndex.clamp(0, queue.length - 1)];
          dictationLine = PlayerSubtitleLine(
            startTime: item.startTime,
            english: item.english,
            chinese: item.chinese,
            startMs: item.startMs,
            endMs: item.endMs,
          );
        } else {
          dictationLine = activeLine;
        }
        return StudyDictationTab(
          line: dictationLine,
          hasLine: usingQueue || state.hasLines,
          queue: queue,
          queueIndex: usingQueue
              ? _dictationQueueIndex.clamp(0, queue.length - 1)
              : 0,
          usingQueue: usingQueue,
          onSelectQueueIndex: (int index) {
            if (index < 0 || index >= queue.length) return;
            setState(() {
              _dictationQueueMode = true;
              _dictationQueueIndex = index;
            });
            final DictationQueueItem item = queue[index];
            final int lineIndex = state.lines.indexWhere(
              (PlayerSubtitleLine line) =>
                  line.startMs == item.startMs && line.english == item.english,
            );
            if (lineIndex >= 0) {
              _goToLine(lineIndex);
            }
          },
          onClearQueue: () async {
            await ref.read(dictationQueueProvider.notifier).clear();
            if (!mounted) return;
            setState(() {
              _dictationQueueMode = false;
              _dictationQueueIndex = 0;
            });
            _showMessage('已清空听写队列');
          },
          onPrevious: () {
            if (usingQueue && _dictationQueueIndex > 0) {
              setState(() => _dictationQueueIndex -= 1);
              return;
            }
            _handlePreviousLine();
          },
          onNext: () {
            if (usingQueue && _dictationQueueIndex < queue.length - 1) {
              setState(() => _dictationQueueIndex += 1);
              return;
            }
            _handleNextLine();
          },
          onAddToQueue: () =>
              _handleAddDictationQueue(courseContext, difficult: false),
          onMarkDifficult: () =>
              _handleAddDictationQueue(courseContext, difficult: true),
          onDictationResult: (DictationDiffResult result) {
            _handleDictationResult(result, courseContext, dictationLine);
          },
        );
      case StudyModeTab.practice:
        return StudyPracticeTab(
          lines: state.lines,
          activeIndex: state.activeLineIndex,
          onCollectWord: (String word) {
            _handleFavoriteWord(word);
          },
          onGoToLine: _goToLine,
          onReplayLine: _handleReplayLine,
          onSessionCompleted:
              widget.videoPlanActivity == 'practice' &&
                  widget.todayTaskId != null
              ? () async {
                  await ref
                      .read(todayPathProvider.notifier)
                      .markDone(widget.todayTaskId!);
                  if (mounted) _showMessage('本集练习已计入今日计划');
                }
              : null,
          planCurrent: _studyPlanStep,
          planCompleted: _studyPlanDone,
          planStrict: widget.dramaPlan,
          onPlanSelect: (StudyPlanStep step) {
            setState(() {
              _studyPlanStep = step;
              switch (step) {
                case StudyPlanStep.watch:
                case StudyPlanStep.intensive:
                  _studyTab = StudyModeTab.subtitles;
                  break;
                case StudyPlanStep.output:
                  _studyTab = StudyModeTab.dictation;
                  _hardsubMosaicEnabled = true;
                  break;
                case StudyPlanStep.review:
                  _studyTab = StudyModeTab.wordCards;
                  break;
              }
            });
            if (step == StudyPlanStep.watch) {
              unawaited(_markEpisodeWatched());
              _studyPlanDone.add(StudyPlanStep.watch);
            }
            if (step == StudyPlanStep.review) {
              _studyPlanDone.add(StudyPlanStep.review);
              _openEpisodeReview();
            }
          },
        );
      case StudyModeTab.wordCards:
        final int learnThreshold = ref.watch(
          adaptiveReadingFreqThresholdProvider,
        );
        syncAdaptiveFreqThresholdToPrefs(learnThreshold);
        final ReadingFrequencyLexicon? lexicon = ref
            .watch(readingFrequencyLexiconProvider)
            .asData
            ?.value;
        final List<EpisodeWordCard> cards = buildEpisodeWordCards(
          episodeId: widget.episodeId,
          lines: state.lines,
          words: ref.watch(wordBookProvider),
          phrases: ref.watch(phraseBookProvider),
          learnThreshold: learnThreshold,
          freqRankOf: lexicon?.rankOf,
        );
        return StudyWordCardsTab(
          cards: cards,
          episodeId: widget.episodeId,
          todayTaskId: widget.videoPlanActivity == 'words'
              ? widget.todayTaskId
              : null,
          onJumpToCard: _handleJumpToWordCard,
          onFavorite: (EpisodeWordCard card) {
            _handleFavoriteWord(card.text);
          },
          onSpeak: (EpisodeWordCard card) {
            unawaited(_speakWordCard(card));
          },
        );
    }
  }

  void _handleJumpToWordCard(EpisodeWordCard card) {
    if (!state.hasLines) return;
    int lineIndex = -1;
    if (card.startMs != null) {
      lineIndex = state.lines.indexWhere(
        (PlayerSubtitleLine line) =>
            line.startMs <= card.startMs! && card.startMs! < line.endMs,
      );
      if (lineIndex < 0) {
        // Nearest line by start time.
        int best = 0;
        int bestDelta = 1 << 30;
        for (int i = 0; i < state.lines.length; i++) {
          final int delta = (state.lines[i].startMs - card.startMs!).abs();
          if (delta < bestDelta) {
            bestDelta = delta;
            best = i;
          }
        }
        lineIndex = best;
      }
    }
    if (lineIndex < 0 && card.exampleEn != null) {
      lineIndex = state.lines.indexWhere(
        (PlayerSubtitleLine line) =>
            line.english.trim().toLowerCase() ==
            card.exampleEn!.trim().toLowerCase(),
      );
    }
    if (lineIndex < 0) {
      final String needle = card.text.toLowerCase();
      lineIndex = state.lines.indexWhere(
        (PlayerSubtitleLine line) =>
            line.english.toLowerCase().contains(needle),
      );
    }
    if (lineIndex >= 0) {
      setState(() => _studyTab = StudyModeTab.subtitles);
      _goToLine(lineIndex);
      _handleReplayLine();
    } else {
      _showMessage('未找到对应字幕句');
    }
  }

  Future<void> _speakWordCard(EpisodeWordCard card) async {
    try {
      final String text = card.text.trim();
      if (text.isEmpty) return;
      String? recorded = card.audioUrl?.trim();
      if (recorded == null || recorded.isEmpty) {
        final LearningSettingsState settings = ref.read(
          learningSettingsProvider,
        );
        final entry = await ref
            .read(wordLookupServiceProvider)
            .publicLookup
            ?.call(text, settings);
        recorded = entry?.audioUrl;
      }
      await ref
          .read(wordPronunciationServiceProvider)
          .speak(text, recordedUrl: recorded, allowSynthesisFallback: true);
    } on WordPronunciationException catch (error) {
      if (mounted) _showMessage(error.message);
    }
  }

  void _handleSpeedSelected(String nextSpeed) {
    setState(() {
      state.selectSpeed(nextSpeed);
    });
    _applyPlaybackMode();
  }

  void _handleCycleSpeed() {
    _handleSpeedSelected(StudyBottomControls.nextSpeed(state.speed));
  }

  void _handleSetSubtitleMode(String mode) {
    final String normalized = SubtitleDisplayMode.normalize(mode);
    setState(() {
      state.setSubtitleMode(normalized);
      _blindListening = SubtitleDisplayMode.isBlind(normalized);
      _selectedEmbeddedSubtitleId = null;
    });
    if (normalized != SubtitleDisplayMode.hidden) {
      ref.read(learningSettingsProvider.notifier).setSubtitleMode(normalized);
    }
    final Player? player = _videoPlayer;
    if (player != null) {
      unawaited(suppressPlayerSoftSubtitles(player));
    }
    _applyPlaybackMode();
  }

  void _handleSelectEmbeddedSubtitle(SubtitleTrack? track) {
    // Embedded tracks are reference-only — never paint them on the video.
    setState(() {
      _selectedEmbeddedSubtitleId = null;
      if (track != null) {
        _blindListening = false;
      }
    });
    final Player? player = _videoPlayer;
    if (player != null) {
      unawaited(suppressPlayerSoftSubtitles(player));
    }
    if (track != null) {
      unawaited(_loadEmbeddedSubtitleReference(<SubtitleTrack>[track]));
    }
  }

  void _handleTogglePlaying() {
    if (_pronunciationDialogActive) return;
    final bool pausing = state.isPlaying;
    _pausedForLookup = false;
    setState(() {
      state.togglePlaying(
        allowWithoutLines:
            (_videoAsset?.isNotEmpty ?? false) && _videoErrorText == null,
      );
    });
    _applyPlaybackMode();
    if (pausing) {
      unawaited(_enqueueJingjiangPauseMoment());
      unawaited(_maybeBanxueOnSignificantPause());
    } else if (state.isPlaying) {
      ref.read(companionProactiveTeachGateProvider).noteResumed();
      _lastTrackedVideoPosition = _currentVideoPosition();
      _recordCurrentSentenceStudy();
      _recordCurrentLineWords();
    }
  }

  /// 伴学: only after a held pause + cooldown (ball/AI-explain bypasses this).
  Future<void> _maybeBanxueOnSignificantPause() async {
    if (!ref.read(companionBallProvider).mode.shouldProactiveTeach) return;
    if (!state.hasLines) return;
    final CompanionProactiveTeachGate gate =
        ref.read(companionProactiveTeachGateProvider);
    gate.notePaused();
    await Future<void>.delayed(kBanxueSignificantPause);
    if (!mounted || state.isPlaying) return;
    final int idx = state.activeLineIndex.clamp(0, state.lines.length - 1);
    await _openBanxueTeach(state.lines[idx], force: false);
  }

  /// 精讲模式: silently record current subtitle ± nearby lines (no teach sheet).
  Future<void> _enqueueJingjiangPauseMoment() async {
    if (!state.hasLines) return;
    final int idx =
        state.activeLineIndex.clamp(0, state.lines.length - 1);
    final PlayerSubtitleLine line = state.lines[idx];
    final ImmersiveTutorLaunchContext launch =
        ImmersiveTutorLaunchContext.fromSubtitleLine(
      line: line,
      episodeId: widget.episodeId,
      allLines: state.lines,
      nearbyRadius: ImmersiveTutorLaunchContext.defaultNearbyRadius,
    );
    if (launch.contextExcerpt.trim().isEmpty) return;
    final CompanionTeachPolicy policy = ref.read(companionBallProvider).mode;
    final bool queued = await enqueueJingjiangIfEnabled(
      account: companionTeachAccount(),
      materialType: launch.materialType,
      materialId: launch.materialId,
      excerpt: launch.contextExcerpt,
      passage: launch.contextPassage,
      chinese: launch.chinese,
      timeSeconds: launch.timeSeconds,
      policy: policy,
    );
    if (queued) {
      ref.read(companionBallProvider.notifier).syncPendingFromStore();
    }
  }

  /// On the 跟读 tab, bottom play matches the toolbar volume button.
  void _handleShadowingTogglePlaying() {
    if (_pronunciationDialogActive) return;
    _pausedForLookup = false;
    if (state.isPlaying) {
      setState(() => state.isPlaying = false);
      _applyPlaybackMode();
      return;
    }
    final VoidCallback? playOriginal = _shadowingPlayOriginal;
    if (playOriginal != null) {
      playOriginal();
      return;
    }
    if (state.hasLines) {
      _handleReplayLine();
      return;
    }
    _handleTogglePlaying();
  }

  VoidCallback get _effectiveTogglePlaying => _handleTogglePlaying;

  void _handleSystemPlay() {
    if (!_oralCoachOpen && !state.isPlaying) {
      _handleTogglePlaying();
    }
  }

  void _handleSystemPause() {
    if (state.isPlaying) {
      _handleTogglePlaying();
    }
  }

  void _handlePreviousLine() {
    if (_favoritesOnly) {
      final int prev = _nearestFavoriteLineIndex(
        from: state.activeLineIndex,
        forward: false,
      );
      if (prev < 0) {
        _showMessage('没有上一句收藏');
        return;
      }
      _goToLine(prev);
      _recordCurrentSentenceStudy();
      _lastTrackedVideoPosition = _currentVideoPosition();
      _applyPlaybackMode();
      return;
    }
    setState(state.previousLine);
    _syncTranscriptReader();
    _seekToActiveLine();
    _recordCurrentSentenceStudy();
    _lastTrackedVideoPosition = _currentVideoPosition();
    _applyPlaybackMode();
  }

  void _handleReplayLine() {
    _goToLine(state.activeLineIndex);
    _showMessage('已重播当前句');
  }

  void _handleNextLine() {
    if (_favoritesOnly) {
      final int next = _nearestFavoriteLineIndex(
        from: state.activeLineIndex,
        forward: true,
      );
      if (next < 0) {
        _showMessage('没有下一句收藏');
        return;
      }
      _goToLine(next);
      _recordCurrentSentenceStudy();
      _lastTrackedVideoPosition = _currentVideoPosition();
      _applyPlaybackMode();
      return;
    }
    setState(state.nextLine);
    _syncTranscriptReader();
    _seekToActiveLine();
    _recordCurrentSentenceStudy();
    _lastTrackedVideoPosition = _currentVideoPosition();
    _applyPlaybackMode();
  }

  int _nearestFavoriteLineIndex({required int from, required bool forward}) {
    if (!state.hasLines) return -1;
    if (forward) {
      for (int i = from + 1; i < state.lines.length; i++) {
        if (_isLineBookmarked(i)) return i;
      }
      return -1;
    }
    for (int i = from - 1; i >= 0; i--) {
      if (_isLineBookmarked(i)) return i;
    }
    return -1;
  }

  Future<void> _openShadowingPractice({
    int? lineIndex,
    bool dubbing = false,
  }) async {
    if (!state.hasLines) {
      _showMessage('当前没有可跟读的字幕');
      return;
    }
    final int index = (lineIndex ?? state.activeLineIndex).clamp(
      0,
      state.lines.length - 1,
    );
    setState(() {
      state.isShadowing = true;
      state.activeLineIndex = index;
      if (!state.pauseAtSentenceEnd) {
        state.togglePauseAtSentenceEnd();
      }
      if (state.isPlaying) {
        state.isPlaying = false;
      }
      // Keep subtitle list visible under the practice route.
      if (_studyTab == StudyModeTab.shadowing) {
        _studyTab = StudyModeTab.subtitles;
      }
    });
    PlayerSystemMediaControls.updatePlaybackState(isPlaying: false);
    try {
      await _videoPlayer?.pause();
    } catch (_) {}
    if (!mounted) return;
    await ShadowingPracticeScreen.open(
      context,
      lines: List<PlayerSubtitleLine>.from(state.lines),
      initialLineIndex: index,
      episodeId: widget.episodeId,
      videoSource: _localPlayableVideoPath() ?? _videoAsset,
      initialMode: dubbing
          ? ShadowingPracticeMode.dubbing
          : ShadowingPracticeMode.shadowing,
      resolveAssessment: _selectPronunciationForLine,
      onReplaySentence: (int i) {
        if (!mounted) return;
        setState(() => state.activeLineIndex = i);
        _handleReplayLine();
      },
      onDubPlaybackRequested:
          ({
            required int startMs,
            required int endMs,
            required String userWavPath,
            bool continuous = false,
          }) {
            return _handleDubPlayback(
              startMs: startMs,
              endMs: endMs,
              userWavPath: userWavPath,
              continuous: continuous,
            );
          },
      onExportShareRequested: ({required bool fullEpisode}) {
        return _handleDubExportShare(fullEpisode: fullEpisode);
      },
      onPracticeCompleted: () {
        ref
            .read(learningActivityProvider.notifier)
            .recordShadowingToggle(enabled: true);
        _recordCurrentSentenceStudy();
      },
      onScoreForReview: (PlayerSubtitleLine line, int scorePercent) {
        final PlayerCourseLookupResult ctx = resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
        final id = ctx.course?.id ?? widget.courseId;
        final band = id == null ? null : ref.read(videoDifficultyProvider)[id]?.cefr;
        if (band != null && kLearnerBands.contains(band)) {
          unawaited(ref.read(learnerSkillProfileProvider.notifier).recordProbe(
            skill: LearnerSkill.speaking, itemId: 'shadow:${widget.episodeId}:${line.startMs}',
            correct: scorePercent >= 75, band: band,
          ));
        }
        if (scorePercent >= 75) {
          unawaited(_markEpisodeOutputPassed());
          return;
        }
        unawaited(
          () async {
            await ref.read(dailyReviewProvider.notifier).ingestShadowingFail(
                  episodeId: widget.episodeId,
                  english: line.english,
                  chinese: line.chinese,
                  startMs: line.startMs,
                  endMs: line.endMs,
                  startTime: line.startTime,
                  scorePercent: scorePercent,
                  courseTitle: ctx.course?.title,
                  episodeTitle: ctx.episode == null
                      ? null
                      : '第 ${ctx.episode!.numberStr} 集',
                );
            if (mounted) await _syncEpisodeDueClips();
          }().catchError((Object error) {
            if (mounted) _showMessage('这句暂未加入复习，可稍后重试');
          }),
        );
      },
      onOpenFullDialog: (PronunciationAssessmentTarget target) {
        unawaited(_openPronunciationAssessment(target));
      },
      dubRangeStartMs: _effectiveDubStartMs,
      dubRangeEndMs: _effectiveDubEndMs,
      dubRangeLabel: _hasDubRange ? _dubRangeLabel : null,
      onAdjustDubRange: _adjustDubRange,
      pauseAtSentenceEnd: state.pauseAtSentenceEnd,
      onTogglePauseAtSentenceEnd: () {
        setState(() => state.togglePauseAtSentenceEnd());
      },
    );
    if (mounted) {
      setState(() => state.isShadowing = false);
    }
  }

  void _setHardsubMosaicEnabled(bool enabled) {
    setState(() => _hardsubMosaicEnabled = enabled);
  }

  void _handleToggleShadowing() {
    unawaited(_openShadowingPractice());
  }

  void _handleDictionaryOpened() {
    if (!state.isPlaying || _pronunciationDialogActive) {
      return;
    }
    _pausedForLookup = true;
    setState(() => state.isPlaying = false);
    PlayerSystemMediaControls.updatePlaybackState(isPlaying: false);
    unawaited(_videoPlayer?.pause());
  }

  void _handleContextGoalReached(String word) {
    unawaited(
      ref.read(wordBookProvider.notifier).markDueFromContextGoal(word),
    );
  }

  void _handleDictionaryClosed() {
    if (!_pausedForLookup) {
      return;
    }
    _pausedForLookup = false;
    if (_pronunciationDialogActive || !mounted) {
      return;
    }
    setState(() => state.isPlaying = true);
    _applyPlaybackMode();
  }

  void _handleToggleEpisodeFavorite(PlayerCourseLookupResult courseContext) {
    if (!state.hasLines) {
      _showMessage('当前没有可收藏的句子');
      return;
    }
    _handleBookmarkLine(state.activeLineIndex, courseContext);
  }

  bool _isLineBookmarked(int index) {
    if (!state.hasLines || index < 0 || index >= state.lines.length) {
      return false;
    }
    final PlayerSubtitleLine line = state.lines[index];
    return ref
        .read(wordBookProvider.notifier)
        .containsFavoriteSentence(
          english: line.english,
          lineKey: '${line.startMs}-${line.endMs}',
          episodeId: widget.episodeId,
        );
  }

  Future<void> _handleAddDictationQueue(
    PlayerCourseLookupResult courseContext, {
    required bool difficult,
  }) async {
    if (!state.hasLines) {
      return;
    }
    final PlayerSubtitleLine line = state.activeLine;
    final LibraryCourseData? course = courseContext.course;
    final LibraryEpisodeItem? episode = courseContext.episode;
    final DictationQueueItem item = DictationQueueItem(
      id: DictationQueueItem.buildId(
        episodeId: episode?.id ?? widget.episodeId,
        startMs: line.startMs,
        endMs: line.endMs,
        english: line.english,
      ),
      english: line.english,
      chinese: line.chinese,
      startMs: line.startMs,
      endMs: line.endMs,
      startTime: line.startTime,
      episodeId: episode?.id ?? widget.episodeId,
      courseTitle: course?.title,
      episodeTitle: episode == null ? null : '第 ${episode.numberStr} 集',
      difficult: difficult,
      addedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final bool added = await ref
        .read(dictationQueueProvider.notifier)
        .addOrUpdate(item);
    if (difficult) {
      await ref.read(dictationQueueProvider.notifier).markDifficult(item.id);
    }
    // Always enroll the line into the unified FSRS clip queue.
    unawaited(
      ref
          .read(dailyReviewProvider.notifier)
          .ingestClip(
            episodeId: episode?.id ?? widget.episodeId,
            english: line.english,
            chinese: line.chinese,
            startMs: line.startMs,
            endMs: line.endMs,
            startTime: line.startTime,
            courseTitle: course?.title,
            episodeTitle: episode == null ? '本集' : '第 ${episode.numberStr} 集',
            origin: difficult ? 'dictation_hard' : 'dictation',
            softGrade: difficult ? fsrs.Rating.hard : null,
          ),
    );
    if (!mounted) return;
    setState(() {
      _dictationQueueMode = true;
      final List<DictationQueueItem> queue = ref.read(dictationQueueProvider);
      final int index = queue.indexWhere(
        (DictationQueueItem e) => e.id == item.id,
      );
      _dictationQueueIndex = index >= 0 ? index : 0;
    });
    if (difficult) {
      _showMessage(added ? '已加入听写队列，并进入统一复习' : '已标记困难并同步到统一复习');
    } else {
      _showMessage(added ? '已加入听写队列（同步复习）' : '该句已在听写队列中');
    }
  }

  void _handleDictationResult(
    DictationDiffResult result,
    PlayerCourseLookupResult courseContext,
    PlayerSubtitleLine line,
  ) {
    final id = courseContext.course?.id ?? widget.courseId;
    final level = id == null ? null : ref.read(videoDifficultyProvider)[id]?.cefr;
    if (level != null && kLearnerBands.contains(level) && line.english.trim().isNotEmpty) {
      unawaited(ref.read(learnerSkillProfileProvider.notifier).recordProbe(
        skill: LearnerSkill.listening,
        itemId: 'dictation:${widget.episodeId}:${line.startMs}',
        correct: result.exact,
        band: level,
      ));
    }
    if (result.exact) {
      unawaited(_markEpisodeOutputPassed());
      return;
    }
    final LibraryCourseData? course = courseContext.course;
    final LibraryEpisodeItem? episode = courseContext.episode;
    unawaited(
      ref
          .read(dailyReviewProvider.notifier)
          .ingestClip(
            episodeId: episode?.id ?? widget.episodeId,
            english: line.english,
            chinese: line.chinese,
            startMs: line.startMs,
            endMs: line.endMs,
            startTime: line.startTime,
            courseTitle: course?.title,
            episodeTitle: episode == null ? '本集' : '第 ${episode.numberStr} 集',
            origin: 'dictation',
            softGrade: fsrs.Rating.again,
          ),
    );
    unawaited(_syncEpisodeDueClips());
    int saved = 0;
    for (final String word in result.reviewWords) {
      final bool ok = ref
          .read(wordBookProvider.notifier)
          .addFavoriteWord(
            rawWord: word,
            episodeId: episode?.id ?? widget.episodeId,
            course: course?.title ?? '课程',
            episode: episode == null ? '本集' : '第 ${episode.numberStr} 集',
            time: line.startTime,
            lineKey: '${line.startMs}-${line.endMs}',
            sentence: line.english,
            chinese: line.chinese,
          );
      if (ok) saved += 1;
    }
    if (saved > 0) {
      _showMessage('已将 $saved 个错/漏词加入单词本，整句进入统一复习');
    } else {
      _showMessage('本句已进入统一复习队列');
    }
  }

  void _handleToggleLoop() {
    _handleToggleSentenceLoop();
  }

  void _handleToggleSentenceLoop() {
    final bool enabling =
        _loopSettings.mode != StudyLoopMode.sentence && !state.isLooping;
    setState(() {
      if (enabling) {
        _loopSettings = _loopSettings.copyWith(
          mode: StudyLoopMode.sentence,
          clearAb: true,
        );
        state.isLooping = true;
        _loopCompleted = 0;
        _loopIntervalPending = false;
      } else {
        _loopSettings = _loopSettings.copyWith(mode: StudyLoopMode.off);
        state.isLooping = false;
        _loopCompleted = 0;
        _loopIntervalPending = false;
      }
    });
    _syncTranscriptReader();
    _showMessage(state.isLooping ? '已开启单句循环' : '已关闭单句循环');
    if (state.isLooping && state.hasLines) {
      _seekToActiveLine();
    }
  }

  void _handleToggleAbLoop() {
    final int now = _videoPosition.inMilliseconds;
    if (_loopSettings.mode == StudyLoopMode.ab && _loopSettings.hasAbRange) {
      setState(() {
        _loopSettings = const StudyLoopSettings();
        state.isLooping = false;
        _loopCompleted = 0;
        _loopIntervalPending = false;
      });
      _syncTranscriptReader();
      _showMessage('已关闭 A-B 复读');
      return;
    }
    if (_loopSettings.mode == StudyLoopMode.ab &&
        _loopSettings.abStartMs != null &&
        _loopSettings.abEndMs == null) {
      final int start = _loopSettings.abStartMs!;
      if (now <= start + 200) {
        _showMessage('请先播放到 A 点之后，再点 AB 设 B');
        return;
      }
      setState(() {
        _loopSettings = _loopSettings.copyWith(abEndMs: now);
        state.isLooping = false;
        _loopCompleted = 0;
      });
      _syncTranscriptReader();
      _showMessage('已设 B 点，开始 A-B 复读');
      // Offer using this window as the 趣配音 clip.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('要把当前 A–B 用作趣配音区间吗？'),
            action: SnackBarAction(
              label: '用作趣配音',
              onPressed: _applyAbAsDubRange,
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      });
      unawaited(() async {
        final Duration target = Duration(milliseconds: start);
        setState(() {
          _videoPosition = target;
          state.positionMs = start;
          state.isPlaying = true;
        });
        await _videoPlayer?.seek(target);
        await _videoPlayer?.play();
      }());
      return;
    }
    setState(() {
      _loopSettings = StudyLoopSettings(
        mode: StudyLoopMode.ab,
        abStartMs: now,
      );
      state.isLooping = false;
      _loopCompleted = 0;
      _loopIntervalPending = false;
    });
    _syncTranscriptReader();
    _showMessage('已设 A 点，再点 AB 设 B 点');
  }

  void _openEpisodeReview() {
    if (!mounted) return;
    final String episodeId = widget.episodeId.trim();
    final String path = episodeId.isEmpty
        ? '${SGRoute.reviewSession.route}?due=1'
        : '${SGRoute.reviewSession.route}?due=1&sourceEpisode=${Uri.encodeQueryComponent(episodeId)}';
    context.push(path);
  }

  Future<void> _openSubtitleSearch() async {
    if (!state.hasLines) {
      _showMessage('本集暂无可搜索的字幕');
      return;
    }
    final List<PlayerSubtitleLine> lines = state.lines;
    final int? hit = await showSubtitleSearchSheet(context, lines);
    if (!mounted || hit == null) return;
    if (!identical(lines, state.lines)) {
      _showMessage('字幕已更新，请重新搜索');
      return;
    }
    _locateSubtitleLine(hit);
  }

  void _locateSubtitleLine(int hit) {
    setState(() {
      _studyTab = StudyModeTab.subtitles;
      final bool wasPlaying = state.isPlaying;
      state
        ..selectLine(hit)
        ..isPlaying = wasPlaying;
      _subtitleLocateEpoch += 1;
    });
    _syncTranscriptReader();
    _seekToActiveLine();
  }

  Future<void> _handleOpenLoopSheet() async {
    final StudyLoopSettings? next = await showStudyLoopSheet(
      context,
      initial: _loopSettings,
      currentPositionMs: _videoPosition.inMilliseconds,
    );
    if (!mounted || next == null) {
      return;
    }
    setState(() {
      _loopSettings = next;
      _loopCompleted = 0;
      _loopIntervalPending = false;
      state.isLooping = next.mode == StudyLoopMode.sentence;
    });
    _syncTranscriptReader();
    switch (next.mode) {
      case StudyLoopMode.off:
        _showMessage('已关闭循环');
      case StudyLoopMode.sentence:
        _showMessage('已开启单句循环');
        if (state.hasLines) {
          _seekToActiveLine();
        }
      case StudyLoopMode.ab:
        _showMessage('已开启 A-B 复读');
        final int? start = next.abStartMs;
        if (start != null) {
          final Duration target = Duration(milliseconds: start);
          setState(() {
            _videoPosition = target;
            state.positionMs = start;
            state.isPlaying = true;
          });
          await _videoPlayer?.seek(target);
          await _videoPlayer?.play();
        }
      case StudyLoopMode.full:
        _showMessage('已开启全片循环');
    }
  }

  Future<void> _applyLoopRestart() async {
    if (_loopSettings.countLimit > 0) {
      _loopCompleted += 1;
      if (_loopCompleted >= _loopSettings.countLimit) {
        setState(() {
          _loopSettings = _loopSettings.copyWith(mode: StudyLoopMode.off);
          state.isLooping = false;
          state.isPlaying = false;
          _loopCompleted = 0;
        });
        await _videoPlayer?.pause();
        _showMessage('循环次数已完成');
        return;
      }
    }
    if (_loopSettings.intervalSec > 0) {
      if (_loopIntervalPending) {
        return;
      }
      _loopIntervalPending = true;
      setState(() => state.isPlaying = false);
      await _videoPlayer?.pause();
      await Future<void>.delayed(Duration(seconds: _loopSettings.intervalSec));
      _loopIntervalPending = false;
      if (!mounted || _loopSettings.mode == StudyLoopMode.off) {
        return;
      }
    }
    if (_loopSettings.mode == StudyLoopMode.full) {
      setState(() {
        state.selectLine(0);
        state.isPlaying = true;
        _videoPosition = Duration.zero;
      });
      await _videoPlayer?.seek(Duration.zero);
      await _videoPlayer?.play();
      return;
    }
    if (_loopSettings.mode == StudyLoopMode.ab && _loopSettings.hasAbRange) {
      final Duration target = Duration(milliseconds: _loopSettings.abStartMs!);
      setState(() {
        _videoPosition = target;
        state.positionMs = target.inMilliseconds;
        state.isPlaying = true;
      });
      await _videoPlayer?.seek(target);
      await _videoPlayer?.play();
      return;
    }
    _seekToActiveLine();
    setState(() => state.isPlaying = true);
    await _videoPlayer?.play();
  }

  void _handleToggleMuted() {
    final double nextVolume = _isMuted ? 1 : 0;
    _handleVolumeChanged(nextVolume);
    _showMessage(_isMuted ? '已静音' : '已恢复声音');
  }

  Future<void> _handleGenerateAiSubtitles({
    bool forceRegenerate = false,
    bool speechOnly = false,
  }) async {
    if (_generatingAiSubtitles) {
      return;
    }
    if (!forceRegenerate && _isEnglishSubtitleGenerationBusy()) {
      _showMessage(_englishGenerationBusyMessage());
      _ensureEnglishGenerationProgressVisible();
      return;
    }
    final String? videoPath = _videoAsset;
    if (videoPath == null || videoPath.isEmpty) {
      _showMessage('当前视频不可用');
      return;
    }
    if (!forceRegenerate && state.hasLines) {
      await _handleAiEnglishAction();
      return;
    }
    await _bilingualPipeline?.cancel();
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final bool showProgressDialog = state.hasLines;
    setState(() {
      _generatingAiSubtitles = true;
      _aiSubtitleProgressValue = null;
      _aiSubtitleProgressText = '正在检查官方字幕...';
      _aiSubtitlePreviewText = null;
      _aiSubtitleErrorText = null;
      _bilingualPipelineLabel = null;
      _bilingualShowAiComplete = false;
      _bilingualPhase = BilingualPipelinePhase.cancelled;
    });
    final ValueNotifier<AsrSubtitleProgress> dialogProgress =
        ValueNotifier<AsrSubtitleProgress>(
          const AsrSubtitleProgress(completedChunks: 0, totalChunks: 0),
        );
    final Future<void>? progressDialogFuture = showProgressDialog
        ? showAiSubtitleGenerationProgressDialog(
            context: context,
            progress: dialogProgress,
          )
        : null;
    final AsrSubtitleCancellationToken cancellationToken =
        AsrSubtitleCancellationToken();
    _aiSubtitleCancellationToken = cancellationToken;
    try {
      final List<PlayerSubtitleLine> referenceLines = speechOnly
          ? const <PlayerSubtitleLine>[]
          : await _ensureOfficialReferenceSubtitles();
      if (!forceRegenerate && referenceLines.isNotEmpty) {
        if (mounted) {
          setState(() => state.replaceLines(referenceLines));
          _showMessage('已加载 B 站软字幕');
        }
        return;
      }
      final bool hasOfficialEnglish = usableReferenceSubtitles(
        referenceLines,
      ).isNotEmpty;
      if (!hasOfficialEnglish) {
        final String? configError = describeAsrConfigurationError(settings);
        if (configError != null) {
          setState(() => _aiSubtitleErrorText = configError);
          _showMessage(configError);
          return;
        }
      }
      final String asrVideoPath = await _resolveAsrVideoPath(videoPath);
      if (!forceRegenerate && !_usingAiSubtitles) {
        final String? cached = await const AsrSubtitleCache().read(
          episodeId: widget.episodeId,
          videoPath: videoPath,
          settings: settings,
          referenceSignature: referenceLines.isEmpty
              ? null
              : subtitleReferenceSignature(referenceLines),
        );
        if (cached != null) {
          final List<PlayerSubtitleLine> lines = parseSubtitleLines(cached);
          if (lines.isNotEmpty && mounted) {
            setState(() {
              state.loadLines(
                lines,
                wordDefinitions: parseSubtitleGlossary(cached),
              );
              _usingAiSubtitles = true;
            });
            _showMessage('已切换到 AI 字幕');
            return;
          }
        }
      }
      final AsrSubtitleJobRunner runner = AsrSubtitleJobRunner();
      final String raw = await runner.run(
        episodeId: widget.episodeId,
        videoPath: asrVideoPath,
        settings: settings,
        referenceSubtitleLines: referenceLines,
        forceRegenerate: forceRegenerate,
        cancellationToken: cancellationToken,
        onProgress: (AsrSubtitleProgress progress) {
          dialogProgress.value = progress;
          if (!mounted) {
            return;
          }
          setState(() {
            _aiSubtitleProgressValue = progress.value;
            _aiSubtitleProgressText = progress.label;
            _aiSubtitlePreviewText = progress.previewText;
          });
        },
      );
      final List<PlayerSubtitleLine> lines = parseSubtitleLines(raw);
      if (!mounted) {
        return;
      }
      setState(() {
        state.loadLines(lines, wordDefinitions: parseSubtitleGlossary(raw));
        _usingAiSubtitles = true;
      });
      if (lines.isNotEmpty) {
        await _persistCompletedBilingualSubtitles(lines);
        if (!mounted) return;
        await _syncManualSubtitlesToCloud(lines, sourceOrigin: 'asr');
        if (!mounted) return;
      }
      final SubtitleReferenceReview review = reviewGeneratedSubtitles(
        generated: lines,
        reference: referenceLines,
      );
      final AsrSubtitleRepairSummary repairSummary = await runner
          .readRepairSummary(
            episodeId: widget.episodeId,
            videoPath: videoPath,
            settings: settings,
          );
      final String? warning = subtitleGenerationWarning(raw);
      if (warning != null && warning.contains('官方')) {
        _showMessage(repairSummary.appendTo('已使用官方字幕生成跟读字幕'));
      } else if (warning != null) {
        _showMessage(repairSummary.appendTo('AI 字幕已生成；$warning'));
      } else if (subtitleReferenceSignature(referenceLines).isNotEmpty) {
        _showMessage(repairSummary.appendTo('AI 字幕已生成，已按原字幕校准'));
      } else if (review.comparedLines == 0) {
        _showMessage(repairSummary.appendTo('AI 字幕已生成（Whisper/云端识别）'));
      } else if (review.differentLines == 0) {
        _showMessage(repairSummary.appendTo('AI 字幕已生成，已通过参考字幕校对'));
      } else {
        _showMessage(repairSummary.appendTo('AI 字幕已生成'));
      }
    } catch (error) {
      if (cancellationToken.isCancelled) return;
      if (mounted) {
        final String message = humanizeAsrSubtitleError(error);
        setState(() {
          _aiSubtitleErrorText = message;
        });
        _showMessage('AI 字幕生成失败：$message');
      }
    } finally {
      if (identical(_aiSubtitleCancellationToken, cancellationToken)) {
        _aiSubtitleCancellationToken = null;
      }
      if (progressDialogFuture != null && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await progressDialogFuture;
      }
      dialogProgress.dispose();
      if (mounted) {
        setState(() {
          _generatingAiSubtitles = false;
          _aiSubtitleProgressValue = null;
          _aiSubtitleProgressText = null;
          _aiSubtitlePreviewText = null;
        });
      }
    }
  }

  Future<List<PlayerSubtitleLine>> _ensureOfficialReferenceSubtitles() async {
    final List<PlayerSubtitleLine> existing = usableReferenceSubtitles(
      _referenceSubtitleLines,
    );
    if (existing.isNotEmpty) {
      return existing;
    }
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    // Prefer a real BV/av watch URL — never pass bilibili-season-* ids or raw
    // short links into fetchOfficialSubtitleTracks (throws ArgumentError).
    final String? query =
        bilibiliSourceForEpisode(
          course: resource.course,
          episode: resource.episode,
          videoAsset: resource.videoAsset ?? _videoAsset,
        ) ??
        _bilibiliRecoverSource(resource.episode?.videoAsset ?? '') ??
        _bilibiliRecoverSource(_videoAsset ?? '') ??
        _bilibiliRecoverSource(resource.course?.description ?? '');
    if (query == null ||
        query.isEmpty ||
        (!BilibiliImport.isWatchPageUrl(query) &&
            !BilibiliImport.looksLikeBilibiliInput(query)) ||
        (BilibiliImport.isShortLink(query) &&
            BilibiliImport.extractIds(query) == null)) {
      return existing;
    }
    if (mounted) {
      setState(() {
        _aiSubtitleProgressText = '正在拉取 B 站官方字幕…';
        _aiSubtitlePreviewText = '有官方字幕则跳过 Whisper';
      });
    }
    try {
      final Map<String, String?> tracks =
          await BilibiliImportService.withCookie(
            ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader,
          ).fetchOfficialSubtitleTracks(query);
      final String? enPath = tracks['en'];
      final String? zhPath = tracks['zh'];
      final bool hasEn = enPath != null && enPath.isNotEmpty;
      final bool hasZh = zhPath != null && zhPath.isNotEmpty;
      if (!hasEn && !hasZh) {
        return existing;
      }
      final LibraryCourseData? course = resource.course;
      final LibraryEpisodeItem? episode = resource.episode;
      if (course != null && episode != null) {
        unawaited(
          ref
              .read(libraryCatalogProvider.notifier)
              .updateEpisodeLocalMedia(
                courseId: course.id,
                episodeId: episode.id,
                enSubtitlePath: hasEn ? enPath : null,
                zhSubtitlePath: hasZh ? zhPath : null,
              ),
        );
      }
      final List<PlayerSubtitleLine> englishLines = hasEn
          ? await loadSubtitleLines(enPath)
          : const <PlayerSubtitleLine>[];
      List<PlayerSubtitleLine> chineseLines = const <PlayerSubtitleLine>[];
      if (hasZh) {
        chineseLines = await loadSubtitleLines(zhPath);
      }
      final List<PlayerSubtitleLine> merged = mergeSubtitleLines(
        englishLines: englishLines,
        chineseLines: chineseLines,
      );
      final List<PlayerSubtitleLine> usable = !hasEn
          ? merged.where((line) => looksChinese(line.chinese)).toList()
          : usableReferenceSubtitles(merged);
      if (usable.isEmpty) {
        return existing;
      }
      if (mounted) {
        setState(() => _referenceSubtitleLines = usable);
      }
      return usable;
    } catch (_) {
      // Official pull is best-effort — never abort AI / ASR for short-link noise.
      return existing;
    }
  }

  Future<void> _handleUserRegenerateSubtitles() async {
    if (_isEnglishSubtitleGenerationBusy()) {
      _showMessage(_englishGenerationBusyMessage());
      _ensureEnglishGenerationProgressVisible();
      return;
    }
    final bool hasManual = await episodeHasManualSubtitleEdits(
      episodeId: widget.episodeId,
      englishLocks: _manualEnglishByStartMs,
      chineseLocks: _manualChineseByStartMs,
    );
    if (!mounted) {
      return;
    }
    if (hasManual) {
      final bool confirmed = await confirmManualSubtitleDestructiveAction(
        context,
        action: ManualSubtitleDestructiveAction.overwrite,
      );
      if (!confirmed || !mounted) {
        return;
      }
      _manualEnglishByStartMs.clear();
      _manualChineseByStartMs.clear();
    }
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    // Explicit「重新识别」on hardsub/双语课 still uses speech; otherwise OCR path.
    if (SubtitleSourcePolicy.isHardsubHint(
      episode: resource.episode,
      course: resource.course,
      sourceUrl: resource.episode?.sourceUrl,
      videoAsset: resource.videoAsset ?? _videoAsset,
      title: resource.episode?.title,
    )) {
      await _forceHardsubSpeechRegenerate(resource);
      return;
    }
    await _restartEnglishFillFromChineseAndOcr();
  }

  Future<void> _forceHardsubSpeechRegenerate(
    PlayerCourseLookupResult resource,
  ) async {
    if (!mounted) {
      return;
    }
    final String? sourceKey = _episodeSourceKey(resource);
    await deletePersistedBilingualSubtitleFiles(episodeId: widget.episodeId);
    await clearHardsubChineseTranslationMarker(episodeId: widget.episodeId);
    if ((sourceKey ?? '').isNotEmpty) {
      try {
        await BilibiliImportService.withCookie(
          ref.read(learningSettingsProvider).resolvedBilibiliCookieHeader,
        ).clearOfficialSubtitleFiles(sourceKey);
      } catch (_) {}
    }
    final String? videoPath = _videoAsset ?? resource.videoAsset;
    if (isUsableLocalVideoPath(videoPath)) {
      try {
        await const AsrSubtitleCache().delete(
          episodeId: widget.episodeId,
          videoPath: videoPath!,
        );
      } catch (_) {}
    }
    if (!mounted) {
      return;
    }
    setState(() {
      state.loadLines(const <PlayerSubtitleLine>[]);
      _usingAiSubtitles = false;
      _usingAsrSentences = false;
      _asrFragmentsBySentenceStartMs = const <int, List<PlayerSubtitleLine>>{};
      _referenceSubtitleLines = const <PlayerSubtitleLine>[];
      _hasOfficialEnglish = false;
      _bilingualPhase = BilingualPipelinePhase.asrProofreading;
      _bilingualPipelineLabel = '正在用语音重新识别英文字幕…';
      _bilingualShowAiComplete = false;
    });
    _showMessage('硬字幕课正在用语音重新识别，完成后会自动翻译中文');
    // One owner: import queue Whisper EN → EN→ZH (persists sentences + marker).
    unawaited(
      enqueueSubtitleCompletionForEpisode(
        episodeId: widget.episodeId,
        videoPath: videoPath,
        zhSubtitlePath: null,
        enSubtitlePath: null,
        sourceUrl: resource.episode?.sourceUrl,
        course: resource.course,
        episode: resource.episode,
        force: true,
        forceSpokenLanguage: SpokenLanguage.english,
      ),
    );
    SubtitleCompletionScheduler.instance.kick(delay: Duration.zero);
  }

  Future<void> _restartEnglishFillFromChineseAndOcr() async {
    if (!mounted) {
      return;
    }
    if (_isEnglishSubtitleGenerationBusy()) {
      _showMessage(_englishGenerationBusyMessage());
      _ensureEnglishGenerationProgressVisible();
      return;
    }
    setState(() {
      _englishFillInFlight = true;
      _bilingualPhase = BilingualPipelinePhase.asrProofreading;
      _bilingualPipelineLabel = '正在生成英文字幕…';
      _bilingualPipelineProgress = 0.12;
      _bilingualShowAiComplete = false;
      _aiSubtitleErrorText = null;
    });
    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    try {
      await enqueueSubtitleCompletionForEpisode(
        episodeId: widget.episodeId,
        videoPath: _videoAsset ?? resource.videoAsset,
        zhSubtitlePath: resource.chineseSubtitleAsset,
        enSubtitlePath: resource.englishSubtitleAsset,
        sourceUrl: resource.episode?.sourceUrl,
        course: resource.course,
        episode: resource.episode,
        chip: SubtitleFillChip.english,
        bilibiliCookieHeader: ref
            .read(learningSettingsProvider)
            .resolvedBilibiliCookieHeader,
      );
      if (!mounted) return;
      await ref.read(subtitleCompletionStatusProvider.notifier).refresh();
    } catch (_) {
      if (!mounted) return;
    }
    if (!mounted) return;
    final job = ref
        .read(subtitleCompletionStatusProvider)
        .forEpisode(widget.episodeId);
    if (job?.isActive != true &&
        CloudSubtitleJobTracker.instance.forEpisode(widget.episodeId) == null) {
      setState(() {
        _englishFillInFlight = false;
        _bilingualPhase = BilingualPipelinePhase.idle;
        _bilingualPipelineProgress = null;
        _bilingualPipelineLabel = job?.isFailed == true
            ? job?.displayLabel
            : null;
      });
      if (job?.status != SubtitleCompletionStatus.done) {
        _showMessage('英文字幕任务未启动，请稍后重试');
      }
      return;
    }
    _ensureEnglishGenerationProgressVisible();
    _showMessage('正在生成英文字幕，完成后会自动刷新（无需重复点击）');
    SubtitleCompletionScheduler.instance.kick(delay: Duration.zero);
  }

  Future<void> _handleRegenerateAiSubtitles() async {
    final bool hasManual = await episodeHasManualSubtitleEdits(
      episodeId: widget.episodeId,
      englishLocks: _manualEnglishByStartMs,
      chineseLocks: _manualChineseByStartMs,
    );
    if (!mounted) {
      return;
    }
    final bool confirmed;
    if (hasManual) {
      confirmed = await confirmManualSubtitleDestructiveAction(
        context,
        action: ManualSubtitleDestructiveAction.overwrite,
      );
    } else {
      confirmed =
          await showDialog<bool>(
            context: context,
            builder: (BuildContext context) => AlertDialog(
              title: const Text('重新生成 AI 字幕？'),
              content: const Text(
                '有官方英文字幕时仍优先使用官方字幕；没有才会调用 Whisper/云端识别。生成失败时会保留当前字幕。',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('重新生成'),
                ),
              ],
            ),
          ) ??
          false;
    }
    if (!confirmed || !mounted) return;
    if (hasManual) {
      _manualEnglishByStartMs.clear();
      _manualChineseByStartMs.clear();
      await clearManualSubtitleLocks(episodeId: widget.episodeId);
    }
    if (!mounted) return;
    _showMessage('正在重新生成 AI 字幕，当前字幕会保留到生成成功。');
    await _handleGenerateAiSubtitles(forceRegenerate: true);
  }

  Future<void> _handleResetEpisodeSubtitles(SubtitleResetSide side) async {
    if (!mounted) {
      return;
    }
    // Generation already running — do not show「清空英文 / 重新 ASR」confirm.
    if ((side == SubtitleResetSide.english || side == SubtitleResetSide.both) &&
        _isEnglishSubtitleGenerationBusy()) {
      _showMessage(_englishGenerationBusyMessage());
      _ensureEnglishGenerationProgressVisible();
      return;
    }

    final bool hasEnglish = state.lines.any(
      (PlayerSubtitleLine line) => looksEnglish(line.english),
    );
    final bool hasChinese = state.lines.any(
      (PlayerSubtitleLine line) => looksChinese(line.chinese),
    );
    final bool alreadyHas = switch (side) {
      SubtitleResetSide.english => hasEnglish,
      SubtitleResetSide.chinese => hasChinese,
      SubtitleResetSide.both => hasEnglish || hasChinese,
    };
    if (alreadyHas) {
      final bool proceed = await confirmRerecognizeExistingSubtitles(
        context,
        side: side,
      );
      if (!proceed || !mounted) {
        return;
      }
    }

    final bool hasManual = await episodeHasManualSubtitleEdits(
      episodeId: widget.episodeId,
      englishLocks: _manualEnglishByStartMs,
      chineseLocks: _manualChineseByStartMs,
    );
    if (!mounted) {
      return;
    }
    if (hasManual) {
      final bool confirmed = await confirmManualSubtitleDestructiveAction(
        context,
        action: ManualSubtitleDestructiveAction.delete,
      );
      if (!confirmed || !mounted) {
        return;
      }
    }

    if (widget.episodeId.startsWith('oral_core_9000-') &&
        side != SubtitleResetSide.chinese) {
      await _handleGenerateAiSubtitles(forceRegenerate: true, speechOnly: true);
      return;
    }

    final PlayerCourseLookupResult resource = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final LibraryCourseData? course = resource.course;
    final LibraryEpisodeItem? episode = resource.episode;
    if (course == null || episode == null) {
      if (side == SubtitleResetSide.chinese) {
        _showMessage('当前无法单独重译中文，请先重新识别英文字幕。');
      } else {
        await _handleGenerateAiSubtitles(
          forceRegenerate: true,
          speechOnly: true,
        );
      }
      return;
    }
    _manualEnglishByStartMs.clear();
    _manualChineseByStartMs.clear();
    final String cookie = ref
        .read(learningSettingsProvider)
        .resolvedBilibiliCookieHeader;
    final LibraryCatalogNotifier catalog = ref.read(
      libraryCatalogProvider.notifier,
    );
    try {
      switch (side) {
        case SubtitleResetSide.chinese:
          final bool hasEnglish = state.lines.any(
            (PlayerSubtitleLine line) => looksEnglish(line.english),
          );
          if (!hasEnglish) {
            _showMessage('当前没有英文字幕，无法重译中文。请先重新识别英文字幕（语音 ASR）。');
            return;
          }
          await resetEpisodeChineseSubtitles(
            catalog: catalog,
            course: course,
            episode: episode,
            bilibiliCookieHeader: cookie,
            fallbackEnglishLines: state.lines,
          );
          if (!mounted) {
            return;
          }
          setState(() {
            state.replaceLines(
              state.lines
                  .map(
                    (PlayerSubtitleLine line) => PlayerSubtitleLine(
                      startTime: line.startTime,
                      english: line.english,
                      chinese: '',
                      startMs: line.startMs,
                      endMs: line.endMs,
                      words: line.words,
                    ),
                  )
                  .toList(growable: false),
            );
            _bilingualPhase = BilingualPipelinePhase.asrProofreading;
            _bilingualPipelineLabel = '正在用英文重译中文字幕…';
            _bilingualPipelineProgress = 0.08;
            _bilingualShowAiComplete = false;
          });
          ref
              .read(subtitleCompletionStatusProvider.notifier)
              .reportProgress(
                episode.id,
                '正在用英文重译中文字幕…',
                needEnglish: false,
                needChinese: true,
                status: SubtitleCompletionStatus.running,
              );
          _showMessage('已清空中文，正在用英文字幕重新翻译');
          break;
        case SubtitleResetSide.english:
          final bool submitted = await resetEpisodeEnglishSubtitles(
            catalog: catalog,
            course: course,
            episode: episode,
            bilibiliCookieHeader: cookie,
            fallbackChineseLines: state.lines,
          );
          if (!mounted) {
            return;
          }
          if (!submitted) {
            _showMessage('英文字幕任务未启动，请确认本集已下载后重试');
            return;
          }
          setState(() {
            state.replaceLines(
              state.lines
                  .map(
                    (PlayerSubtitleLine line) => PlayerSubtitleLine(
                      startTime: line.startTime,
                      english: '',
                      chinese: line.chinese,
                      startMs: line.startMs,
                      endMs: line.endMs,
                    ),
                  )
                  .toList(growable: false),
            );
            _usingAiSubtitles = false;
            _usingAsrSentences = false;
            _bilingualPhase = BilingualPipelinePhase.asrProofreading;
            _bilingualPipelineLabel = '正在用语音重新识别英文字幕…';
            _bilingualPipelineProgress = 0.08;
            _bilingualShowAiComplete = false;
          });
          ref
              .read(subtitleCompletionStatusProvider.notifier)
              .reportProgress(
                episode.id,
                '正在用语音重新识别英文字幕…',
                needEnglish: true,
                needChinese: false,
                status: SubtitleCompletionStatus.running,
              );
          _showMessage('已清空英文，正在语音 ASR（不会用中文翻译英文）');
          break;
        case SubtitleResetSide.both:
          await resetEpisodeSubtitles(
            catalog: catalog,
            course: course,
            episode: episode,
            bilibiliCookieHeader: cookie,
            requeueFill: true,
          );
          if (!mounted) {
            return;
          }
          setState(() {
            state.replaceLines(const <PlayerSubtitleLine>[]);
            _referenceSubtitleLines = const <PlayerSubtitleLine>[];
            _usingAiSubtitles = false;
            _usingAsrSentences = false;
            _asrFragmentsBySentenceStartMs =
                const <int, List<PlayerSubtitleLine>>{};
            _bilingualPhase = BilingualPipelinePhase.asrProofreading;
            _bilingualPipelineLabel = '正在重新识别：先 ASR 英文，再翻译中文…';
            _bilingualPipelineProgress = 0.08;
            _bilingualShowAiComplete = false;
          });
          ref
              .read(subtitleCompletionStatusProvider.notifier)
              .reportProgress(
                episode.id,
                '正在重新识别：先 ASR 英文，再翻译中文…',
                needEnglish: true,
                needChinese: true,
                status: SubtitleCompletionStatus.running,
              );
          _showMessage('本集字幕已清空，正在后台：ASR 英文 → 翻译中文');
          break;
      }
      SubtitleCompletionScheduler.instance.kick(delay: Duration.zero);
    } catch (e) {
      if (!mounted) {
        return;
      }
      _showMessage('重新识别失败：$e');
    }
  }

  Future<void> _handleRegenerateAiLine(int index) async {
    if (_generatingAiSubtitles || index < 0 || index >= state.lines.length) {
      _showMessage('AI 字幕正在处理中，请稍后再试');
      return;
    }
    final String? videoPath = _videoAsset;
    if (videoPath == null || videoPath.isEmpty) {
      _showMessage('当前视频不可用');
      return;
    }
    final int startMs = state.lines[index].startMs;
    final bool lineManual = lineHasManualSubtitleEdit(
      startMs: startMs,
      englishLocks: _manualEnglishByStartMs,
      chineseLocks: _manualChineseByStartMs,
    );
    if (lineManual) {
      final bool confirmed = await confirmManualSubtitleDestructiveAction(
        context,
        action: ManualSubtitleDestructiveAction.overwrite,
        forSingleLine: true,
      );
      if (!confirmed || !mounted) {
        return;
      }
      _manualEnglishByStartMs.remove(startMs);
      _manualChineseByStartMs.remove(startMs);
      await saveManualEnglishLocks(
        episodeId: widget.episodeId,
        locks: _manualEnglishByStartMs,
      );
      await saveManualChineseLocks(
        episodeId: widget.episodeId,
        locks: _manualChineseByStartMs,
      );
      if (!mounted) {
        return;
      }
    }
    _showMessage('正在重新生成当前句，失败时会保留原句。');
    try {
      final String asrVideoPath = await _resolveAsrVideoPath(videoPath);
      final AsrSubtitleJobRunner runner = AsrSubtitleJobRunner();
      final LearningSettingsState settings = ref.read(learningSettingsProvider);
      final String referenceSignature = subtitleReferenceSignature(
        _referenceSubtitleLines,
      );
      final AsrRegeneratedLineResult result = await runner.regenerateLine(
        episodeId: widget.episodeId,
        videoPath: asrVideoPath,
        settings: settings,
        currentLines: List<PlayerSubtitleLine>.of(state.lines),
        lineIndex: index,
        referenceSignature: referenceSignature.isEmpty
            ? null
            : referenceSignature,
      );
      if (!mounted || index >= state.lines.length) return;
      setState(() {
        state.lines[index] = result.line;
        state.generatedWordDefinitions = parseSubtitleGlossary(result.raw);
      });
      _syncTranscriptReader();
      _showMessage('当前句已重新生成并保存');
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _handleDeleteAiSubtitles() async {
    final String? videoPath = _videoAsset;
    if (videoPath == null || videoPath.isEmpty) {
      return;
    }
    if (!mounted) {
      return;
    }
    await _loadEpisodeResources();
    _showMessage('已切回原始字幕');
  }

  void _handleVolumeChanged(double nextVolume) {
    final double safeVolume = nextVolume.clamp(0.0, 1.0);
    setState(() {
      _volumeLevel = safeVolume;
      _isMuted = safeVolume <= 0.001;
    });
    if (_videoPlayer != null) {
      unawaited(_videoPlayer!.setVolume(safeVolume * 100));
    }
  }

  void _handleBookmarkLine(int index, PlayerCourseLookupResult courseContext) {
    final PlayerSubtitleLine line = state.lines[index];
    final String lineKey = '${line.startMs}-${line.endMs}';
    if (ref
        .read(wordBookProvider.notifier)
        .containsFavoriteSentence(
          english: line.english,
          lineKey: lineKey,
          episodeId: widget.episodeId,
        )) {
      _showMessage('该句子已在句子库中');
      return;
    }
    // Sentence favorite → 句子库 (VocabCardKind.pattern). Never paint every word.
    final bool added = _favoriteLexemeToWordCard(
      line.english,
      line: line,
      courseContext: courseContext,
      definitionCn: line.chinese.trim().isEmpty ? null : line.chinese.trim(),
      cardKind: VocabCardKind.pattern,
    );
    if (added) {
      ref.read(learningActivityProvider.notifier).recordSentenceSaved();
    }
    _showMessage(added ? '已加入知识卡，进入复习队列' : '未能收藏该句子');
  }

  void _handleCollectWord(
    String word,
    PlayerCourseLookupResult courseContext, [
    String? contextTime,
  ]) {
    final PlayerSubtitleLine line = contextTime == null
        ? state.activeLine
        : state.lines.firstWhere(
            (PlayerSubtitleLine item) => item.startTime == contextTime,
            orElse: () => state.activeLine,
          );
    // Primary: collect the lexeme onto 词卡 with AI enrichment.
    final bool isPhrase = normalizeLexeme(word).contains(' ');
    final bool addedCard = _favoriteLexemeToWordCard(
      word,
      line: line,
      courseContext: courseContext,
      cardKind: isPhrase ? VocabCardKind.phrase : null,
    );
    if (addedCard) {
      if (isPhrase) {
        ref.read(learningActivityProvider.notifier).recordPhraseSaved();
      } else {
        ref.read(learningActivityProvider.notifier).recordWordSaved();
      }
      _showMessage('已收藏「${normalizeLexeme(word)}」到单词本');
      return;
    }
    // Fallback: keep whole-line phrase book for non-lexeme selections.
    final LibraryCourseData? course = courseContext.course;
    final LibraryEpisodeItem? episode = courseContext.episode;
    final bool added = ref
        .read(phraseBookProvider.notifier)
        .addPhraseIfMissing(
          english: line.english,
          chinese: '${line.chinese} (生词: $word)',
          course: course?.title ?? '课程',
          episode: '第 ${episode?.numberStr ?? '01'} 集',
          time: line.startTime,
          courseId: course?.id,
          episodeId: episode?.id,
          endTime: _formatTimestamp(line.endMs),
        );
    if (added) {
      ref.read(learningActivityProvider.notifier).recordSentenceSaved();
    }
    _showMessage(added ? '成功收藏例句到短语库！' : '该例句已经在您的短语库中！');
  }

  void _handleFavoriteWord(String word, [String? definitionCn]) {
    if (!state.hasLines) return;
    final PlayerSubtitleLine line = state.activeLine;
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    final String lexeme = normalizeLexeme(word);
    final bool isPhrase = lexeme.contains(' ');
    final bool added = _favoriteLexemeToWordCard(
      lexeme,
      line: line,
      courseContext: courseContext,
      definitionCn: definitionCn,
      cardKind: isPhrase ? VocabCardKind.phrase : null,
    );
    if (added) {
      if (isPhrase) {
        ref.read(learningActivityProvider.notifier).recordPhraseSaved();
      } else {
        ref.read(learningActivityProvider.notifier).recordWordSaved();
      }
    }
    _showMessage(
      added ? '已收藏到单词本「$lexeme」，正在生成 AI 解析 / 助记 / 例句…' : '未能收藏，请选择英文单词、词组或短句型。',
    );
  }

  bool _favoriteLexemeToWordCard(
    String raw, {
    required PlayerSubtitleLine line,
    required PlayerCourseLookupResult courseContext,
    String? definitionCn,
    VocabCardKind? cardKind,
  }) {
    final LibraryEpisodeItem? episode = courseContext.episode;
    final String lexeme = normalizeLexeme(raw);
    final String? fromCard = definitionCn?.trim();
    final bool added = ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: lexeme,
          cardKind: cardKind,
          episodeId: widget.episodeId,
          videoFileName: episode?.videoAsset
              ?.replaceAll(r'\', '/')
              .split('/')
              .last,
          course: courseContext.course?.title ?? '课程',
          episode: '第 ${episode?.numberStr ?? '01'} 集',
          time: line.startTime,
          lineKey: '${line.startMs}-${line.endMs}',
          sentence: line.english,
          chinese: line.chinese,
          generatedDefinition: (fromCard != null && fromCard.isNotEmpty)
              ? fromCard
              : (state.generatedWordDefinitions[normalizeWord(lexeme)] ??
                    state.generatedWordDefinitions[lexeme]),
        );
    if (added) {
      unawaited(
        ref
            .read(vocabCardEnrichmentServiceProvider)
            .enrichFavorite(
              rawWord: lexeme,
              contextSentence: line.english,
              contextChinese: line.chinese,
            ),
      );
    }
    return added;
  }

  LearningActivityNotifier? _learningActivity;

  void _recordPlayDuration({required int durationMs}) {
    if (durationMs <= 0) {
      return;
    }
    // Progress ticks can land while the route is deactivating; `ref` is
    // unusable then, so read the global notifier once and reuse it.
    final LearningActivityNotifier? activity =
        _learningActivity ??
            (mounted
                ? (_learningActivity =
                    ref.read(learningActivityProvider.notifier))
                : null);
    activity?.recordPlayDuration(duration: Duration(milliseconds: durationMs));
  }

  void _recordCurrentSentenceStudy() {
    if (!state.hasLines) {
      return;
    }
    final PlayerSubtitleLine line = state.activeLine;
    final String sentenceKey = _makeSentenceKey(line);
    ref
        .read(learningActivityProvider.notifier)
        .recordSentenceStudy(sentenceKey: sentenceKey);
    _intensiveLineStarts.add(line.startMs);
    final int total = state.lines.length;
    if (total > 0) {
      final double coverage = _intensiveLineStarts.length / total;
      unawaited(
        ref
            .read(episodeStudyProgressProvider.notifier)
            .setIntensiveCoverage(
              widget.episodeId,
              coverage,
              requireOutput: widget.dramaPlan,
            ),
      );
      if (coverage >= 0.05) {
        _studyPlanDone.add(StudyPlanStep.intensive);
      }
    }
  }

  Future<void> _markEpisodeWatched() {
    _didMarkWatched = true;
    _studyPlanDone.add(StudyPlanStep.watch);
    unawaited(
      reportMeaningfulListen(
        ref,
        materialId: widget.episodeId,
        completionRatio: 0.75,
      ),
    );
    return ref
        .read(episodeStudyProgressProvider.notifier)
        .markWatched(widget.episodeId, requireOutput: widget.dramaPlan);
  }

  Future<void> _markEpisodeOutputPassed() {
    _studyPlanDone
      ..add(StudyPlanStep.intensive)
      ..add(StudyPlanStep.output);
    return ref
        .read(episodeStudyProgressProvider.notifier)
        .markOutputPassed(widget.episodeId, requireOutput: widget.dramaPlan);
  }

  Future<void> _syncEpisodeDueClips() {
    final int due = countDueClips(
      memoryItems: ref.read(memoryItemStoreProvider),
      records: ref.read(dailyReviewProvider).records,
      now: DateTime.now(),
      episodeId: widget.episodeId,
    );
    return ref
        .read(episodeStudyProgressProvider.notifier)
        .setDueClipCount(
          widget.episodeId,
          due,
          requireOutput: widget.dramaPlan,
        );
  }

  Future<void> _startEpisodeOutputTest() async {
    if (!await _allowVideoMemberFeature()) return;
    if (!state.hasLines) return;
    await _markEpisodeWatched();
    final List<PlayerSubtitleLine> lines = state.lines;
    final int sample = lines.length <= 8 ? lines.length : 8;
    final List<int> indexes = <int>[];
    if (sample == lines.length) {
      for (int i = 0; i < lines.length; i++) {
        indexes.add(i);
      }
    } else {
      for (int i = 0; i < sample; i++) {
        indexes.add(((i * (lines.length - 1)) / (sample - 1)).round());
      }
    }
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    final LibraryCourseData? course = courseContext.course;
    final LibraryEpisodeItem? episode = courseContext.episode;
    for (final int index in indexes) {
      final PlayerSubtitleLine line = lines[index];
      final DictationQueueItem item = DictationQueueItem(
        id: DictationQueueItem.buildId(
          episodeId: widget.episodeId,
          startMs: line.startMs,
          endMs: line.endMs,
          english: line.english,
        ),
        english: line.english,
        chinese: line.chinese,
        startMs: line.startMs,
        endMs: line.endMs,
        startTime: line.startTime,
        episodeId: widget.episodeId,
        courseTitle: course?.title,
        episodeTitle: episode == null ? '本集' : '第 ${episode.numberStr} 集',
        difficult: false,
        addedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await ref.read(dictationQueueProvider.notifier).addOrUpdate(item);
    }
    if (!mounted) return;
    setState(() {
      _studyPlanStep = StudyPlanStep.output;
      _studyPlanDone.add(StudyPlanStep.intensive);
      _studyTab = StudyModeTab.dictation;
      _hardsubMosaicEnabled = true;
      _dictationQueueMode = true;
      _dictationQueueIndex = 0;
    });
    _showMessage('本集测试：已抽取 $sample 句听写，未达线自动进 FSRS');
  }

  void _recordCurrentLineWords() {
    if (!state.hasLines) return;
    final PlayerCourseLookupResult context = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final LibraryEpisodeItem? episode = context.episode;
    final PlayerSubtitleLine line = state.activeLine;
    ref
        .read(wordBookProvider.notifier)
        .recordLine(
          english: line.english,
          episodeId: widget.episodeId,
          videoFileName: episode?.videoAsset
              ?.replaceAll(r'\', '/')
              .split('/')
              .last,
          course: context.course?.title ?? '课程',
          episode: '第 ${episode?.numberStr ?? '01'} 集',
          time: line.startTime,
          lineKey: '${line.startMs}-${line.endMs}',
          chinese: line.chinese,
          generatedDefinitions: state.generatedWordDefinitions,
        );
  }

  void _trackPlayProgress(Duration position) {
    final int diff =
        position.inMilliseconds - _lastTrackedVideoPosition.inMilliseconds;
    _lastTrackedVideoPosition = position;
    final int elapsedMs = _playTickClock.elapsedMilliseconds;
    _playTickClock
      ..reset()
      ..start();
    // Position jumps can come from a seek or a remote resume.
    if (elapsedMs <= 1500 &&
        diff > 0 &&
        diff <= 3000 &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _recordPlayDuration(durationMs: elapsedMs);
    }
    if (!_didMarkWatched && position.inSeconds >= 20) {
      unawaited(_markEpisodeWatched());
    }
    final DateTime now = DateTime.now();
    if (_lastProgressCloudPushAt != null &&
        now.difference(_lastProgressCloudPushAt!) <
            const Duration(seconds: 8)) {
      return;
    }
    _lastProgressCloudPushAt = now;
    final PlayerCourseLookupResult lookup = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final String? courseId = lookup.course?.id;
    if (courseId == null) {
      return;
    }
    unawaited(
      ref
          .read(progressSyncServiceProvider)
          .pushThrottled(
            courseId: courseId,
            lessonId: widget.episodeId,
            positionSec: position.inMilliseconds / 1000.0,
            minInterval: const Duration(seconds: 8),
          ),
    );
  }

  Duration _currentVideoPosition() {
    if (state.hasLines) {
      return Duration(milliseconds: state.lines[state.activeLineIndex].startMs);
    }
    return _videoPosition;
  }

  String _makeSentenceKey(PlayerSubtitleLine line) {
    return '${widget.episodeId}-${line.startMs}-${line.endMs}-${line.english}';
  }

  Future<void> _handlePlayFullTranscript() async {
    if (!state.hasLines || _videoPlayer == null || !_videoReady) {
      throw StateError('Original video playback is unavailable');
    }
    setState(() {
      if (state.isLooping) state.toggleLoop();
      state
        ..selectLine(0)
        ..isPlaying = true;
    });
    _syncTranscriptReader();
    _seekToActiveLine();
    _lastTrackedVideoPosition = _currentVideoPosition();
    _applyPlaybackMode();
  }

  void _handleLoopFromLine(int index) {
    late bool enabled;
    setState(() {
      enabled = state.toggleLineLoopAt(index);
    });
    _syncTranscriptReader();
    if (enabled) {
      _seekToActiveLine();
    }
    _applyPlaybackMode();
    _showMessage(enabled ? '已开启单句循环' : '已关闭单句循环');
  }

  Future<bool> _allowVideoMemberFeature() {
    return ensureMemberModule(
      ref,
      context,
      moduleCode: 'video',
      kind: PremiumGateKind.videoFeature,
    );
  }

  Future<void> _toggleEarPolish() async {
    final bool turningOn = !_earPolishOn;
    if (turningOn && !await _allowVideoMemberFeature()) return;
    if (!mounted) return;

    if (!turningOn) {
      setState(() => _earPolishOn = false);
      await ref.read(earGrindProvider.notifier).stopAndClose();
      _showMessage('磨耳朵已关闭');
      return;
    }

    final String? asset = _videoAsset?.trim();
    if (asset == null || asset.isEmpty) {
      _showMessage('请先等待视频加载完成');
      return;
    }

    await EarGrindForeground.requestPermissions();
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    final String courseTitle = (courseContext.course?.title ?? '').trim();
    final String epTitle = (courseContext.episode?.title ?? '').trim();
    final String displayTitle = epTitle.isNotEmpty
        ? (courseTitle.isNotEmpty ? '$courseTitle · $epTitle' : epTitle)
        : (courseTitle.isNotEmpty ? courseTitle : '本集');

    final ear = ref.read(earGrindProvider.notifier);
    final session = EarGrindSession(
      title: displayTitle,
      mediaPath: asset,
      isVideo: true,
    );
    _earController = ear;
    _earSession = session;
    await ear.open(session);
    if (!mounted) {
      await ear.closeIfCurrent(session);
      return;
    }
    if (!identical(ref.read(earGrindProvider).session, session)) return;
    await ear.setSpeed(0.9);
    if (!mounted || !identical(ref.read(earGrindProvider).session, session)) return;
    await ear.setAudioOnly(true);
    try {
      await _videoPlayer?.pause();
    } catch (_) {}

    if (!mounted) return;
    setState(() => _earPolishOn = true);
    _showMessage('磨耳朵已开启 · 锁屏可继续听');
    context.push('/ear-grind/play');
  }

  Future<void> _toggleDictationPractice() async {
    if (!_dictationPracticeOn && !await _allowVideoMemberFeature()) return;
    if (!mounted) return;
    setState(() {
      _dictationPracticeOn = !_dictationPracticeOn;
      if (_dictationPracticeOn) {
        _studyTab = StudyModeTab.dictation;
      } else if (_studyTab == StudyModeTab.dictation) {
        _studyTab = StudyModeTab.subtitles;
      }
    });
    _showMessage(_dictationPracticeOn ? '听写练习已开启' : '听写练习已关闭');
  }

  Future<void> _enterDictationPractice() async {
    if (!await _allowVideoMemberFeature() || !mounted) return;
    setState(() {
      _dictationPracticeOn = true;
      _studyTab = StudyModeTab.dictation;
      _hardsubMosaicEnabled = true;
      _studyPlanStep = StudyPlanStep.output;
      _studyPlanDone.add(StudyPlanStep.intensive);
    });
  }

  Future<void> _openShangMethod() async {
    if (!await _allowVideoMemberFeature() || !mounted) return;
    final String? action = await showShangWenjieMethodSheet(context);
    if (!mounted || action == null) return;
    if (action == 'blind') {
      _handleSetSubtitleMode(SubtitleDisplayMode.blind);
      _showMessage('尚雯婕学习法：先盲听这一集');
      return;
    }
    if (action == 'dictation') {
      await _enterDictationPractice();
    }
  }

  void _handleDictationLine(int index) {
    unawaited(() async {
      if (!await _allowVideoMemberFeature() || !mounted) return;
      setState(() {
        state.selectLine(index);
        _studyTab = StudyModeTab.dictation;
        _hardsubMosaicEnabled = true;
        _dictationPracticeOn = true;
      });
      _seekToActiveLine();
      final PlayerCourseLookupResult courseContext =
          resolvePlayerCourseForEpisode(
            courses: ref.read(libraryCatalogProvider),
            episodeId: widget.episodeId,
          );
      unawaited(_handleAddDictationQueue(courseContext, difficult: false));
    }());
  }

  void _handlePracticeLine(int index) {
    setState(() {
      state.selectLine(index);
      _studyTab = StudyModeTab.practice;
      state.isPlaying = false;
    });
    _applyPlaybackMode();
    _seekToActiveLine();
    _showMessage('已进入本句练习');
  }

  void _handleAiExplain(int index) {
    if (index < 0 || index >= state.lines.length) {
      return;
    }
    final PlayerSubtitleLine line = state.lines[index];
    setState(() {
      state.selectLine(index);
    });
    unawaited(() async {
      if (ref.read(companionBallProvider).mode.shouldProactiveTeach) {
        await _openBanxueTeach(line, force: true);
        return;
      }
      await _openCompanionAsk(line);
    }());
  }

  /// Attach lexicon / word-book marks onto in-memory cue models (no SRT sidecar).
  void _retagSubtitleMarks(SubtitleChunkHighlighter highlighter) {
    if (!mounted || !state.hasLines) {
      return;
    }
    final Set<String> saved = SubtitleVocabularyHighlight.savedWordsFromBook(
      ref.read(wordBookProvider),
    );
    final ShadowingSegmentationLevel level = _shadowingSegmentationLevel();
    final List<PlayerSubtitleLine> tagged =
        SubtitleChunkHighlighter.attachMarksToLines<PlayerSubtitleLine>(
          lines: state.lines,
          englishOf: (PlayerSubtitleLine line) => line.english,
          copyWithMarks:
              (PlayerSubtitleLine line, List<SubtitleLineMark> marks) =>
                  line.copyWith(marks: marks),
          highlighter: highlighter,
          savedVocabularyWords: saved,
          maxVocabHighlights: level.maxVocabHighlights,
        );
    setState(() {
      state.lines = tagged;
    });
  }

  void _prefetchNextNetdiskEpisode() {
    final PlayerCourseLookupResult res = resolvePlayerCourseForEpisode(
      courses: ref.read(libraryCatalogProvider),
      episodeId: widget.episodeId,
    );
    final LibraryCourseData? course = res.course;
    final LibraryEpisodeItem? episode = res.episode;
    if (course == null ||
        episode == null ||
        !isNetdiskCourse(course) ||
        course.episodes.length < 2) {
      return;
    }
    final int index = course.episodes.indexWhere(
      (LibraryEpisodeItem e) => e.id == episode.id,
    );
    if (index < 0 || index + 1 >= course.episodes.length) {
      return;
    }
    final LibraryEpisodeItem next = course.episodes[index + 1];
    final String? playUrl = next.videoAsset?.trim().isNotEmpty == true
        ? next.videoAsset
        : next.sourceUrl;
    if (isUsableLocalVideoPath(playUrl)) {
      return;
    }
    prefetchNetdiskPlayUrl(playUrl);
  }

  Future<void> _handleOpenFullscreen(List<LibraryEpisodeItem> episodes) async {
    if (_isFullscreenOpen) return;
    final bool highlightWords = ref
        .read(learningSettingsProvider)
        .highlightWords;
    final String subtitleWordHighlightStyle = ref
        .read(learningSettingsProvider)
        .subtitleWordHighlightStyle;
    final double subtitleWordHighlightBorderWidth = ref
        .read(learningSettingsProvider)
        .subtitleWordHighlightBorderWidth;
    final Set<String> savedVocabularyWords =
        SubtitleVocabularyHighlight.savedWordsFromBook(
          ref.read(wordBookProvider),
        );
    final Set<String> learnedVocabularyWords = ref.read(
      learnedVocabularyProvider,
    );
    final Set<String> keyVocabularyWords = ref.read(recommendedWordsProvider);
    final SubtitleChunkHighlighter? chunkHighlighter = ref
        .read(subtitleChunkHighlighterProvider)
        .asData
        ?.value;
    final PlayerCourseLookupResult courseContext =
        resolvePlayerCourseForEpisode(
          courses: ref.read(libraryCatalogProvider),
          episodeId: widget.episodeId,
        );
    String? nextEpisodeId;
    setState(() {
      _isFullscreenOpen = true;
    });
    try {
      nextEpisodeId = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          settings: RouteSettings(name: '/video/fullscreen', arguments: this),
          builder: (BuildContext context) => ValueListenableBuilder<int>(
            valueListenable: _fullscreenVideoRevision,
            builder: (BuildContext context, int _, Widget? child) {
              return PlayerFullscreenVideoScreen(
                playerState: state,
                studyPanelBuilder: (_) => _buildFullscreenStudyPanel(
                  courseContext,
                  savedVocabularyWords,
                  learnedVocabularyWords,
                  keyVocabularyWords,
                  chunkHighlighter,
                ),
                highlightWords: highlightWords,
                subtitleLetterCase: ref
                    .read(learningSettingsProvider)
                    .subtitleLetterCase,
                subtitleWordHighlightStyle: subtitleWordHighlightStyle,
                subtitleWordHighlightBorderWidth:
                    subtitleWordHighlightBorderWidth,
                savedVocabularyWords: savedVocabularyWords,
                learnedVocabularyWords: learnedVocabularyWords,
                keyVocabularyWords: keyVocabularyWords,
            onContextGoalReached: _handleContextGoalReached,
                chunkHighlighter: chunkHighlighter,
                isMuted: _isMuted,
                volumeLevel: _volumeLevel,
                onTogglePlaying: _handleTogglePlaying,
                onPreviousLine: _handlePreviousLine,
                onReplayLine: _handleReplayLine,
                onNextLine: _handleNextLine,
                onSeekBackward: () => _handleSeekBySeconds(-10),
                onSeekForward: () => _handleSeekBySeconds(10),
                onSelectLine: _goToLine,
                onSeek: _handleSeek,
                onSpeedSelected: _handleSpeedSelected,
                onSelectSubtitleMode: _handleSetSubtitleMode,
                onSelectSubtitleLetterCase: _usingAiSubtitles
                    ? ref
                          .read(learningSettingsProvider.notifier)
                          .setSubtitleLetterCase
                    : null,
                embeddedSubtitleTracks: _embeddedSubtitleTracks,
                selectedEmbeddedSubtitleId: _selectedEmbeddedSubtitleId,
                onSelectEmbeddedSubtitle: _handleSelectEmbeddedSubtitle,
                onToggleShadowing: _handleToggleShadowing,
                onToggleLoop: _handleToggleLoop,
                onToggleMuted: _handleToggleMuted,
                onVolumeChanged: _handleVolumeChanged,
                onSubtitleLookupOpen: _stopVideo,
                onCollectWord: (String word) =>
                    _handleCollectWord(word, courseContext),
                onCollectWordAtTime: (String word, String time) =>
                    _handleCollectWord(word, courseContext, time),
                onFavoriteWord: _handleFavoriteWord,
                onBookmarkLine: (int index) =>
                    _handleBookmarkLine(index, courseContext),
                isLineBookmarked: _isLineBookmarked,
                onLoopFromLine: _handleLoopFromLine,
                onDictationLine: _handleDictationLine,
                onPracticeLine: _handlePracticeLine,
                onAiExplain: _handleAiExplain,
                onRegenerateAiLine: _usingAiSubtitles
                    ? _handleRegenerateAiLine
                    : null,
                onEditEnglishLine: _editEnglishLine,
                onEditSubtitleLine: _editSubtitleLine,
                onResegment: _resegmentSubtitleLines,
                onEditLineNote: _editLineNote,
                lineNotesByStartMs: _lineNotesByStartMs,
                fontScale: ref.read(learningSettingsProvider).fontScale,
                fontSize: ref.read(learningSettingsProvider).fontSize,
                onSelectFontSize: ref
                    .read(learningSettingsProvider.notifier)
                    .setFontSize,
                episodes: episodes,
                activeEpisodeId: widget.episodeId,
                videoSource: _videoAsset,
                onAssessTarget: _openPronunciationAssessment,
                onExit: () => Navigator.of(context).maybePop(),
                videoSurface: _buildVideoSurface(),
                videoAspectRatio: _videoAspectRatio,
                videoReady: _videoReady,
                videoLoading: _videoLoading,
                videoDuration: _videoDuration,
                videoErrorText: _videoErrorText,
                paintSubtitlesOnVideo: false,
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted &&
          (nextEpisodeId == null || nextEpisodeId == widget.episodeId)) {
        setState(() {
          _isFullscreenOpen = false;
        });
      }
    }
    if (!mounted ||
        nextEpisodeId == null ||
        nextEpisodeId == widget.episodeId) {
      return;
    }
    await _videoPlayer?.pause();
    if (!mounted) {
      return;
    }
    context.goNamed(
      SGRoute.player.name,
      pathParameters: <String, String>{'episodeId': nextEpisodeId},
      queryParameters: const <String, String>{'fullscreen': '1'},
    );
  }

  String? _localPlayableVideoPath() {
    return _catalogLocalVideoPath();
  }

  Future<void> _stopDubPlayback() async {
    _dubPlaybackActive = false;
    await _dubMixPlayer?.dispose();
    _dubMixPlayer = null;
    _dubWindowTimer?.cancel();
    _dubWindowTimer = null;
    await _dubPositionSubscription?.cancel();
    _dubPositionSubscription = null;
    try {
      await _dubOverlayPlayer?.stop();
    } catch (_) {}
    try {
      await _videoPlayer?.setVolume(_volumeLevel * 100);
    } catch (_) {}
  }

  bool _lineCoveredByDubTake(PlayerSubtitleLine line, List<DubTake> takes) {
    final String lineId = '${line.startMs}-${line.endMs}';
    for (final DubTake take in takes) {
      if (!take.fileExists) continue;
      if (take.lineId == lineId) return true;
      if (take.startMs == line.startMs && take.endMs == line.endMs) {
        return true;
      }
      // Tolerate slight cue drift between subtitle edits and saved takes.
      final int startDelta = (take.startMs - line.startMs).abs();
      final int endDelta = (take.endMs - line.endMs).abs();
      if (startDelta <= 250 && endDelta <= 250) return true;
    }
    return false;
  }

  List<PlayerSubtitleLine> _dubbableSubtitleLines() {
    return state.lines
        .where((PlayerSubtitleLine line) => line.english.trim().isNotEmpty)
        .toList(growable: false);
  }

  /// Blocks clip/full dub until every English cue **in the A–B range** has a take.
  /// Returns true when the caller should abort.
  Future<bool> _promptMissingDubTakes(
    List<DubTake> takes, {
    String actionLabel = '播放整段配音',
  }) async {
    final List<PlayerSubtitleLine> rangeLines = _dubbableLinesInRange();
    if (rangeLines.isEmpty) {
      _showMessage(
        _hasDubRange
            ? '趣配音区间 $_dubRangeLabel 内没有可配的英文字幕，请调整 A–B'
            : '当前没有可配音的英文字幕。',
      );
      return true;
    }
    final Set<int> rangeStarts =
        rangeLines.map((PlayerSubtitleLine l) => l.startMs).toSet();
    final List<int> missingIndexes = <int>[];
    for (int i = 0; i < state.lines.length; i++) {
      final PlayerSubtitleLine line = state.lines[i];
      if (line.english.trim().isEmpty) continue;
      if (!rangeStarts.contains(line.startMs)) continue;
      if (!_lineCoveredByDubTake(line, takes)) {
        missingIndexes.add(i);
      }
    }
    if (missingIndexes.isEmpty) return false;
    if (!mounted) return true;
    final int firstMissing = missingIndexes.first;
    final PlayerSubtitleLine sample = state.lines[firstMissing];
    final String preview = sample.english.trim().length > 42
        ? '${sample.english.trim().substring(0, 42)}…'
        : sample.english.trim();
    final String scope = _hasDubRange ? '区间 $_dubRangeLabel' : '整段';
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppDesignTokens.appWhite,
          title: Text(
            '还有句子未配音',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          content: Text(
            '$scope 内需要每句都有跟读录音才能分享。还差 ${missingIndexes.length} 句，'
            '下一句：\n「$preview」',
            style: TextStyle(color: AppDesignTokens.textSecondary, height: 1.4),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('稍后'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(false);
                unawaited(_adjustDubRange());
              },
              child: const Text('改 A–B'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppDesignTokens.brandGreen,
                foregroundColor: AppDesignTokens.onAccent,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('去补录'),
            ),
          ],
        );
      },
    );
    if (!mounted) return true;
    if (result == true) {
      _goToLine(firstMissing);
      _showMessage('请为当前句录音后，再$actionLabel。');
    }
    return true;
  }

  Future<void> _handleDubPlayback({
    required int startMs,
    required int endMs,
    required String userWavPath,
    bool continuous = false,
  }) async {
    final Player? player = _videoPlayer;
    if (player == null || !_videoReady) {
      _showMessage('视频尚未就绪，无法配音回放。');
      return;
    }
    await _stopDubPlayback();
    _dubOverlayPlayer ??= ref.read(pronunciationPreviewPlayerFactoryProvider)();

    final List<DubTake> takes;
    if (continuous) {
      takes = await DubSessionStore.instance.loadTakes(widget.episodeId);
    } else {
      takes = <DubTake>[
        DubTake(
          episodeId: widget.episodeId,
          lineId: '$startMs-$endMs',
          startMs: startMs,
          endMs: endMs,
          english: '',
          userWavPath: userWavPath,
          createdAt: DateTime.now(),
        ),
      ];
    }
    if (takes.isEmpty) {
      _showMessage(continuous ? '还没有配音。请先逐句跟读录音，再播放整段。' : '还没有可回放的配音。');
      return;
    }
    if (continuous &&
        await _promptMissingDubTakes(takes, actionLabel: '播放整段配音')) {
      return;
    }

    if (continuous &&
        !_hasDubRange &&
        _videoDuration.inMilliseconds <= 0) {
      _showMessage('视频时长尚未就绪，请稍后再播放整段配音。');
      return;
    }
    final int playStart =
        continuous ? (_effectiveDubStartMs ?? 0) : startMs;
    final int playEnd = continuous
        ? (_effectiveDubEndMs ?? _videoDuration.inMilliseconds)
        : endMs;
    final String? videoPath = _localPlayableVideoPath();
    if (videoPath == null) {
      _showMessage('请先下载视频，再生成环境音配音。');
      return;
    }
    _showMessage('正在分离环境音并合成配音…');
    try {
      final String? accompaniment = await _dubAccompanimentService
          .ensureAccompaniment(
            episodeId: widget.episodeId,
            videoSource: videoPath,
            accessToken: ref.read(authSessionProvider).accessToken,
          );
      if (!mounted) return;
      if (accompaniment == null) {
        _showMessage('请登录后重试人声分离。');
        return;
      }
      final DubExportResult mix = await _dubExportService.export(
        episodeId: widget.episodeId,
        videoSource: videoPath,
        takes: takes,
        rangeStartMs: playStart,
        rangeEndMs: playEnd,
        accompanimentPath: accompaniment,
      );
      if (!mounted) return;
      final Player audio = Player();
      _dubMixPlayer = audio;
      await audio.open(Media(Uri.file(mix.outputPath).toString()), play: false);
      await audio.setRate(state.playbackRate);
      await audio.setVolume(_volumeLevel * 100);
      await player.pause();
      await player.seek(Duration(milliseconds: playStart));
      _dubPlaybackActive = true;
      await player.setVolume(0);
      _dubPositionSubscription = player.stream.position.listen((
        Duration position,
      ) {
        if (!_dubPlaybackActive) return;
        final int ms = position.inMilliseconds;
        if (ms < playStart || ms >= playEnd) {
          unawaited(_stopDubPlayback());
          return;
        }
        final Duration expected = Duration(milliseconds: ms - playStart);
        if ((audio.state.position - expected).inMilliseconds.abs() > 180) {
          unawaited(audio.seek(expected));
        }
        if (audio.state.rate != state.playbackRate) {
          unawaited(audio.setRate(state.playbackRate));
        }
      });
      await audio.play();
      await player.play();
      if (mounted) setState(() => state.isPlaying = true);
      _showMessage(continuous ? '正在从头播放整段配音' : '正在播放环境音＋我的配音');
    } catch (error) {
      await _stopDubPlayback();
      _showMessage('配音合成失败，请检查分离服务或设备混音支持。');
    }
  }

  Future<void> _handleDubExportShare({required bool fullEpisode}) async {
    final String? videoPath = _localPlayableVideoPath();
    if (videoPath == null) {
      _showMessage('需要本地视频才能导出配音。');
      return;
    }
    final List<DubTake> takes = await DubSessionStore.instance.loadTakes(
      widget.episodeId,
    );
    if (takes.isEmpty) {
      _showMessage('还没有配音录音可分享。');
      return;
    }

    // 「整段」分享 = 当前趣配音 A–B（若已设），且区间内每句必须配完。
    if (fullEpisode) {
      if (!_hasDubRange && !_loopSettings.hasAbRange) {
        final bool? setRange = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) {
            return AlertDialog(
              backgroundColor: AppDesignTokens.appWhite,
              title: Text(
                '先设定趣配音区间',
                style: TextStyle(color: AppDesignTokens.textPrimary),
              ),
              content: Text(
                '分享前请用 A–B 截取要配音的片段；区间内每句都配完后才能分享。',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  height: 1.4,
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('去设 A–B'),
                ),
              ],
            );
          },
        );
        if (setRange == true && mounted) {
          await _adjustDubRange();
        }
        return;
      }
      if (!_hasDubRange && _loopSettings.hasAbRange) {
        _applyAbAsDubRange();
      }
      if (await _promptMissingDubTakes(takes, actionLabel: '分享朋友圈')) {
        return;
      }
    }

    _showMessage('正在准备配音视频…');
    final String? accompaniment;
    try {
      accompaniment = await _dubAccompanimentService.ensureAccompaniment(
        episodeId: widget.episodeId,
        videoSource: videoPath,
        accessToken: ref.read(authSessionProvider).accessToken,
      );
    } catch (_) {
      _showMessage('人声分离暂未成功，请稍后重试。');
      return;
    }
    if (!mounted) return;
    if (accompaniment == null) {
      _showMessage('请登录后重试人声分离。');
      return;
    }

    if (fullEpisode &&
        !_hasDubRange &&
        _videoDuration.inMilliseconds <= 0) {
      _showMessage('视频时长尚未就绪，请稍后再分享整段配音。');
      return;
    }
    final int? rangeStart = fullEpisode
        ? (_effectiveDubStartMs ?? 0)
        : state.activeLine.startMs;
    final int? rangeEnd = fullEpisode
        ? (_effectiveDubEndMs ?? _videoDuration.inMilliseconds)
        : state.activeLine.endMs;
    try {
      final DubExportResult exported = await _dubExportService.export(
        episodeId: widget.episodeId,
        videoSource: videoPath,
        takes: takes,
        rangeStartMs: rangeStart,
        rangeEndMs: rangeEnd,
        accompanimentPath: accompaniment,
      );
      final WechatShareOutcome share = await WechatShareHelper.shareVideoFile(
        filePath: exported.outputPath,
        title: fullEpisode ? '整段配音练习' : '本句配音练习',
      );
      if (!mounted) {
        return;
      }
      if (!share.success) {
        _showMessage(share.errorMessage ?? '分享失败');
        return;
      }
      if (!share.countsForMomentsPoints) {
        _showMessage(
          share.errorMessage ??
              '已分享（系统分享不计朋友圈积分）'
                  '${exported.duckedDialogue ? ' · 对白窗已压低原声' : ''}',
        );
        return;
      }
      final AuthSessionState auth = ref.read(authSessionProvider);
      if (!auth.isLoggedIn) {
        _showMessage('朋友圈分享成功。登录后可领取积分。');
        return;
      }
      try {
        final String clientShareId =
            'dub-${widget.episodeId}-${fullEpisode ? 'full' : '${rangeStart}_$rangeEnd'}-${DateTime.now().millisecondsSinceEpoch ~/ 60000}';
        final AcquireShareRewardResult reward = await ref
            .read(acquireApiClientProvider)
            .claimShareReward(
              episodeId: widget.episodeId,
              clientShareId: clientShareId,
            );
        if (!mounted) {
          return;
        }
        if (reward.awarded) {
          playSuccessSfx(SuccessSfxKind.reward);
          _showMessage('分享成功 · +${reward.delta} 积分（余额 ${reward.balance}）');
        } else if (reward.reason == 'daily_cap') {
          _showMessage('分享成功 · 今日积分已达上限（余额 ${reward.balance}）');
        } else if (reward.reason == 'already_awarded') {
          _showMessage('分享成功 · 该分享已领过积分（余额 ${reward.balance}）');
        } else {
          playSuccessSfx(SuccessSfxKind.nudge);
          _showMessage('分享成功 · 积分 ${reward.balance}');
        }
      } catch (_) {
        if (mounted) {
          _showMessage('分享成功，但积分领取失败，请稍后在设置页查看。');
        }
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          error
              .toString()
              .replaceFirst(RegExp(r'^Bad state:\s*'), '')
              .replaceFirst(RegExp(r'^Exception:\s*'), ''),
        );
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatTimestamp(int milliseconds) {
    final int totalSeconds = milliseconds ~/ 1000;
    final int minutes = totalSeconds ~/ 60;
    final int seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Widget? _buildVideoSurface() {
    final VideoController? controller = _videoController;
    if (controller == null) {
      return null;
    }
    // Never paint media_kit softsubs on the video surface — hardsubs are
    // already in the frame, and learners read the list under the player.
    // 被切走的 tab / 被遮住的画面不会 dispose，靠这里把声音停掉。
    return PauseVideoWhenHidden(
      child: Video(
        controller: controller,
        controls: null,
        subtitleViewConfiguration: kHiddenSubtitleViewConfiguration,
        pauseUponEnteringBackgroundMode: false,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}

double? _progressFromProofreadLabel(String label) {
  final Match? pct = RegExp(r'（(\d{1,3})%）').firstMatch(label);
  if (pct != null) {
    final int? value = int.tryParse(pct.group(1)!);
    if (value != null) {
      return (value / 100).clamp(0.0, 1.0);
    }
  }
  final Match? parts = RegExp(r'(\d+)\s*/\s*(\d+)\s*段').firstMatch(label);
  if (parts != null) {
    final int? done = int.tryParse(parts.group(1)!);
    final int? total = int.tryParse(parts.group(2)!);
    if (done != null && total != null && total > 0) {
      return (done / total).clamp(0.0, 1.0);
    }
  }
  return null;
}

const PlayerSubtitleLine _emptySubtitleLine = PlayerSubtitleLine(
  startTime: '00:00',
  english: '',
  chinese: '',
  startMs: 0,
  endMs: 0,
);

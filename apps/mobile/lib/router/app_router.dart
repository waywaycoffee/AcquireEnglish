import '../diagnostics.dart';
import '../features/learning_modules/module_screen.dart';
import '../features/community/presentation/public_learning_card_screen.dart';
import '../features/community/presentation/community_screen.dart';
import '../features/community/presentation/study_play_screen.dart';
import '../features/avatar/presentation/avatar_shop_screen.dart';
import '../features/exam/presentation/exam_cloze_import_screen.dart';
import '../features/exam/presentation/exam_cloze_session.dart';
import '../features/exam/presentation/exam_errorbook_screen.dart';
import '../features/exam/presentation/exam_grammar_hub_screen.dart';
import '../features/exam/domain/exam_registry.dart';
import '../features/exam/presentation/exam_home_screen.dart';
import '../features/exam/presentation/exam_listening_screen.dart';
import '../features/exam/presentation/exam_mock_screen.dart';
import '../features/exam/presentation/exam_practice_screen.dart';
import '../features/exam/domain/exam_reading_strategy.dart';
import '../features/exam/presentation/exam_reading_guided_session.dart';
import '../features/exam/presentation/exam_reading_import_screen.dart';
import '../features/exam/presentation/exam_reading_mock_session.dart';
import '../features/exam/presentation/exam_reading_paper_detail_screen.dart';
import '../features/exam/presentation/exam_reading_screen.dart';
import '../features/exam/presentation/exam_reading_skill_course_screen.dart';
import '../features/exam/presentation/exam_reading_type_drill_screen.dart';
import '../features/exam/presentation/exam_report_screen.dart';
import '../features/exam/presentation/exam_select_screen.dart';
import '../features/exam/presentation/exam_session_screen.dart';
import '../features/ear_grind/presentation/ear_grind_hub_screen.dart';
import '../features/ear_grind/presentation/ear_grind_player_screen.dart';
import '../features/player/presentation/ai_grammar_analysis_screen.dart';
import '../features/grammar_level/presentation/grammar_path_screen.dart';
import '../features/grammar/presentation/grammar_node_screen.dart';
import '../features/grammar/presentation/grammar_scenes_screen.dart';
import '../features/grammar/presentation/grammar_topic_screen.dart';
import '../features/grammar_level/grammar_level_routes.dart';
import '../features/review_hub/presentation/review_hub_screen.dart';
import '../features/share/presentation/moments_share_screen.dart';
import '../features/writing/domain/writing_tracks.dart';
import '../features/writing/presentation/writing_editor_screen.dart';
import '../features/writing/presentation/writing_home_screen.dart';
import '../features/writing/presentation/writing_track_screen.dart';
import '../features/daily_path/presentation/course_unit_session_screen.dart';
import '../features/daily_path/presentation/oral_core_course_screen.dart';
import '../features/daily_review/domain/daily_review.dart';
import '../features/cambridge/presentation/cambridge_hub_screen.dart';
import '../features/cambridge/presentation/cambridge_level_screen.dart';
import '../features/cambridge/presentation/cambridge_skill_screen.dart';
import '../features/learning_modules/american_ipa_course_screen.dart';
import '../features/learning_modules/british_ipa_course_screen.dart';
import '../features/learning_modules/phonics_nessy_course_screen.dart';
// ignore_for_file: prefer_function_declarations_over_variables

import 'package:flutter/material.dart';
import '../features/player/presentation/video_playback_guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../features/authentication/presentation/auth_session.dart';
import '../features/authentication/presentation/legal/user_agreement_screen.dart';
import '../features/authentication/presentation/login/login_screen.dart';
import '../features/authentication/presentation/login/phone_login_screen.dart';
import '../features/authentication/presentation/login/wechat_mock_login_screen.dart';
import '../features/authentication/presentation/register/register_screen.dart';
import '../features/daily_review/presentation/daily_review_screen.dart';
import '../features/growth/presentation/growth_badge_wall_screen.dart';
import '../features/growth/presentation/growth_screen.dart';
import '../features/growth/presentation/learning_journey_screen.dart';
import '../features/guide/presentation/guide_screen.dart';
import '../features/home/presentation/home_inpage_tabs.dart';
import '../features/home/presentation/learning_home_screen.dart';
import '../features/import_course/presentation/import_course_screen.dart';
import '../features/import_course/presentation/local_files_import_screen.dart';
import '../features/library/presentation/local_files_hub_screen.dart';
import '../features/player/presentation/pdf_export_preview_screen.dart';
import '../features/player/presentation/script_book_screen.dart';
import '../features/player/presentation/subtitle_vocab_freq_screen.dart';
import '../features/learner_model/domain/learner_skill_profile.dart';
import '../features/learner_model/presentation/skill_probe_screen.dart';
import '../features/library/presentation/library_screen.dart';
import '../features/shell/presentation/door_screens.dart';
import '../features/shell/presentation/study_hub_screen.dart';
import '../features/shell/presentation/watch_feed_screen.dart';
import '../features/word_guard/presentation/wg_hall_screen.dart';
import '../features/phrases/presentation/phrases_screen.dart';
import '../features/player/presentation/player_screen.dart';
import '../features/tv/presentation/tv_home_screen.dart';
import '../features/course_decompose/presentation/material_course_edit_screen.dart';
import '../features/course_decompose/presentation/my_material_courses_screen.dart';
import '../features/reading/domain/k12_textbook_catalog.dart';
import '../features/reading/domain/nce_textbook_catalog.dart';
import '../features/reading/presentation/intl_course_screen.dart';
import '../features/reading/presentation/k12_textbook_shelf_screen.dart';
import '../features/reading/presentation/nce_sentence_player_screen.dart';
import '../features/reading/presentation/nce_textbook_outline_screen.dart';
import '../features/reading/presentation/reading_novels_shelf_screen.dart';
import '../features/reading/presentation/tap_picture_book_shelf_screen.dart';
import '../features/reading/data/reading_catalog.dart';
import '../features/reading/presentation/reading_catalog_screen.dart';
import '../features/reading/presentation/reading_hub_screen.dart';
import '../features/reading/presentation/reading_library_provider.dart';
import '../features/reading/presentation/reading_reader_screen.dart';
import '../features/reading/presentation/reading_slice_end_practice_screen.dart';
import '../features/serial_manga/presentation/serial_manga_hub_screen.dart';
import '../features/settings/presentation/about_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/learning/presentation/learning_review_screen.dart';
import '../features/words/presentation/sm2_daily_session_screen.dart';
import '../features/words/presentation/lilinji_catalog_screen.dart';
import '../features/words/domain/syllabus_book.dart';
import '../features/ai_tutor/presentation/ai_tutor_curriculum_screen.dart';
import '../features/ai_tutor/presentation/level_probe_screen.dart';
import '../features/ai_tutor/presentation/ai_tutor_screen.dart';
import '../features/ai_tutor/presentation/ai_tutor_session_screen.dart';
import '../features/ai_tutor/presentation/ai_tutor_liveclass_screen.dart';
import '../features/ai_tutor/presentation/private_tutor_home_screen.dart';
import '../features/ai_tutor/presentation/tutor_papermorph_screen.dart';
import '../features/ai_tutor/presentation/ai_tutor_material_picker_screen.dart';
import '../features/ai_tutor/presentation/ai_tutor_photo_chat_screen.dart';
import '../features/learn_loop/presentation/learning_goal_screen.dart';
import '../features/digital_human/presentation/digital_human_coach_screen.dart';
import '../features/digital_human/presentation/oral_hub_screen.dart';
import '../features/digital_human/presentation/phoneme_lab_screen.dart';
import '../features/digital_human/presentation/peer_oral_practice_screen.dart';
import '../features/words/presentation/server_syllabus_catalog_screen.dart';
import '../features/words/presentation/syllabus_books_screen.dart';
import '../features/words/presentation/syllabus_book_browse_screen.dart';
import '../features/words/presentation/word_root_explorer_screen.dart';
import '../features/flashcards/presentation/flashcard_hub_screen.dart';
import '../features/flashcards/presentation/flashcard_study_screen.dart';
import '../features/words/presentation/words_screen.dart';
import '../features/words/presentation/vocabulary_placement_screen.dart';
import '../features/vocab/presentation/vocab_list_tab.dart';
import 'fade_extension.dart';
import 'rail_branch_stack.dart';
import '../features/membership/presentation/membership_screen.dart';
import '../features/membership/presentation/module_gate.dart';
import '../features/membership/domain/content_access.dart';
import '../features/onboarding/presentation/auth_guide_keys.dart';
import '../features/onboarding/presentation/auth_source_guide_screen.dart';
import '../features/onboarding/presentation/auth_sources_settings_screen.dart';
import '../features/onboarding/presentation/first_open_onboarding_screen.dart';
import '../features/onboarding/presentation/onboarding_provider.dart';
import '../features/navigation/presentation/navigation_destination.dart';
import '../features/season/presentation/season_screen.dart';
import '../features/shared/presentation/global_back_bubble.dart';
import '../features/shared/presentation/pad/pad_scaffold.dart';
import '../features/shared/presentation/perf/frame_jank_meter.dart';

part 'app_router.g.dart';

enum SGRoute {
  home,
  library,
  growth,
  review,
  discover,
  reviewSession,
  sm2Review,
  vocabularyPlacement,
  phrases,
  words,
  phraseReview,
  learningReview,
  guide,
  settings,
  membership,
  importCourse,
  login,
  loginPhone,
  loginWechat,
  player,
  register,
  userAgreement,
  forgotPassword,
  editProfile,
  changePassword;

  String get route {
    switch (this) {
      case SGRoute.reviewSession:
        return '/review/session';
      case SGRoute.sm2Review:
        return '/review/sm2';
      case SGRoute.learningReview:
        return '/review/learning';
      case SGRoute.loginPhone:
        return '/login/phone';
      case SGRoute.loginWechat:
        return '/login/wechat';
      default:
        return '/${toString().replaceAll('SGRoute.', '')}';
    }
  }

  String get name => toString().replaceAll('SGRoute.', '');
}

bool _isAuthOrLegalPath(String location) {
  return location == SGRoute.login.route ||
      location == SGRoute.loginPhone.route ||
      location == SGRoute.loginWechat.route ||
      location == SGRoute.register.route ||
      location == SGRoute.userAgreement.route;
}

String appEntryLocation({
  required bool splashDone,
  required bool signedIn,
  required bool onboardingDone,
}) {
  if (!splashDone) return '/onboarding/auth-guide';
  if (!signedIn) return SGRoute.login.route;
  if (!onboardingDone) return '/onboarding';
  return SGRoute.home.route;
}

@riverpod
GoRouter goRouter(Ref ref) {
  // Opening the account sheet refreshes profile metadata. Recreating GoRouter
  // on that refresh discards the sheet and its caller before a switch can start.
  final (bool signedIn, _) = ref.watch(
    authSessionProvider.select(
      (AuthSessionState session) =>
          (session.isLoggedIn, session.email.trim().toLowerCase()),
    ),
  );
  return GoRouter(
  // Cold start: splash → login → onboarding → home.
  // Vocab placement is skippable; home reminds until completed.
  initialLocation: appEntryLocation(
    splashDone: readSessionSplashDone(),
    signedIn: signedIn,
    onboardingDone: readOnboardingCompletedSync(),
  ),
  // 路由一变就掐掉视频声音：页面被新页面盖住时不会 dispose，
  // 不处理就会出现“界面已经切走、视频还在后台出声”。
  observers: <NavigatorObserver>[
    VideoPlaybackRouteObserver(),
    // 全局返回键要知道栈里还有没有上一层，含 Navigator.push 出来的页面。
    appRouteStackProbe,
  ],
  redirect: (BuildContext context, GoRouterState state) {
    diagnostics.route(state.matchedLocation);
    // 埋点：每次换页按目标路径开一个 900ms 窗口，落一行
    // `tx nav /xxx frames= intervals= slow= ...`，用来量「进这个页面卡不卡」。
    if (FrameJankMeter.enabled) {
      FrameJankMeter.beginTx(
        'nav ${state.matchedLocation}',
        window: const Duration(milliseconds: 900),
      );
    }
    final bool done = readOnboardingCompletedSync();
    final bool splashDone = readSessionSplashDone();
    final String loc = state.matchedLocation;
    final bool onOnboarding = loc == '/onboarding';
    final bool onAuthGuide = loc == '/onboarding/auth-guide';
    if (!splashDone && !onAuthGuide && !_isAuthOrLegalPath(loc)) {
      return '/onboarding/auth-guide';
    }
    if (!signedIn && !onAuthGuide && !_isAuthOrLegalPath(loc)) {
      return SGRoute.login.route;
    }
    if (signedIn &&
        splashDone &&
        !done &&
        !onOnboarding &&
        !onAuthGuide &&
        !_isAuthOrLegalPath(loc)) {
      return '/onboarding';
    }
    return null;
  },
  routes: <RouteBase>[
    GoRoute(
      path: '/onboarding',
      builder: (BuildContext context, GoRouterState state) =>
          const FirstOpenOnboardingScreen(),
    ).fade(),
    GoRoute(
      path: '/onboarding/auth-guide',
      builder: (BuildContext context, GoRouterState state) =>
          const AuthSourceGuideScreen(),
    ).fade(),
    GoRoute(
      path: AuthSourcesSettingsScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const AuthSourcesSettingsScreen(),
    ).fade(),
    GoRoute(
      path: '/ear-grind',
      builder: (BuildContext context, GoRouterState state) =>
          const EarGrindHubScreen(),
    ),
    GoRoute(
      path: '/ear-grind/play',
      builder: (BuildContext context, GoRouterState state) =>
          const EarGrindPlayerScreen(),
    ),
    GoRoute(
      path: AiGrammarAnalysisScreen.route,
      builder: (BuildContext context, GoRouterState state) {
        return AiGrammarAnalysisScreen(
          english: state.uri.queryParameters['en'] ?? '',
          chinese: state.uri.queryParameters['zh'] ?? '',
          episodeId: state.uri.queryParameters['ep'] ?? '',
        );
      },
    ).fade(),
    // `/grammar` hub lives on the primary rail shell (see [_primaryRailShell]).
    GoRoute(
      path: '/grammar/topic/:id',
      builder: (BuildContext context, GoRouterState state) {
        return GrammarTopicScreen(topicId: _routeParam(state, 'id'));
      },
    ).fade(),
    GoRoute(
      path: '/grammar/scenes',
      builder: (BuildContext context, GoRouterState state) =>
          const GrammarScenesScreen(),
    ).fade(),
    // 语法闯关：多邻国式路径 + 关卡页
    ...grammarLevelRoutes,
    GoRoute(
      path: '/grammar/node/:id',
      builder: (BuildContext context, GoRouterState state) {
        return GrammarNodeScreen(nodeId: _routeParam(state, 'id'));
      },
    ).fade(),
    GoRoute(
      path: '/learn/:kind',
      builder: (context, state) {
        final String kind = moduleLessons.containsKey(state.pathParameters['kind'])
            ? state.pathParameters['kind']!
            : 'phonics';
        final Widget screen = ModuleScreen(
          key: ValueKey<String>(state.uri.toString()),
          initialLesson: int.tryParse(state.uri.queryParameters['lesson'] ?? ''),
          kind: kind,
        );
        if (kind == 'listening' || kind == 'dialogue') {
          // Browse + first N lessons free; further lessons gated in ModuleScreen.
          return ModuleGate(
            moduleCode: 'video',
            title: '视频模块',
            softBrowse: true,
            child: screen,
          );
        }
        return screen;
      },
    ),
    GoRoute(
      path: '/shared/:token',
      builder: (BuildContext context, GoRouterState state) =>
          PublicLearningCardScreen(token: state.pathParameters['token']!),
    ),
    // `/exam` hub lives on the primary rail shell (see [_primaryRailShell]).
    GoRoute(
      path: '/exam/select',
      builder: (BuildContext context, GoRouterState state) {
        final String? trackRaw = state.uri.queryParameters['track'];
        final String? family = state.uri.queryParameters['family'];
        return ExamSelectScreen(
          initialTrack: examTrackByName(trackRaw),
          initialFamilyId: family,
        );
      },
    ),
    GoRoute(
      path: '/exam/practice',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamPracticeScreen(),
    ),
    GoRoute(
      path: '/exam/mock',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamMockScreen(),
    ),
    GoRoute(
      path: '/exam/errorbook',
      builder: (BuildContext context, GoRouterState state) =>
          ExamErrorBookScreen(
            initialSkill: state.uri.queryParameters['skill'],
          ),
    ),
    GoRoute(
      path: '/exam/listening',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamListeningScreen(),
    ),
    GoRoute(
      path: '/exam/grammar',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamGrammarHubScreen(),
    ),
    GoRoute(
      path: '/exam/cloze',
      builder: (BuildContext context, GoRouterState state) {
        final bool tips = state.uri.queryParameters['tips'] == '1';
        final String? passageId = state.uri.queryParameters['passageId'];
        return ModuleGate(
          moduleCode: 'exam',
          title: '考试模块',
          softBrowse: true,
          child: ExamClozeSession(tipsMode: tips, passageId: passageId),
        );
      },
    ).fade(),
    GoRoute(
      path: '/exam/cloze/import',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamClozeImportScreen(),
    ).fade(),
    GoRoute(
      path: '/exam/report',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamReportScreen(),
    ),
    GoRoute(
      path: '/exam/reading',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamReadingScreen(),
    ),
    GoRoute(
      path: '/exam/reading/skill',
      builder: (BuildContext context, GoRouterState state) =>
          const ExamReadingSkillCourseScreen(),
    ),
    GoRoute(
      path: '/exam/reading/import',
      builder: (BuildContext context, GoRouterState state) {
        final String? editId = state.uri.queryParameters['editId'];
        return ExamReadingImportScreen(editId: editId);
      },
    ),
    GoRoute(
      path: '/exam/reading/paper',
      builder: (BuildContext context, GoRouterState state) {
        final String paperId = state.uri.queryParameters['paperId'] ?? '';
        return ExamReadingPaperDetailScreen(paperId: paperId);
      },
    ),
    GoRoute(
      path: '/exam/reading/guided',
      builder: (BuildContext context, GoRouterState state) {
        final String paperId = state.uri.queryParameters['paperId'] ?? '';
        return ModuleGate(
          moduleCode: 'exam',
          title: '考试模块',
          softBrowse: true,
          child: ExamReadingGuidedSession(paperId: paperId),
        );
      },
    ),
    GoRoute(
      path: '/exam/reading/mock',
      builder: (BuildContext context, GoRouterState state) {
        final String paperId = state.uri.queryParameters['paperId'] ?? '';
        return ModuleGate(
          moduleCode: 'exam',
          title: '考试模块',
          softBrowse: true,
          child: ExamReadingMockSession(paperId: paperId),
        );
      },
    ),
    GoRoute(
      path: '/exam/reading/type',
      builder: (BuildContext context, GoRouterState state) {
        final ExamRcQuestionType type = ExamRcQuestionTypeX.fromStorage(
          state.uri.queryParameters['type'],
        );
        return ExamReadingTypeDrillScreen(type: type);
      },
    ).fade(),
    GoRoute(
      path: '/exam/session',
      builder: (BuildContext context, GoRouterState state) {
        final String skill = state.uri.queryParameters['skill'] ?? 'vocab';
        final bool mock =
            state.uri.queryParameters['mock'] == '1' || skill == 'mock';
        final String? tag = state.uri.queryParameters['tag'];
        final int timed =
            int.tryParse(state.uri.queryParameters['timed'] ?? '') ?? 0;
        final bool hideScript =
            state.uri.queryParameters['hideScript'] != '0';
        final Widget session = ExamSessionScreen(
          skill: mock ? 'mock' : skill,
          mock: mock,
          grammarTag: tag,
          listeningHideScript: hideScript,
          timedListeningSeconds: timed,
        );
        if (!mock &&
            (skill == 'reading' ||
                skill == 'listening' ||
                skill == 'grammar' ||
                skill == 'cloze')) {
          // First N passages free; session truncates when not entitled.
          return ModuleGate(
            moduleCode: 'exam',
            title: '考试模块',
            softBrowse: true,
            child: session,
          );
        }
        return session;
      },
    ),
    GoRoute(
      path: '/writing',
      builder: (BuildContext context, GoRouterState state) {
        final String? prompt = state.uri.queryParameters['prompt'];
        final String? rubric = state.uri.queryParameters['rubric'];
        final String? title = state.uri.queryParameters['title'];
        final String? track = state.uri.queryParameters['track'];
        if (prompt != null && prompt.isNotEmpty) {
          final String id = 'w_${DateTime.now().millisecondsSinceEpoch}';
          return WritingEditorScreen(
            essayId: id,
            initialPrompt: prompt,
            initialRubric: rubric ?? 'generic',
            initialTitle: title ?? '考试写作',
            initialTrack: track,
          );
        }
        return const WritingHomeScreen();
      },
    ),
    GoRoute(
      path: '/writing/track/:trackId',
      builder: (BuildContext context, GoRouterState state) {
        final WritingTrackId id =
            writingTrackFromRaw(state.pathParameters['trackId']) ??
                WritingTrackId.gaokao;
        return WritingTrackScreen(trackId: id);
      },
    ),
    GoRoute(
      path: '/writing/:essayId',
      builder: (BuildContext context, GoRouterState state) => WritingEditorScreen(
        essayId: state.pathParameters['essayId']!,
        initialPrompt: state.uri.queryParameters['prompt'],
        initialRubric: state.uri.queryParameters['rubric'],
        initialTitle: state.uri.queryParameters['title'],
        initialTrack: state.uri.queryParameters['track'],
      ),
    ),
    // Legacy cafe adventure URLs → exam hub (cafe removed).
    GoRoute(
      path: '/explore',
      redirect: (BuildContext context, GoRouterState state) => '/exam',
    ),
    GoRoute(
      path: '/explore/cafe/:stage',
      redirect: (BuildContext context, GoRouterState state) => '/exam',
    ),
    GoRoute(
      path: SGRoute.membership.route,
      builder: (context, state) => const MembershipScreen(),
    ).fade(),
    GoRoute(
      path: SGRoute.login.route,
      builder: (BuildContext context, GoRouterState state) {
        return const LoginScreen();
      },
    ).fade(),
    GoRoute(
      path: SGRoute.loginPhone.route,
      builder: (BuildContext context, GoRouterState state) {
        return const PhoneLoginScreen();
      },
    ).fade(),
    GoRoute(
      path: SGRoute.loginWechat.route,
      builder: (BuildContext context, GoRouterState state) {
        return const WechatMockLoginScreen();
      },
    ).fade(),
    GoRoute(
      path: SGRoute.register.route,
      builder: (BuildContext context, GoRouterState state) {
        return const RegisterScreen();
      },
    ).fade(),
    GoRoute(
      path: SGRoute.userAgreement.route,
      builder: (BuildContext context, GoRouterState state) {
        return const UserAgreementScreen();
      },
    ).fade(),
    GoRoute(
      path: '/home/recommend',
      redirect: (BuildContext context, GoRouterState state) =>
          '/home?tab=recommend',
    ),
    GoRoute(
      path: '/home/config',
      redirect: (BuildContext context, GoRouterState state) =>
          '/home?tab=config',
    ),
    _primaryRailShell(),
    GoRoute(
      path: '/drama',
      name: 'drama',
      redirect: (BuildContext context, GoRouterState state) =>
          '/library?tab=drama',
      builder: (BuildContext context, GoRouterState state) =>
          const SizedBox.shrink(),
    ),
    GoRoute(
      path: '/skill-probe',
      builder: (BuildContext context, GoRouterState state) {
        final String raw = state.uri.queryParameters['skill'] ?? 'reading';
        final LearnerSkill skill = LearnerSkill.values.firstWhere(
          (LearnerSkill item) => item.name == raw,
          orElse: () => LearnerSkill.reading,
        );
        return SkillProbeScreen(skill: skill);
      },
    ).fade(),
    // `/discover` hub lives on the primary rail shell.
    GoRoute(
      path: '/study-play',
      builder: (BuildContext context, GoRouterState state) =>
          const StudyPlayScreen(),
    ).fade(),
    GoRoute(
      path: SeasonScreen.route,
      builder: (BuildContext context, GoRouterState state) => const SeasonScreen(),
    ).fade(),
    GoRoute(
      path: '/avatar/shop',
      builder: (BuildContext context, GoRouterState state) =>
          const AvatarShopScreen(),
    ).fade(),
    // `/battle` hub lives on the primary rail shell.
    GoRoute(
      path: SGRoute.review.route,
      name: SGRoute.review.name,
      builder: (BuildContext context, GoRouterState state) =>
          const ReviewHubScreen(),
    ).fade(),
    GoRoute(
      path: MomentsShareScreen.route,
      builder: (BuildContext context, GoRouterState state) {
        return MomentsShareScreen(
          kind: MomentsShareKind.fromQuery(
            state.uri.queryParameters['kind'],
          ),
          title: state.uri.queryParameters['title'],
          subtitle: state.uri.queryParameters['subtitle'],
          detail: state.uri.queryParameters['detail'],
          heroTitle: state.uri.queryParameters['heroTitle'] ??
              state.uri.queryParameters['detail'],
          heroSubtitle: state.uri.queryParameters['heroSubtitle'],
          coverUrl: state.uri.queryParameters['cover'],
          score: int.tryParse(state.uri.queryParameters['score'] ?? ''),
          words: int.tryParse(state.uri.queryParameters['words'] ?? ''),
          phrases: int.tryParse(state.uri.queryParameters['phrases'] ?? ''),
          rhythmGrade: state.uri.queryParameters['rhythm'],
          clarityGrade: state.uri.queryParameters['clarity'],
          durationLabel: state.uri.queryParameters['duration'],
        );
      },
    ).fade(),
    GoRoute(
      path: SGRoute.vocabularyPlacement.route,
      builder: (BuildContext context, GoRouterState state) =>
          VocabularyPlacementScreen(
            forJourney: state.uri.queryParameters['journey'] == '1',
            firstOpen: state.uri.queryParameters['firstOpen'] == '1',
            retest: state.uri.queryParameters['retest'] == '1',
            testType: state.uri.queryParameters['mode'],
          ),
    ).fade(),
    GoRoute(
      path: SGRoute.reviewSession.route,
      name: SGRoute.reviewSession.name,
      builder: (BuildContext context, GoRouterState state) {
        final String? kindName = state.uri.queryParameters['kind'];
        final String? deck = state.uri.queryParameters['deck'];
        return DailyReviewScreen(
          session: true,
          practice: state.uri.queryParameters['practice'] == '1',
          learnNewOnly: state.uri.queryParameters['learn'] == '1',
          dueOnly: state.uri.queryParameters['due'] == '1',
          journeyReview: state.uri.queryParameters['journeyReview'] == '1',
          expressions: kindName == 'expressions',
          practiceKind: ReviewKind.values
              .where((ReviewKind kind) => kind.name == kindName)
              .firstOrNull,
          recommended: deck == 'recommended',
          missedOnly: deck == 'missed',
          syllabusOnly: deck == 'syllabus',
          syllabusBookId: state.uri.queryParameters['book'],
          focusWord: state.uri.queryParameters['focus'] ??
              state.uri.queryParameters['q'],
          weakOnly: state.uri.queryParameters['weak'] == '1',
          sourceLabel: state.uri.queryParameters['source'],
          sourceEpisodeId: state.uri.queryParameters['sourceEpisode'],
          todayTaskId: state.uri.queryParameters['todayTask'],
        );
      },
    ).fade(),
    GoRoute(
      path: '/daily-path/unit',
      builder: (BuildContext context, GoRouterState state) {
        final String courseId = state.uri.queryParameters['courseId'] ?? '';
        final String unitId = state.uri.queryParameters['unitId'] ?? '';
        final String mode = state.uri.queryParameters['mode'] ?? 'new';
        return CourseUnitSessionScreen(
          courseId: courseId,
          unitId: unitId,
          mode: mode,
        );
      },
    ).fade(),
    GoRoute(
      path: '/courses/oral-core-9000',
      builder: (BuildContext context, GoRouterState state) =>
          const OralCoreCourseScreen(),
    ).fade(),
    GoRoute(
      path: '/courses/american-ipa',
      builder: (BuildContext context, GoRouterState state) =>
          const AmericanIpaCourseScreen(),
    ).fade(),
    GoRoute(
      path: '/courses/british-ipa',
      builder: (BuildContext context, GoRouterState state) =>
          const BritishIpaCourseScreen(),
    ).fade(),
    GoRoute(
      path: '/courses/phonics',
      builder: (BuildContext context, GoRouterState state) =>
          const PhonicsNessyCourseScreen(),
    ).fade(),
    GoRoute(
      path: '/learn/intl/:series',
      builder: (BuildContext context, GoRouterState state) =>
          IntlCourseScreen(seriesId: state.pathParameters['series'] ?? ''),
    ).fade(),
    GoRoute(
      path: '/learn/cambridge',
      builder: (BuildContext context, GoRouterState state) =>
          const CambridgeHubScreen(),
    ).fade(),
    GoRoute(
      path: '/learn/cambridge/:level',
      builder: (BuildContext context, GoRouterState state) =>
          CambridgeLevelScreen(
            levelId: state.pathParameters['level'] ?? '',
          ),
    ).fade(),
    GoRoute(
      path: '/learn/cambridge/:level/:skill',
      builder: (BuildContext context, GoRouterState state) =>
          CambridgeSkillScreen(
            levelId: state.pathParameters['level'] ?? '',
            skillId: state.pathParameters['skill'] ?? '',
          ),
    ).fade(),
    GoRoute(
      path: SGRoute.sm2Review.route,
      name: SGRoute.sm2Review.name,
      builder: (BuildContext context, GoRouterState state) =>
          const Sm2DailySessionScreen(),
    ).fade(),
    GoRoute(
      path: SGRoute.learningReview.route,
      name: SGRoute.learningReview.name,
      builder: (BuildContext context, GoRouterState state) =>
          const LearningReviewScreen(),
    ).fade(),
    GoRoute(
      path: '/phrases/library',
      builder: (BuildContext context, GoRouterState state) =>
          const PhrasesScreen(),
    ).fade(),
    GoRoute(
      path: SGRoute.phrases.route,
      name: SGRoute.phrases.name,
      redirect: (BuildContext context, GoRouterState state) =>
          '/growth?tab=scene',
    ),
    GoRoute(
      path: SGRoute.words.route,
      builder: (BuildContext context, GoRouterState state) {
        final bool favoritesOnly =
            state.uri.queryParameters['favorites'] == '1' ||
            state.uri.queryParameters['favorites'] == 'true';
        // Legacy deep link → 成长 · 情景记忆.
        if (favoritesOnly) {
          return const GrowthScreen(tab: GrowthHubTab.scene);
        }
        return const WordsScreen();
      },
    ).fade(),
    GoRoute(
      path: '/words/flashcards',
      builder: (BuildContext context, GoRouterState state) {
        final int tab =
            int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0;
        return FlashcardHubScreen(initialTab: tab);
      },
    ).fade(),
    GoRoute(
      path: '/words/flashcards/:id',
      builder: (BuildContext context, GoRouterState state) =>
          FlashcardStudyScreen(cardId: state.pathParameters['id'] ?? ''),
    ).fade(),
    GoRoute(
      path: '/words/roots',
      builder: (BuildContext context, GoRouterState state) {
        final String q = (state.uri.queryParameters['q'] ?? '').trim();
        final String modeRaw =
            (state.uri.queryParameters['mode'] ?? '').trim();
        final WordRootExplorerMode mode = switch (modeRaw) {
          'root' => WordRootExplorerMode.root,
          'browse' => WordRootExplorerMode.browse,
          _ => WordRootExplorerMode.word,
        };
        return WordRootExplorerScreen(initialQuery: q, mode: mode);
      },
    ).fade(),
    GoRoute(
      path: '/words/syllabus/browse',
      builder: (BuildContext context, GoRouterState state) {
        final String book =
            (state.uri.queryParameters['book'] ?? '').trim();
        return SyllabusBookBrowseScreen(bookId: book);
      },
    ).fade(),
    GoRoute(
      path: '/words/syllabus/cloud',
      builder: (BuildContext context, GoRouterState state) {
        final String tab = (state.uri.queryParameters['tab'] ?? '').trim();
        final SyllabusBookKind kind = SyllabusBookKind.fromName(
          tab.isEmpty ? 'word' : tab,
        );
        return ServerSyllabusCatalogScreen(
          initialKind: kind,
          topic: tab == 'ipa' || tab == 'phonics' ? tab : '',
        );
      },
    ).fade(),
    GoRoute(
      path: '/words/syllabus/catalog',
      builder: (BuildContext context, GoRouterState state) {
        final String path = (state.uri.queryParameters['path'] ?? '').trim();
        return LilinjiCatalogScreen(initialCategoryPath: path);
      },
    ).fade(),
    GoRoute(
      path: '/words/syllabus',
      builder: (BuildContext context, GoRouterState state) {
        final String tab = (state.uri.queryParameters['tab'] ?? '').trim();
        return SyllabusBooksScreen(
          initialKind: SyllabusBookKind.fromName(tab.isEmpty ? 'word' : tab),
          selectForStudy:
              state.uri.queryParameters['selectForStudy'] == '1',
        );
      },
    ).fade(),
    GoRoute(
      path: '/reading/catalog',
      builder: (BuildContext context, GoRouterState state) {
        final String sourceName =
            (state.uri.queryParameters['source'] ?? '').trim();
        final String path = (state.uri.queryParameters['path'] ?? '').trim();
        ReadingCatalogKind? kind;
        for (final ReadingCatalogKind value in ReadingCatalogKind.values) {
          if (value.name == sourceName) {
            kind = value;
            break;
          }
        }
        final bool openStarters =
            state.uri.queryParameters['starters'] == '1';
        return ReadingCatalogScreen(
          initialKind: kind,
          initialPath: path.isEmpty ? null : path,
          openStarters: openStarters,
        );
      },
    ).fade(),
    GoRoute(
      path: '/reading/textbooks',
      builder: (BuildContext context, GoRouterState state) {
        final String grade =
            (state.uri.queryParameters['grade'] ?? '').trim();
        final String stageName =
            (state.uri.queryParameters['stage'] ?? '').trim();
        final K12TextbookStage? stage = K12TextbookStage.values
            .where((K12TextbookStage s) => s.name == stageName)
            .firstOrNull;
        return K12TextbookShelfScreen(
          initialGradeId: grade.isEmpty ? null : grade,
          initialStage: stage,
        );
      },
    ).fade(),
    GoRoute(
      path: '/reading/textbooks/nce/:book',
      builder: (BuildContext context, GoRouterState state) {
        final int bookNumber =
            int.tryParse(state.pathParameters['book'] ?? '') ?? 0;
        final NceTextbookBook? book = nceTextbookByNumber(bookNumber);
        if (book == null) {
          return const K12TextbookShelfScreen(
            initialStage: K12TextbookStage.curriculum,
            initialGradeId: 'nce',
          );
        }
        return NceTextbookOutlineScreen(book: book);
      },
    ).fade(),
    GoRoute(
      path: '/reading/novels',
      builder: (BuildContext context, GoRouterState state) =>
          const ReadingNovelsShelfScreen(),
    ).fade(),
    GoRoute(
      path: '/reading/tapbooks',
      builder: (BuildContext context, GoRouterState state) {
        final String kind =
            (state.uri.queryParameters['kind'] ?? 'picture').trim();
        return TapPictureBookShelfScreen(
          kind: kind == 'magazine' ? 'magazine' : 'picture',
        );
      },
    ).fade(),
    GoRoute(
      path: '/reading/nce-player',
      builder: (BuildContext context, GoRouterState state) {
        final String docId =
            (state.uri.queryParameters['docId'] ?? '').trim();
        final String voice =
            (state.uri.queryParameters['voice'] ?? '').trim();
        final String title =
            (state.uri.queryParameters['title'] ?? '').trim();
        final int pageIndex = int.tryParse(
              state.uri.queryParameters['page'] ?? '',
            ) ??
            0;
        final bool demo = state.uri.queryParameters['demo'] == '1' ||
            state.uri.queryParameters['demo'] == 'true' ||
            docId.isEmpty;
        return NceSentencePlayerScreen(
          docId: docId.isEmpty ? null : docId,
          voice: voice.isEmpty ? null : voice,
          pageIndex: pageIndex < 0 ? 0 : pageIndex,
          title: title.isEmpty ? null : title,
          demo: demo,
        );
      },
    ).fade(),
    GoRoute(
      path: '/material-courses',
      builder: (BuildContext context, GoRouterState state) => const ModuleGate(
        moduleCode: 'course',
        title: '课程板块',
        softBrowse: true,
        child: MyMaterialCoursesScreen(),
      ),
    ).fade(),
    GoRoute(
      path: '/material-courses/:courseId',
      builder: (BuildContext context, GoRouterState state) {
        final String courseId = Uri.decodeComponent(
          state.pathParameters['courseId'] ?? '',
        );
        // Index-based free preview enforced inside the course screens.
        return ModuleGate(
          moduleCode: 'course',
          title: '课程板块',
          softBrowse: true,
          child: MaterialCourseEditScreen(courseId: courseId),
        );
      },
    ).fade(),
    GoRoute(
      path: '/reading/serial-manga',
      redirect: (BuildContext context, GoRouterState state) => '/serial-manga',
    ),
    GoRoute(
      path: '/reading/slice-practice',
      builder: (BuildContext context, GoRouterState state) {
        final String docId =
            (state.uri.queryParameters['docId'] ?? '').trim();
        final int slice =
            int.tryParse(state.uri.queryParameters['slice'] ?? '') ?? 0;
        return ReadingSliceEndPracticeScreen(docId: docId, sliceIndex: slice);
      },
    ).fade(),
    GoRoute(
      path: '/reading/:docId',
      builder: (BuildContext context, GoRouterState state) {
        final String docId = Uri.decodeComponent(
          state.pathParameters['docId'] ?? '',
        );
        String sourceLabel = '';
        String sourceType = '';
        try {
          final doc = ProviderScope.containerOf(context)
              .read(readingLibraryProvider)
              .docById(docId);
          sourceLabel = doc?.sourceLabel ?? '';
          sourceType = doc?.sourceType.name ?? '';
        } catch (_) {}
        final bool freePreview = readingResourceIsFree(
          docId: docId,
          sourceType: sourceType,
          sourceLabel: sourceLabel,
        );
        return ModuleGate(
          moduleCode: 'reading',
          title: '阅读模块',
          freePreviewAllowed: freePreview,
          child: ReadingReaderScreen(
            docId: docId,
            initialOffset: int.tryParse(state.uri.queryParameters['offset'] ?? ''),
            sliceIndex: int.tryParse(state.uri.queryParameters['slice'] ?? ''),
            fullBook: state.uri.queryParameters['full'] == '1',
          ),
        );
      },
    ).fade(),
    // 音素示范区：12 个音的真实唇形帧，按角色查看。
    GoRoute(
      path: '/phoneme-lab',
      builder: (BuildContext context, GoRouterState state) =>
          const PhonemeLabScreen(),
    ).fade(),
    // Deep-link coach surface (rail 口语 hub lives at /oral).
    GoRoute(
      path: '/digital-human',
      builder: (BuildContext context, GoRouterState state) {
        final String? scenario = state.uri.queryParameters['scenario']?.trim();
        return PadScaffold(
          currentDestination: AppNavDestination.oralCoach,
          showContinueLearning: false,
          body: DigitalHumanCoachScreen(
            openSceneMenu: state.uri.queryParameters['sceneMenu'] == '1',
            initialScenarioId: (scenario == null || scenario.isEmpty)
                ? null
                : scenario,
          ),
        );
      },
    ).fade(),
    GoRoute(
      path: '/learning-goal',
      builder: (BuildContext context, GoRouterState state) =>
          const LearningGoalScreen(),
    ).fade(),
    // 伴读 hub + session stay deep-linkable; no longer a left-rail shell branch.
    GoRoute(
      path: AppNavDestination.aiTutor.route,
      pageBuilder: (BuildContext context, GoRouterState state) {
        return _railPage(
          state,
          AiTutorScreen(
            materialId: state.uri.queryParameters['material']?.trim() ?? '',
            materialType: state.uri.queryParameters['type']?.trim() ?? '',
          ),
        );
      },
    ).fade(),
    GoRoute(
      path: '/ai-tutor/session',
      builder: (BuildContext context, GoRouterState state) {
        final String? timeRaw = state.uri.queryParameters['time']?.trim();
        final String auto = state.uri.queryParameters['auto']?.trim() ?? '';
        final String excerpt =
            state.uri.queryParameters['excerpt']?.trim() ?? '';
        final bool doAuto = auto == 'explain';
        return AiTutorSessionScreen(
          materialId: state.uri.queryParameters['material']?.trim() ?? '',
          materialType: state.uri.queryParameters['type']?.trim() ?? '',
          initialMode: state.uri.queryParameters['mode']?.trim() ?? 'guided',
          companionModeRaw:
              state.uri.queryParameters['companion']?.trim() ?? '',
          contextExcerpt: excerpt,
          contextPassage: state.uri.queryParameters['passage']?.trim() ?? '',
          timedMediaId: state.uri.queryParameters['media']?.trim() ?? '',
          timeSeconds:
              timeRaw == null || timeRaw.isEmpty ? null : double.tryParse(timeRaw),
          autoExplain: doAuto,
          offerTeachPack: !doAuto && excerpt.isNotEmpty,
        );
      },
    ).fade(),
    GoRoute(
      path: '/ai-tutor/materials',
      builder: (BuildContext context, GoRouterState state) {
        return AiTutorMaterialPickerScreen(
          materialId: state.uri.queryParameters['material']?.trim() ?? '',
          materialType: state.uri.queryParameters['type']?.trim() ?? '',
        );
      },
    ).fade(),
    GoRoute(
      path: '/ai-tutor/photo',
      builder: (BuildContext context, GoRouterState state) =>
          const AiTutorPhotoChatScreen(),
    ).fade(),
    GoRoute(
      path: '/ai-tutor/curriculum',
      builder: (BuildContext context, GoRouterState state) =>
          const AiTutorCurriculumScreen(),
    ).fade(),
    GoRoute(
      path: LevelProbeScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const LevelProbeScreen(),
    ).fade(),
    GoRoute(
      path: '/ai-tutor/papermorph',
      builder: (BuildContext context, GoRouterState state) {
        final Object? extra = state.extra;
        final TutorPapermorphArgs args = extra is TutorPapermorphArgs
            ? extra
            : TutorPapermorphArgs(
                lessonId: state.uri.queryParameters['lessonId'] ?? '',
                debugSample: (state.uri.queryParameters['lessonId'] ?? '')
                    .trim()
                    .isEmpty,
              );
        return TutorPapermorphScreen(args: args);
      },
    ).fade(),
    GoRoute(
      path: AiTutorLiveclassScreen.route,
      builder: (BuildContext context, GoRouterState state) {
        final Object? extra = state.extra;
        final TutorLiveclassArgs args = extra is TutorLiveclassArgs
            ? extra
            : const TutorLiveclassArgs();
        return AiTutorLiveclassScreen(args: args);
      },
    ).fade(),
    GoRoute(
      path: '/peer-oral',
      builder: (BuildContext context, GoRouterState state) =>
          const PeerOralPracticeScreen(),
    ).fade(),
    GoRoute(
      path: SGRoute.phraseReview.route,
      name: SGRoute.phraseReview.name,
      builder: (BuildContext context, GoRouterState state) =>
          const DailyReviewScreen(),
    ).fade(),
    GoRoute(
      path: SGRoute.guide.route,
      builder: (BuildContext context, GoRouterState state) =>
          const GuideScreen(),
    ).fade(),
    GoRoute(
      path: AboutScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const AboutScreen(),
    ).fade(),
    GoRoute(
      path: SGRoute.importCourse.route,
      builder: (BuildContext context, GoRouterState state) =>
          const ImportCourseScreen(),
    ).fade(),
    GoRoute(
      path: LocalFilesImportScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const LocalFilesImportScreen(),
    ).fade(),
    GoRoute(
      path: LocalFilesHubScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const LocalFilesHubScreen(),
    ).fade(),
    GoRoute(
      path: ScriptBookScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const ScriptBookScreen(),
    ).fade(),
    GoRoute(
      path: SubtitleVocabFreqScreen.route,
      builder: (BuildContext context, GoRouterState state) {
        final Object? extra = state.extra;
        final SubtitleVocabFreqArgs args = extra is SubtitleVocabFreqArgs
            ? extra
            : const SubtitleVocabFreqArgs();
        return SubtitleVocabFreqScreen(title: args.title, lines: args.lines);
      },
    ).fade(),
    GoRoute(
      path: PdfExportPreviewScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const PdfExportPreviewScreen(),
    ).fade(),
    GoRoute(
      path: TvHomeScreen.route,
      builder: (BuildContext context, GoRouterState state) =>
          const TvHomeScreen(),
    ).fade(),
    GoRoute(
      path: '/episodes/:episodeId',
      name: SGRoute.player.name,
      builder: (BuildContext context, GoRouterState state) {
        // Default: start playback on open. Opt out with ?autoplay=0.
        final String? autoplayParam = state.uri.queryParameters['autoplay'];
        return PlayerScreen(
          episodeId: state.pathParameters['episodeId']!,
          initialStartTime: state.uri.queryParameters['startTime'],
          courseId: state.uri.queryParameters['courseId'],
          unitId: state.uri.queryParameters['unitId'],
          courseStartMs: int.tryParse(state.uri.queryParameters['courseStartMs'] ?? ''),
          courseEndMs: int.tryParse(state.uri.queryParameters['courseEndMs'] ?? ''),
          autoPlay: autoplayParam != '0',
          autoOpenFullscreen: state.uri.queryParameters['fullscreen'] == '1',
          initialLoopSentence: state.uri.queryParameters['loop'] == 'sentence',
          videoPlanActivity: state.uri.queryParameters['activity'],
          todayTaskId: state.uri.queryParameters['todayTask'],
          dramaPlan: state.uri.queryParameters['plan'] == 'drama',
          onlinePreview: state.uri.queryParameters['preview'] == '1',
          tvMode: state.uri.queryParameters['tv'] == '1',
        );
      },
    ).fade(),
  ],
  );
}

/// GoRouter already percent-decodes path params. Calling [Uri.decodeComponent]
/// again throws on Chinese ids (e.g. grammar nodes) → blank white screen.
String _routeParam(GoRouterState state, String name) {
  final String raw = state.pathParameters[name] ?? '';
  if (!raw.contains('%')) return raw;
  try {
    return Uri.decodeComponent(raw);
  } catch (_) {
    return raw;
  }
}

NoTransitionPage<void> _railPage(GoRouterState state, Widget child) {
  return NoTransitionPage<void>(key: state.pageKey, child: child);
}

HomeInpageTab _homeTabFromState(GoRouterState state) {
  if (state.uri.queryParameters['focus'] == 'vocab') {
    return HomeInpageTab.settings;
  }
  final String tab = (state.uri.queryParameters['tab'] ?? '').toLowerCase();
  if (tab == 'recommend') {
    return HomeInpageTab.recommend;
  }
  if (tab == 'config' || tab == 'settings') {
    return HomeInpageTab.settings;
  }
  return HomeInpageTab.study;
}

bool _homeFocusVocab(GoRouterState state) =>
    state.uri.queryParameters['focus'] == 'vocab';

/// Primary rail pages stay mounted after the first visit. Hidden branches are
/// not laid out, so switching back does not rebuild catalogs or long lists.
StatefulShellRoute _primaryRailShell() {
  return StatefulShellRoute(
    navigatorContainerBuilder: (
      BuildContext context,
      StatefulNavigationShell navigationShell,
      List<Widget> children,
    ) {
      return RailBranchStack(
        index: navigationShell.currentIndex,
        children: children,
      );
    },
    pageBuilder: (
      BuildContext context,
      GoRouterState state,
      StatefulNavigationShell navigationShell,
    ) {
      return NoTransitionPage<void>(
        key: const ValueKey<String>('primary-rail-shell'),
        child: navigationShell,
      );
    },
    // Branch order must match [AppNavDestination.sidebarRailDestinations], then
    // footer settings — go_router branch index == rail highlight.
    branches: <StatefulShellBranch>[
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: SGRoute.home.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(
                state,
                LearningHomeScreen(
                  tab: _homeTabFromState(state),
                  focusVocab: _homeFocusVocab(state),
                ),
              );
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: SGRoute.library.route,
            name: SGRoute.library.name,
            pageBuilder: (BuildContext context, GoRouterState state) {
              final String initialView =
                  state.uri.queryParameters['view'] ?? 'list';
              final String tab = (state.uri.queryParameters['tab'] ?? '').trim();
              if (state.uri.queryParameters.isEmpty) {
                return _railPage(state, const WatchFeedScreen());
              }
              return _railPage(
                state,
                LibraryScreen(
                  initialView: _parseLibraryView(initialView),
                  selectForStudy:
                      state.uri.queryParameters['selectForStudy'] == '1',
                  initialShelfTab: switch (tab) {
                    'drama' => LibraryShelfTab.drama,
                    'english' || 'browse' || 'english-browse' =>
                      LibraryShelfTab.englishBrowse,
                    'youtube' || 'yt' => LibraryShelfTab.youtube,
                    'dub' || 'dubbing' || 'shadowing' => LibraryShelfTab.dubbing,
                    'ear' || 'ear-grind' || 'earGrind' || 'grind' =>
                      LibraryShelfTab.earGrind,
                    _ => LibraryShelfTab.bilibili,
                  },
                  initialCourseId: state.uri.queryParameters['courseId'],
                  initialEpisodeId: state.uri.queryParameters['episodeId'],
                ),
              );
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.oralCoach.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const OralHubScreen());
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: '/reading',
            pageBuilder: (BuildContext context, GoRouterState state) {
              final bool selectForStudy =
                  state.uri.queryParameters['selectForStudy'] == '1';
              return _railPage(
                state,
                selectForStudy
                    ? const ReadingHubScreen(selectForStudy: true)
                    : const ReadDoorScreen(),
              );
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: '/vocab',
            pageBuilder: (BuildContext context, GoRouterState state) {
              final String raw =
                  (state.uri.queryParameters['tab'] ?? '').trim();
              final int section = switch (raw) {
                'grammar' => 1,
                'k12' || 'textbook' || 'textbooks' || 'book' => 2,
                'intl' || 'power-up' || 'think' => 3,
                'college' || 'university' || 'cet' => 4,
                'abroad' || 'ielts' || 'toefl' => 5,
                'cambridge' || 'ket' || 'pet' || 'fce' => 6,
                _ => 0,
              };
              final int vocabTab = switch (raw) {
                'graph' || 'map' || 'roots' => 1,
                'list' || 'scene' || 'chunk' => 2,
                _ => 0,
              };
              final VocabListFilter? listFilter = switch (raw) {
                'scene' => VocabListFilter.scenes,
                'chunk' => VocabListFilter.chunks,
                _ => null,
              };
              return _railPage(
                state,
                StudyHubScreen(
                  initialSection: section,
                  initialVocabTab: vocabTab,
                  initialListFilter: listFilter,
                ),
              );
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.grammar.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const GrammarPathScreen());
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.privateTutor.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const PrivateTutorHomeScreen());
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.serialManga.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const SerialMangaHubScreen());
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.tapReading.route,
            pageBuilder: (BuildContext context, GoRouterState state) =>
                _railPage(state, const TapPictureBookShelfScreen(asModule: true)),
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.textbooks.route,
            pageBuilder: (BuildContext context, GoRouterState state) =>
                _railPage(state, const K12TextbookShelfScreen(asModule: true)),
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: '/exam',
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const ExamHomeScreen());
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: AppNavDestination.battle.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              // 游戏首屏 = 森林守卫大厅；关卡地图、弹珠台、宠物房都从这里进。
              return _railPage(state, const WgHallScreen(asModule: true));
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: SGRoute.discover.route,
            name: SGRoute.discover.name,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const CommunityScreen());
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: SGRoute.growth.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(
                state,
                GrowthScreen(
                  tab: growthHubTabFromQuery(
                    state.uri.queryParameters['tab'],
                  ),
                ),
              );
            },
            routes: <RouteBase>[
              GoRoute(
                path: 'badges',
                pageBuilder: (BuildContext context, GoRouterState state) {
                  return _railPage(state, const GrowthBadgeWallScreen());
                },
              ),
              GoRoute(
                path: 'milestones',
                pageBuilder: (BuildContext context, GoRouterState state) {
                  return _railPage(state, const LearningJourneyScreen());
                },
              ),
            ],
          ),
        ],
      ),
      StatefulShellBranch(
        routes: <RouteBase>[
          GoRoute(
            path: SGRoute.settings.route,
            pageBuilder: (BuildContext context, GoRouterState state) {
              return _railPage(state, const MineDoorScreen());
            },
            routes: <RouteBase>[
              GoRoute(
                path: 'preferences',
                pageBuilder: (BuildContext context, GoRouterState state) {
                  return _railPage(state, const SettingsScreen());
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

LibraryScreenView _parseLibraryView(String value) {
  if (value == 'import') {
    return LibraryScreenView.import;
  }
  if (value == 'detail') {
    return LibraryScreenView.detail;
  }
  return LibraryScreenView.list;
}

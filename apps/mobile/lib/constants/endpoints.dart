class Endpoints {
  Endpoints._();

  /// Compile-time default. Override with `--dart-define=API_BASE=...`
  /// Runtime override: Settings → 爱快账号 → 云端 API 地址.
  /// Production host: Guangzhou ECS `8.163.45.100` → https://acquireenglish.curlhairai.com/
  static const String baseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://acquireenglish.curlhairai.com/',
  );

  /// Ensure trailing slash for Dio path joins (`api/auth/login` etc.).
  /// Collapses accidental `//` so nginx does not 404 `/api` paths.
  static String normalizeBaseUrl(String raw) {
    final String trimmed = raw.trim();
    final String source = trimmed.isEmpty ? baseUrl : trimmed;
    final String withoutTrailing = source.replaceFirst(RegExp(r'/+$'), '');
    return '$withoutTrailing/';
  }

  static const int receiveTimeout = 15000;
  static const int connectionTimeout = 30000;

  static const String login = 'api/auth/login';
  static const String register = 'api/auth/register';
  static const String emailSend = 'api/auth/email/send';
  static const String smsSend = 'api/auth/sms/send';
  static const String smsLogin = 'api/auth/sms/login';
  static const String wechatLogin = 'api/auth/wechat/login';
  static const String me = 'api/auth/me';
  static const String phonemeHintEvents = 'api/phoneme/hints/events';
  static const String courses = 'api/courses';
  static const String courseQuizReading = 'api/course/quiz/reading';
  static const String examReadingParse = 'api/exam/reading/parse';
  static const String progress = 'api/progress';
  static const String vocab = 'api/vocab';
  static const String vocabTestStart = 'api/vocab-test/start';
  static const String vocabTestSubmit = 'api/vocab-test/submit';
  static const String vocabTestHistory = 'api/vocab-test/history';
  static const String reviewBackup = 'api/review-backup';
  static const String readingBackup = 'api/reading-backup';
  static const String wordbookBackup = 'api/wordbook-backup';
  static const String appSettingsBackup = 'api/app-settings-backup';
  static const String syncStatus = 'api/sync/status';
  static const String phrases = 'api/phrases';
  static const String preferences = 'api/preferences';
  static const String dailyFeed = 'api/feed/daily';
  static const String videoManifest = 'api/feed/video-manifest';
  static const String englishBrowseFeed = 'api/feed/english-browse';
  static const String youtubeBrowseFeed = 'api/feed/youtube-browse';
  static const String youtubeBrowseMeta = 'api/feed/youtube-browse/meta';
  static const String youtubeBrowseContribute =
      'api/feed/youtube-browse/contribute';
  static const String bilibiliSearch = 'api/feed/bilibili-search';
  static const String creatorsFollowed = 'api/creators/followed';
  static const String creatorsFollow = 'api/creators/follow';
  static const String creatorsUnfollow = 'api/creators/unfollow';
  static const String creatorsRecommended = 'api/creators/recommended';
  static const String dramaHighlights = 'api/drama/highlights';
  static const String communityFeed = 'api/community/feed';
  static const String communityPosts = 'api/community/posts';
  static const String communityLeaderboard = 'api/community/leaderboard';
  static const String communityStudyStats = 'api/community/study-stats';
  static const String communitySimilarUsers = 'api/community/similar-users';
  static const String communityHotShares = 'api/community/hot-shares';
  static const String communityHotCreators = 'api/community/hot-creators';
  static const String communityHotToday = 'api/community/hot-today';
  static const String communityContentEngage = 'api/community/content-engage';
  static const String communityMe = 'api/community/me';
  static const String communityPk = 'api/community/pk';
  static const String communityPkMine = 'api/community/pk/mine';
  static const String communityReclassifyRequests =
      'api/community/reclassify-requests';
  static const String communityExamAssets = 'api/community/exam-assets';
  static const String communityPacks = 'api/community/packs';
  static const String communityGroups = 'api/community/groups';
  static String communityPostTranscribe(int postId) =>
      'api/community/posts/$postId/transcribe';
  static const String writingGrade = 'api/writing/grade';
  static const String grammarAnalyze = 'api/grammar/analyze';
  static const String grammarGraphOutline = 'api/grammar/graph/outline';
  static const String grammarGraphKnowledge = 'api/grammar/graph/knowledge';
  static String grammarGraphChapter(int chapter) =>
      'api/grammar/graph/chapters/$chapter';
  static String grammarGraphNode(String nodeId) =>
      'api/grammar/graph/nodes/${Uri.encodeComponent(nodeId)}';
  static const String usageEvents = 'api/usage/events';
  static const String examPacks = 'api/exam/packs';
  static const String examGenerate = 'api/exam/generate';
  static const String cosmeticsBalance = 'api/cosmetics/balance';
  static const String cosmeticsEarn = 'api/cosmetics/earn';
  static const String cosmeticsCatalog = 'api/cosmetics/catalog';
  static const String cosmeticsMe = 'api/cosmetics/me';
  static const String cosmeticsPurchase = 'api/cosmetics/purchase';
  static const String cosmeticsEquip = 'api/cosmetics/equip';
  static const String learningSummary = 'api/learning/summary';
  static const String health = 'api/health';
  static const String assets = 'api/assets';
  static const String assetsSkus = 'api/assets/skus';
  static const String assetsOrders = 'api/assets/orders';
  static const String assetsConsume = 'api/assets/entitlements/consume';
  static const String commerceCatalog = 'api/commerce/catalog';
  static const String commercePayStatus = 'api/commerce/pay-status';
  static const String commerceTrialStatus = 'api/commerce/trial/status';
  static const String commerceTrialClaimWelcome =
      'api/commerce/trial/claim-welcome';
  static const String commerceTrialClaimExtend =
      'api/commerce/trial/claim-extend';
  static const String commercePoints = 'api/commerce/points';
  static const String commercePointsEarn = 'api/commerce/points/earn';
  static const String commercePointsSpend = 'api/commerce/points/spend';
  static const String commerceQuotas = 'api/commerce/quotas';
  static const String commerceQuotasConsume = 'api/commerce/quotas/consume';
  static const String commerceEntitlements = 'api/commerce/entitlements';
  static const String commerceRank = 'api/commerce/rank';
  static const String commerceRankBoard = 'api/commerce/rank/board';
  static const String commerceCheckin = 'api/commerce/checkin';
  static const String commerceArenaStatus = 'api/commerce/arena/status';
  static const String commerceArenaStart = 'api/commerce/arena/start';
  static const String commerceArenaFinish = 'api/commerce/arena/finish';
  static const String commerceEvents = 'api/commerce/events';
  static String commerceModuleAccess(String code) =>
      'api/commerce/modules/$code/access';
  static String commerceQuotaMetric(String metric) =>
      'api/commerce/quotas/$metric';
  static const String commerceFreeTrialSeeds = 'api/commerce/free-trial-seeds';
  static const String productFeedback = 'api/feedback';
  static const String productFeedbackMine = 'api/feedback/mine';
  static const String learningTasks = 'api/learning/tasks';
  static const String learningSessions = 'api/learning/sessions';
  static const String learningSceneRecognize = 'api/learning/scene-recognize';
  static const String learningPhotoCoach = 'api/learning/photo-coach';
  static const String corpusRetrieve = 'api/learning/corpus/retrieve';
  static const String learningStoryFromWords = 'api/learning/story-from-words';
  static const String learningSerialChapters = 'api/learning/serial-chapters';
  static const String learningSerialChaptersToday =
      'api/learning/serial-chapters/today';
  static const String learningSharedNovels = 'api/learning/shared-novels';
  static const String learningSharedNovelGenres =
      'api/learning/shared-novels/genres';
  static const String learningSharedNovelsEnqueue =
      'api/learning/shared-novels/enqueue';
  static const String learningWrongItems = 'api/learning/wrong-items';
  static const String learningReviews = 'api/learning/reviews';
  static const String learningReviewsDue = 'api/learning/reviews/due';
  static const String livekitToken = 'api/livekit/token';
  static const String livekitStatus = 'api/livekit/status';
  static const String oralMatchEnqueue = 'api/oral-match/enqueue';
  static const String oralMatchStatus = 'api/oral-match/status';
  static const String oralMatchLeave = 'api/oral-match/leave';
  static const String oralMatchHeartbeat = 'api/oral-match/heartbeat';
  static const String oralMatchInvites = 'api/oral-match/invites';
  static String oralMatchInviteAccept(String inviteId) =>
      'api/oral-match/invites/$inviteId/accept';
  static String oralMatchInviteCancel(String inviteId) =>
      'api/oral-match/invites/$inviteId/cancel';
  static String oralMatchMessages(String roomId) =>
      'api/oral-match/rooms/$roomId/messages';
  static String oralMatchReport(String roomId) =>
      'api/oral-match/rooms/$roomId/report';
  static const String sharedSubtitlesBilibili = 'api/shared-subtitles/bilibili';
  static const String sharedSubtitlesBilibiliList =
      'api/shared-subtitles/bilibili/list';

  /// ECS durable queue for GPU ASR + translate (Bilibili shared packs).
  static const String sharedSubtitlesJobs = 'api/shared-subtitles/jobs';

  /// EN exists, ZH missing → GPU EN→ZH only (no Whisper).
  static const String sharedSubtitlesTranslateJobs =
      'api/shared-subtitles/translate-jobs';
  static String sharedSubtitlesJob(String jobId) =>
      'api/shared-subtitles/jobs/${Uri.encodeComponent(jobId)}';
  static const String imports = 'api/imports';
  static const String importsAsset = 'api/imports/asset';
  static const String netdiskStatus = 'api/netdisk/status';
  static const String netdiskBind = 'api/netdisk/bind';
  static const String netdiskBaiduOauthStart = 'api/netdisk/baidu/oauth/start';
  static const String netdiskList = 'api/netdisk/list';
  static const String netdiskImport = 'api/netdisk/import';
  static const String netdiskImportSeries = 'api/netdisk/import-series';
  static const String netdiskActiveImportJob = 'api/netdisk/active-import-job';
  static String netdiskImportJob(String jobId) =>
      'api/netdisk/import-jobs/${Uri.encodeComponent(jobId)}';
  static String netdiskFetchOnlineSubtitles(int importId) =>
      'api/netdisk/imports/$importId/fetch-online-subtitles';
  static const String rewardsShare = 'api/rewards/share';
  static const String rewardsPoints = 'api/rewards/points';
  static const String rewardsInviteCode = 'api/rewards/invite-code';
  static const String rewardsReferralClaim = 'api/rewards/referral/claim';
  static const String foundationMediaManifest = 'api/foundation/media/manifest';
  static const String foundationMediaLookup = 'api/foundation/media/lookup';
  static const String foundationMediaUpload = 'api/foundation/media/upload';

  /// ECS-hosted A/V for any namespace (`foundation|reading|oral|course|misc`).
  static const String contentMediaManifest = 'api/content/media/manifest';
  static const String contentMediaLookup = 'api/content/media/lookup';
  static const String contentMediaUpload = 'api/content/media/upload';
  static const String videoTaxonomy = 'api/content/courses/video-taxonomy';
  static const String syllabusCatalog = 'api/syllabus/catalog';
  static const String wordbookVocabFromText = 'api/wordbooks/vocab-from-text';
  static String syllabusBook(String bookId) =>
      'api/syllabus/books/${Uri.encodeComponent(bookId)}';

  /// Curated ECS ebooks (e.g. Harry Potter text corpus). Not bundled in APK.
  static const String readingEbooksSeries = 'api/reading/ebooks/series';
  static String readingEbookBook(String docId) =>
      'api/reading/ebooks/books/${Uri.encodeComponent(docId)}';

  /// Licensed K12 textbooks on ECS (PDF + lesson MP3).
  static const String readingTextbooks = 'api/reading/textbooks';
  static String readingTextbook(String bookId) =>
      'api/reading/textbooks/${Uri.encodeComponent(bookId)}';
  static String readingTextbookAudio(String bookId, int seq) =>
      'api/reading/textbooks/${Uri.encodeComponent(bookId)}/audio/$seq';

  /// TapBook interactive picture books (PDF pipeline → word hotspots + audio).
  static const String readingTapbooks = 'api/reading/tapbooks';
  static String readingTapbook(String bookId) =>
      'api/reading/tapbooks/${Uri.encodeComponent(bookId)}';

  /// Sentence tap-to-read (EchoFlow / nce-flow H5 kernel; not TapBook).
  static const String readingNcePlayerDemo = 'api/reading/nce-player/demo';
  static const String readingNcePlayerManifest =
      'api/reading/nce-player/manifest';
  static const String readingNcePlayerCurriculum =
      'api/reading/nce-player/curriculum';
  static const String readingNceCurriculum =
      'api/reading/textbooks/curriculum/nce';

  /// Word-card film / teaching clip search (PRD 影视语境片段).
  static const String wordsClipsSearch = 'api/words/clips/search';
  static const String wordsClipsView = 'api/words/clips/view';

  /// Aliyun DashScope (Qwen Audio) TTS — voices list + speech synthesis.
  static const String readingVoices = 'api/reading/voices';
  static const String readingSpeech = 'api/reading/speech';
  static const String readingSpeechLookup = 'api/reading/speech/lookup';
  static const String readingSpeechPregen = 'api/reading/speech/pregen';
  static const String readingSpeechPack = 'api/reading/speech/pack';
  static const String readingSpeechBookPregen =
      'api/reading/speech/book-pregen';
  static const String readingSpeechBookPregenFallback =
      'api/reading/speech/book-pregen/fallback';
  static const String readingCoversEnsure = 'api/reading/covers/ensure';
  static const String readingCoversResolve = 'api/reading/covers/resolve';
  static const String readingCoversSeedClassics =
      'api/reading/covers/seed-classics';
  static const String readingIllustrationsManifest =
      'api/reading/illustrations/manifest';
  static const String pregenSentences = 'api/pregen/sentences';
  static String pregenVocab(String word) =>
      'api/pregen/vocab/${Uri.encodeComponent(word)}';
  static String pregenOralTopics(String key) =>
      'api/pregen/oral-topics/${Uri.encodeComponent(key)}';
  static const String sharedOcrBooks = 'api/shared-ocr-books';

  /// 素材指纹缓存复用（同源教材秒出课程包）。
  static const String fingerprintCacheConfig = 'api/fingerprint-cache/config';
  static const String fingerprintCacheSearch = 'api/fingerprint-cache/search';
  static const String fingerprintCacheRegister =
      'api/fingerprint-cache/register';
  static const String fingerprintCacheMyCourses =
      'api/fingerprint-cache/my-courses';
  static const String fingerprintCacheConfirmBind =
      'api/fingerprint-cache/confirm-bind';
  static String fingerprintCacheAsset(String assetId) =>
      'api/fingerprint-cache/assets/${Uri.encodeComponent(assetId)}';
  static String fingerprintCacheUploadTask(String taskId) =>
      'api/fingerprint-cache/upload-tasks/${Uri.encodeComponent(taskId)}';
  static String fingerprintCacheMyCourse(String courseId) =>
      'api/fingerprint-cache/my-courses/${Uri.encodeComponent(courseId)}';
  static String fingerprintCacheCourseDiff(String courseId) =>
      'api/fingerprint-cache/my-courses/${Uri.encodeComponent(courseId)}/diff';
  static String fingerprintCacheCourseLessons(String courseId) =>
      'api/fingerprint-cache/my-courses/${Uri.encodeComponent(courseId)}/lessons';
  static String fingerprintCacheCourseFinalize(String courseId) =>
      'api/fingerprint-cache/my-courses/${Uri.encodeComponent(courseId)}/finalize';
  static String fingerprintCacheCourseSyncPublic(String courseId) =>
      'api/fingerprint-cache/my-courses/${Uri.encodeComponent(courseId)}/sync-public';
  static String fingerprintCacheCourseShare(String courseId) =>
      'api/fingerprint-cache/my-courses/${Uri.encodeComponent(courseId)}/share';
  static const String fingerprintCacheNotifications =
      'api/fingerprint-cache/notifications';
  static const String fingerprintCacheNotificationsAck =
      'api/fingerprint-cache/notifications/ack';

  // ---- 单词闪卡（收藏池 / 成卡 / 判分）----
  static const String flashcardPool = 'api/flashcards/pool';
  static String flashcardPoolItem(String id) =>
      'api/flashcards/pool/${Uri.encodeComponent(id)}';
  static const String flashcards = 'api/flashcards';
  static const String flashcardQuota = 'api/flashcards/quota';
  static String flashcardCard(String id) =>
      'api/flashcards/${Uri.encodeComponent(id)}';
  static String flashcardAttempt(String id) =>
      'api/flashcards/${Uri.encodeComponent(id)}/attempt';
  static String flashcardIllustrate(String id) =>
      'api/flashcards/${Uri.encodeComponent(id)}/illustrate';

  /// Kept for Dio header compatibility; AcquireEnglish API ignores it.
  static const String apiKey = '';
}

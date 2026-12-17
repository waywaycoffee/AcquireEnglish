import '../../words/presentation/syllabus_books_provider.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../phrases/domain/chunk_course.dart';
import '../../phrases/data/chunk_library.dart';
import '../../phrases/presentation/chunk_studio.dart';
import '../../word_guard/presentation/game_speech.dart';
import '../../shared/data/aliyun_speech_service.dart';
import '../domain/photo_scene.dart';
import '../domain/photo_album.dart';
import '../domain/photo_cut.dart';
import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants/endpoints.dart';
import '../../../data/repository/network_repository.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/scene_word_recognizer.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/mia_speech.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/domain/scene_word_label.dart';
import '../../digital_human/domain/scene_word_label_layout.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../digital_human/presentation/widgets/companion_dh_face.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../membership/presentation/pro_member_badge.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../digital_human/data/companion_voice.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/word_lookup_popup.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../../words/domain/scene_memory_rules.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/photo_coach_line.dart';
import '../domain/photo_lesson.dart';
import '../../reading/presentation/reading_companion_screen.dart';
import '../domain/tutor_focus_material.dart';
import 'companion_course_chrome.dart';

part 'photo_scene_lab.dart';

/// 拍照识词 under tutor IA — scenic 互动识词课 lobby (approved photo-tutor-course).
/// Same persona / explain style as 伴学 · 数字人 — not a free-chat side door.
class AiTutorPhotoChatScreen extends ConsumerStatefulWidget {
  const AiTutorPhotoChatScreen({super.key});

  @override
  ConsumerState<AiTutorPhotoChatScreen> createState() =>
      _AiTutorPhotoChatScreenState();
}

class _AiTutorPhotoChatScreenState
    extends ConsumerState<AiTutorPhotoChatScreen> {
  String? _imagePath;
  List<SceneWordLabel> _labels = const <SceneWordLabel>[];
  final Set<String> _saved = <String>{};
  bool _busy = false;
  String _status = '';

  // 拍照页也是"老师在现场"的场景：识别完成必须开口，嘴型跟着真实音频走。
  // 这里的状态机与 guided_lesson_layer 的 _beginDigitalMouth 同一套节奏，
  // 只是那份是 State 私有方法，无法跨页面复用，所以在页面里再放一份。
  bool _speaking = false;
  CoachViseme _mouth = CoachViseme.closed;
  CoachAnimationTimeline? _mouthTimeline;
  DateTime? _mouthClock;
  Timer? _mouthTicker;
  String? _mouthText;
  bool _mouthAwaitingAudio = false;
  bool _mouthRebased = false;
  int _speakGen = 0;
  final _speech = MiaSpeech();

  /// 0..1 while recognizing / preparing course; null = hide bar.
  double? _progress;
  int _freeUsed = 0;
  static const int _freeQuota = 3;
  String? _photoSessionId;

  final Map<String, Future<String?>> _wordLessons = <String, Future<String?>>{};
  List<PhotoCoachLine> _coachLines = const <PhotoCoachLine>[];

  @override
  void initState() {
    super.initState();
    unawaited(MiaDictionary.warm());
    unawaited(_restoreTodayQuota());
  }

  @override
  void dispose() {
    _mouthTicker?.cancel();
    _speakGen++;
    _speech.stop();
    super.dispose();
  }

  String get _todayKey => reviewDayKey(DateTime.now());

  String get _quotaPrefsKey => 'photo_tutor_free_used_$_todayKey';

  Future<void> _restoreTodayQuota() async {
    int used = 0;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      used = prefs.getInt(_quotaPrefsKey) ?? 0;
    } catch (_) {}
    // Also recover from already-saved photo favorites today (covers upgrades /
    // process kills before prefs flush).
    final Set<String> shotKeys = <String>{};
    for (final WordEntry entry in ref.read(wordBookProvider)) {
      if (!entry.favorite) continue;
      final int? ms = entry.collectedAtMs;
      if (ms == null) continue;
      if (reviewDayKey(DateTime.fromMillisecondsSinceEpoch(ms).toLocal()) !=
          _todayKey) {
        continue;
      }
      for (final WordOccurrence o in entry.occurrences) {
        if (!isPhotoOcrOccurrence(o)) continue;
        shotKeys.add(photoOcrShotKey(entry, o));
      }
    }
    used = used < shotKeys.length ? shotKeys.length : used;
    used = used.clamp(0, _freeQuota);
    if (!mounted) return;
    setState(() => _freeUsed = used);
  }

  Future<void> _persistTodayQuota(int used) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_quotaPrefsKey, used.clamp(0, _freeQuota));
    } catch (_) {}
  }

  String _episodeIdForSession() {
    final String session = (_photoSessionId ?? '').trim();
    if (session.isEmpty) {
      return 'photo_tutor:$_todayKey';
    }
    return 'photo_tutor:$_todayKey:$session';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: CompanionCourseTokens.text),
        ),
        backgroundColor: CompanionCourseTokens.cardSolid,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  bool get _quotaUnlimited {
    final String? membership =
        ref.read(userAssetsProvider).asData?.value?.activeMembership;
    return isProMembership(membership);
  }

  Future<bool> _ensurePhotoQuota() async {
    if (ref.read(authSessionProvider).isLoggedIn) return true;
    if (_quotaUnlimited) return true;
    if (_freeUsed < _freeQuota) return true;
    if (!mounted) return false;
    final bool? goMembership = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: CompanionCourseTokens.cardSolid,
        title: const Text(
          '今日免费识词已用完',
          style: TextStyle(color: CompanionCourseTokens.text),
        ),
        content: Text(
          '免费额度 $_freeQuota 次/天已用尽。开通会员后可继续拍照认物。',
          style: const TextStyle(color: CompanionCourseTokens.muted),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('知道了'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              '去开通',
              style: TextStyle(color: CompanionCourseTokens.cyan),
            ),
          ),
        ],
      ),
    );
    if (goMembership == true && mounted) {
      unawaited(context.push('/membership'));
    }
    return false;
  }

  bool _isInWordbook(String word) {
    final String lemma = normalizeWord(word);
    if (lemma.isEmpty) return false;
    return ref
        .read(wordBookProvider)
        .any((WordEntry e) => e.favorite && e.word == lemma);
  }

  bool _collectPhotoWordQuiet(SceneWordLabel label) {
    final String lemma = normalizeWord(label.word);
    if (lemma.isEmpty) return false;
    final String session = (_photoSessionId ?? '').trim();
    final String sessionPart = session.isEmpty ? lemma : session;
    return ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: lemma,
          episodeId: _episodeIdForSession(),
          course: '拍照识词',
          episode: '互动识词课',
          time: DateTime.now().toIso8601String(),
          lineKey:
              'photo:$sessionPart:$lemma:${DateTime.now().millisecondsSinceEpoch}',
          sentence: 'I can see a $lemma in this photo.',
          chinese: label.chinese,
          generatedDefinition: label.chinese.isEmpty
              ? null
              : '${label.phonetic.isEmpty ? '' : '${label.phonetic} · '}${label.chinese}',
        );
  }

  void _collectPhotoWord(SceneWordLabel label) {
    final String lemma = normalizeWord(label.word);
    if (lemma.isEmpty) return;
    final bool already = _isInWordbook(lemma);
    final bool ok = _collectPhotoWordQuiet(label);
    if (!mounted) return;
    if (!ok) {
      _toast('无法收藏「$lemma」');
      return;
    }
    setState(() => _saved.add(label.word));
    if (ref.read(authSessionProvider).isLoggedIn) {
      unawaited(_wordLesson(lemma, ref.read(coachExplainStyleProvider)));
    }
    _toast(already ? '已在生词本：$lemma（已保留开课）' : '已收藏「$lemma」到生词本');
  }

  void _toggleRetainWord(SceneWordLabel label) {
    final String key = label.word;
    if (_saved.contains(key)) {
      setState(() => _saved.remove(key));
      return;
    }
    _collectPhotoWord(label);
  }

  void _openWordCard(SceneWordLabel label) {
    final String lemma = normalizeWord(label.word);
    if (lemma.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black38,
      builder: (BuildContext ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 48,
          ),
          child: WordLookupPopupCard(
            rawWord: lemma,
            contextSentence: 'I can see a $lemma in this photo.',
            fallbackDefinitionCn: label.chinese.isEmpty ? null : label.chinese,
            onClose: () => Navigator.of(ctx).pop(),
            onFavorite: (String? def) {
              final String gloss = (def ?? label.chinese).trim();
              final SceneWordLabel enriched = label.copyWith(
                chinese: gloss.isEmpty ? label.chinese : gloss,
              );
              _collectPhotoWord(enriched);
            },
          ),
        );
      },
    );
  }

  List<String> _focusWords() {
    return _saved
        .map(normalizeWord)
        .where((String word) => word.isNotEmpty)
        .toSet()
        .take(12)
        .toList();
  }

  String _lessonExtra(List<String> focus, CoachExplainStyle style) {
    final String joined = focus.join(', ');
    final String coach = _coachLines
        .map(
          (PhotoCoachLine line) =>
              'EN: ${line.en}\nZH: ${line.zh}\nASK: ${line.ask}',
        )
        .join('\n');
    final String body = style.speaksChinese
        ? '拍照识物词精讲，保留词：$joined。请覆盖全部保留词（不要只讲其中一个），'
              '结合眼前场景讲词根/用法与语法现象，并各给一句可跟读例句。'
              '课程须含：1) 一次「用自己的话说」自由表达（type=quiz_express，mic_state=on，'
              'score_mode=express）：旁白明确提示学员可试着说英语、说得不地道没关系、'
              '不会的部分可用中文代替，老师会纠正并给出地道英文；'
              '2) 跟读；3) 四选一；4) 中译英。讲解风格：中教·中英夹杂。'
        : 'Photo vocabulary lesson. Retained words: $joined. '
              'Cover EVERY retained word (do not teach only one). '
              'Explain roots/usage/grammar from the scene and give one '
              'shadowable English example per word. Must include: '
              '1) one free-expression turn (type=quiz_express, mic_state=on, '
              'score_mode=express) whose narration explicitly invites the '
              'learner to try English in their own words, says awkward English '
              'is fine, Chinese is OK for gaps, and the teacher will rewrite '
              'idiomatically; 2) shadowing; 3) multiple-choice; 4) CN→EN '
              'translate. Teacher style: pure foreign teacher — English-only '
              'narration, board, and prompts.';
    if (coach.isEmpty) return body;
    return '已审语料句，开课必须沿用这些句子，不要另写一句：\n$coach\n$body';
  }

  LearnLoopClient _lessonClient() => LearnLoopClient(
    // Shared client renews a 401 once. A private Dio kept the stale bearer
    // and the photo lesson calls failed without ever hitting /auth/refresh.
    dio: ref.read(networkRepositoryProvider),
    apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
    authToken: ref.read(authSessionProvider).accessToken,
  );

  Future<String?> _wordLesson(String word, CoachExplainStyle style) {
    final String key = '${style.storageValue}:$word';
    return _wordLessons.putIfAbsent(key, () async {
      try {
        final List<String> focus = <String>[word];
        final Map<String, dynamic> lesson = await _lessonClient()
            .createBasicLesson(
              materialType: 'photo_part',
              materialId: '${_photoSessionId ?? 'photo'}:$word',
              words: focus,
              extraContext: _lessonExtra(focus, style),
              withTts: false,
              explainStyle: style.storageValue,
            );
        final String id = '${lesson['script_id'] ?? ''}'.trim();
        if (id.isNotEmpty && lesson['source'] != 'fallback') return id;
      } on DioException catch (error) {
        if (error.response?.statusCode == 401) rethrow;
      } catch (_) {}
      return null;
    });
  }

  /// 老师开口：音频播多久，嘴型就动多久。
  Future<void> _sayTeacherLine(String text) async {
    final String spoken = text.trim();
    if (spoken.isEmpty || _speaking) return;
    final int gen = ++_speakGen;
    setState(() {
      _speaking = true;
      _mouth = CoachViseme.closed;
    });
    _speech.prepare(spoken);
    _beginMouth(spoken);
    try {
      final settings = ref.read(learningSettingsProvider);
      final audio = await companionVoice.resolve(settings, spoken);
      if (!mounted || gen != _speakGen ||
          ref.read(learningSettingsProvider).selectedDigitalHuman.id !=
              settings.selectedDigitalHuman.id) return;
      await ref.read(wordPronunciationServiceProvider).playRecordingOnly(
        spoken,
        recordedUrl: audio,
        onAudioDuration: (duration) {
          if (mounted && gen == _speakGen) _rebaseMouthToDuration(duration);
        },
        onAudioPosition: (position) {
          if (mounted && gen == _speakGen) _onAudioPosition(position);
        },
      );
    } catch (_) {
      if (mounted && gen == _speakGen) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('老师语音暂不可用，请稍后重试')),
        );
      }
    } finally {
      if (gen == _speakGen) {
        _endMouth();
        if (mounted) setState(() => _speaking = false);
      }
    }
  }

  void _beginMouth(String text) {
    final String speak = text.trim();
    if (speak.isEmpty) return;
    final Duration dur = Duration(
      milliseconds: (speak.length * 55).clamp(800, 12000),
    );
    _mouthTimeline = CoachAnimationTimeline.estimate(speak, dur);
    _mouthText = speak;
    _mouthAwaitingAudio = true;
    _mouthClock = null;
    _mouthRebased = false;
    _mouthTicker?.cancel();
  }

  void _armMouthClock() {
    if (!mounted || _mouthTimeline == null) return;
    _mouthAwaitingAudio = false;
    _mouthClock = DateTime.now();
    _mouthTicker?.cancel();
    _mouthTicker = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final DateTime? clock = _mouthClock;
      final CoachAnimationTimeline? tl = _mouthTimeline;
      if (!mounted || tl == null || clock == null) return;
      final CoachViseme next = tl.mouthAt(
        DateTime.now().difference(clock),
        playing: true,
      );
      if (next != _mouth) {
        setState(() => _mouth = next);
      }
    });
  }

  void _rebaseMouthToDuration(Duration audioDuration) {
    final String? text = _mouthText;
    if (text == null || audioDuration <= Duration.zero || _mouthRebased) return;
    _speech.duration(audioDuration);
    _mouthRebased = true;
    _mouthTimeline = CoachAnimationTimeline.estimate(text, audioDuration);
    _armMouthClock();
  }

  void _onAudioPosition(Duration pos) {
    _speech.position(pos);
    if (_mouthAwaitingAudio && pos > Duration.zero) _armMouthClock();
    final CoachAnimationTimeline? tl = _mouthTimeline;
    final DateTime? clock = _mouthClock;
    if (tl == null || clock == null || pos <= Duration.zero) return;
    final int elapsed = DateTime.now().difference(clock).inMilliseconds;
    if (elapsed < 200) return;
    tl.resync(actualMs: pos.inMilliseconds, elapsedMs: elapsed);
  }

  void _endMouth() {
    _speech.stop();
    _mouthTicker?.cancel();
    _mouthTicker = null;
    _mouthTimeline = null;
    _mouthClock = null;
    _mouthText = null;
    _mouthAwaitingAudio = false;
    _mouthRebased = false;
    if (!mounted) {
      _mouth = CoachViseme.closed;
      return;
    }
    if (_mouth != CoachViseme.closed) {
      setState(() => _mouth = CoachViseme.closed);
    }
  }

  bool _inPhotoLesson = false;

  Future<void> _openLab({bool album=false})async{
    if(_busy)return;
    final account=ref.read(studyAccountProvider);
    _speakGen++;
    _endMouth();
    setState(()=>_speaking=false);
    await ref.read(wordPronunciationServiceProvider).stop();
    if(!mounted)return;
    final shot=album?await Navigator.push<AlbumShot>(context,MaterialPageRoute<AlbumShot>(builder:(_)=>_AlbumView(account))):null;
    if(!mounted||account!=ref.read(studyAccountProvider)||(album&&shot==null))return;
    final path=shot?.path??_imagePath;
    if(path==null)return;
    final labels=shot?.labels??_labels;
    if(labels.isEmpty)return;
    final hunt=await Navigator.push<String>(context,MaterialPageRoute<String>(builder:(_)=>PhotoSceneLab(path:path,labels:labels,account:account,archived:album)));
    if(mounted&&hunt!=null&&account==ref.read(studyAccountProvider))await _pick(ImageSource.camera,hunt:hunt);
  }

  Future<void> _openPhotoLesson() async {
    if (_inPhotoLesson || _busy || _imagePath == null) return;
    final words = [..._focusWords(), ..._labels.map((e) => e.word)]
        .map((w) => w.trim().toLowerCase())
        .where((w) => RegExp(r"^[a-z][a-z '-]{0,40}$").hasMatch(w))
        .toSet().take(3).toList();
    if (words.isEmpty) {
      _toast('请换个角度再拍一次');
      return;
    }
    final hazard=cautiousPhoto(_labels.map((l)=>l.word));
    final matches=photoMatches(ref.read(chunkLibraryProvider),[words.first]);
    final first=matches.firstOrNull;
    final plan=PhotoLesson(_imagePath!,words,()=>_coachLines,sense:hazard||first==null?null:nextSceneExample(first,ref.read(studyAccountProvider)),hazard:hazard);
    _inPhotoLesson = true;
    _speakGen++;
    _endMouth();
    setState(() => _speaking = false);
    try {
      await ref.read(wordPronunciationServiceProvider).stop();
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ReadingCompanionScreen(
          materialId: 'photo-$_photoSessionId',
          source: 'Mia 看图聊',
          chunkText: words.join(', '),
          conversation: true,
          photoLesson: plan,
        ),
      ));
    } finally {
      _inPhotoLesson = false;
    }
  }

  Future<void> _speakFromPhotoCoach(List<SceneWordLabel> labels) async {
    final session = _photoSessionId;
    final List<String> words = labels
        .map((SceneWordLabel label) => label.word.trim())
        .where((String word) => word.isNotEmpty)
        .take(4)
        .toList(growable: false);
    List<PhotoCoachLine> lines = const <PhotoCoachLine>[];
    if (ref.read(authSessionProvider).isLoggedIn && words.isNotEmpty) {
      try {
        final Response<dynamic> response = await ref
            .read(networkRepositoryProvider)
            .post(
              Endpoints.learningPhotoCoach,
              data: <String, dynamic>{
                'words': words,
                'source': 'bbc',
                'level': '初中',
                'limit': 4,
                'allow_cross_source': true,
                'allow_llm': false,
              },
              options: Options(
                sendTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 6),
              ),
            );
        lines = PhotoCoachLine.parseList(response.data);
      } catch (_) {
        lines = const <PhotoCoachLine>[];
      }
    }
    if (!mounted || session != _photoSessionId) return;
    if (lines.isNotEmpty) {
      setState(() => _coachLines = lines);
    }
    if (_inPhotoLesson || ModalRoute.of(context)?.isCurrent != true) return;
    final bool speaksChinese = ref.read(coachExplainStyleProvider).speaksChinese;
    final String spoken = PhotoCoachLine.spokenLine(
      lines,
      speaksChinese: speaksChinese,
    );
    await _sayTeacherLine(
      spoken.isNotEmpty ? spoken : _teacherLineForPhoto(labels),
    );
  }

  /// 识别完先说一句，把词名念出来；没说词就是"什么也没看到"。
  String _teacherLineForPhoto(List<SceneWordLabel> words) {
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    final List<String> names = words
        .map((SceneWordLabel w) => w.word.trim())
        .where((String w) => w.isNotEmpty)
        .take(3)
        .toList(growable: false);
    if (names.isEmpty) {
      return style.speaksChinese
          ? '这张照片我没有看清，换个角度再拍一次吧。'
          : 'I could not read this photo clearly. Try another angle.';
    }
    final String sep = style.speaksChinese ? '、' : ', ';
    final String tail = style.speaksChinese ? '和' : ' and ';
    final String joined = names.length == 1
        ? names.first
        : '${names.take(names.length - 1).join(sep)}$tail${names.last}';
    return style.speaksChinese
        ? '我看到 $joined。点一下单词看卡片，收藏好就可以开课。'
        : 'I can see $joined. Tap a word to look it up, then star the ones you want to learn.';
  }

  void _kickPrefetch() {
    if (!ref.read(authSessionProvider).isLoggedIn) return;
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    for (final String word in _focusWords()) {
      unawaited(_wordLesson(word, style));
    }
  }

  Future<void> _pick(ImageSource source,{String? hunt}) async {
    if (_busy) return;
    if (!await _ensurePhotoQuota()) return;
    // Keep the lobby tappable until the system picker actually opens; only
    // mark busy after a shot is chosen (or recognition starts).
    XFile? shot;
    try {
      shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 88,
        preferredCameraDevice: CameraDevice.rear,
      );
    } catch (error) {
      if (mounted) {
        _toast(
          source == ImageSource.camera
              ? '无法打开相机，请在系统设置中允许相机权限后重试'
              : '无法打开相册，请检查相册权限后重试',
        );
      }
      return;
    }
    if (shot == null) return;
    if (!mounted) return;
    final String shotPath = shot.path;
    setState(() {
      _busy = true;
      _imagePath = shotPath;
      _labels = const <SceneWordLabel>[];
      _saved.clear();
      _photoSessionId =
          DateTime.now().millisecondsSinceEpoch.toRadixString(36);
      _wordLessons.clear();
      _coachLines = const <PhotoCoachLine>[];
      _progress = 0.28;
      _status = '正在上传并识别画面…';
    });
    try {
      final LearningSettingsState settings = ref.read(learningSettingsProvider);
      final SceneWordRecognizer recognizer = ref.read(
        sceneWordRecognizerProvider,
      );
      List<SceneWordLabel> labels = const <SceneWordLabel>[];
      String status = '';

      final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
      List<SceneWordLabel> quickLabels = const <SceneWordLabel>[];
      List<SceneWordLabel> refined = const <SceneWordLabel>[];
      List<SceneWordLabel> mergedLabels() => <String, SceneWordLabel>{
        // A completed refinement supersedes tentative local predictions.
        for (final SceneWordLabel label in refined.isEmpty ? quickLabels : refined)
          normalizeWord(label.word): label,
        for (final label in quickLabels)
          if (cautiousPhoto([label.word])) normalizeWord(label.word): label,
      }.values.toList(growable: false);

      void publishLabels() {
        final List<SceneWordLabel> ready = mergedLabels();
        if (!mounted || ready.isEmpty) return;
        setState(() {
          _labels = ready;
          _status = '已找到 ${ready.length} 个词 · 正在补充更多词…';
        });
      }

      // Always keep up to 8 on-device labels so cloud failure never collapses
      // a logged-in session to the old "quick 3" ceiling.
      final Future<List<SceneWordLabel>> local = recognizer
          .recognize(
            shotPath,
            settings: settings,
            limit: 8,
            offlineOnly: loggedIn,
          )
          .then((List<SceneWordLabel> result) {
            quickLabels = result;
            publishLabels();
            return result;
          })
          .catchError((Object _) => const <SceneWordLabel>[]);
      bool cloudQuotaExhausted = false;
      if (loggedIn) {
        try {
          refined = await recognizer.refineWithCloud(
            shotPath,
            settings: settings,
            serverOnly: true,
          );
          publishLabels();
        } on ScenePhotoQuotaExhausted {
          cloudQuotaExhausted = true;
        } catch (_) {
          // Keep on-device labels; refine is best-effort.
        }
      }
      await local;
      if (!mounted) return;
      labels = mergedLabels();
      status = labels.isEmpty
          ? '没有识别到可学的词，换个角度再拍一次'
          : '已识别 ${labels.length} 个词 · 点词看详卡，点★收藏开课';
      if (cloudQuotaExhausted) {
        status = labels.isEmpty
            ? '今日云端识词额度已用完，本机未识别到可学的词'
            : '今日云端识词额度已用完 · 已显示本机识别结果';
      }
      final bool countTowardQuota =
          !loggedIn && labels.isNotEmpty && !_quotaUnlimited;
      final int nextUsed = countTowardQuota
          ? (_freeUsed + 1).clamp(0, _freeQuota)
          : _freeUsed;
      setState(() {
        _labels = labels;
        _freeUsed = nextUsed;
        _status = status;
        _busy = false;
        _progress = labels.isEmpty ? null : 1.0;
      });
      if(countTowardQuota)unawaited(_persistTodayQuota(nextUsed));
      if(hunt!=null){
        final found=labels.any((l)=>objectKey(l.word)==hunt);
        await showDialog<void>(context:context,builder:(d)=>AlertDialog(title:Text(found?'寻宝成功！':'还没认出 $hunt'),content:Text(found?'You found the $hunt!':'识别结果可能不准。和家长确认一下，或换个角度再拍。'),actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('看照片'))]));
        if(!mounted)return;
      }

      if (labels.isNotEmpty) {
        unawaited(_speakFromPhotoCoach(labels));
        _kickPrefetch();
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (mounted && _progress == 1.0 && !_busy) {
            setState(() => _progress = null);
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _status = '';
        });
        _toast('识别失败，请检查网络后重试');
      }
    }
  }

  Future<void> _startEtymology() async {
    if (_busy) return;
    final List<String> focus = _focusWords();
    if (focus.isEmpty) {
      _toast('请先收藏想学习的单词');
      return;
    }
    final String materialId = _photoSessionId ?? focus.join('+');
    final CoachExplainStyle style = ref.read(coachExplainStyleProvider);
    final String extra = _lessonExtra(focus, style);

    setState(() {
      _busy = true;
      _progress = 0.12;
      _status = '准备互动课课件…';
    });

    String? scriptId;
    String? prepError;
    final bool loggedIn = ref.read(authSessionProvider).isLoggedIn;
    if (loggedIn) {
      try {
        final List<String?> parts = List<String?>.filled(focus.length, null);
        for (int index = 0; index < focus.length; index++) {
          parts[index] = await _wordLesson(focus[index], style);
          if (!mounted) return;
          setState(() {
            _progress = 0.12 + (0.7 * (index + 1) / focus.length);
            _status = '准备课件 ${index + 1}/${focus.length}…';
          });
        }
        if (parts.every((String? id) => id != null)) {
          if (mounted) {
            setState(() {
              _progress = 0.88;
              _status = '组装互动课…';
            });
          }
          final Map<String, dynamic> lesson = await _lessonClient()
              .createBasicLesson(
                materialType: 'word',
                materialId: materialId,
                words: focus,
                partLessonIds: parts.cast<String>(),
                extraContext: extra,
                withTts: false,
                explainStyle: style.storageValue,
              );
          scriptId = '${lesson['script_id'] ?? ''}'.trim();
          if (scriptId.isEmpty) prepError = '课件组装失败，请再次点击开课重试';
        } else {
          final List<String> failed = <String>[];
          for (int index = 0; index < focus.length; index++) {
            if (parts[index] == null) {
              failed.add(focus[index]);
              unawaited(
                _wordLessons.remove('${style.storageValue}:${focus[index]}'),
              );
            }
          }
          prepError = '${failed.join('、')} 的课件未就绪，再次开课只重试这些词';
        }
      } on DioException catch (error) {
        prepError = error.response?.statusCode == 401
            ? '登录已失效，请重新登录后再开课'
            : '课件组装失败，请再次点击开课重试';
      } catch (_) {
        prepError = '课件组装失败，请再次点击开课重试';
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
      _status = prepError ?? '';
    });
    if (prepError != null) {
      _toast(prepError);
      return;
    }

    await showGuidedLessonLayer(
      context,
      materialType: 'word',
      materialId: materialId,
      words: focus,
      extraContext: extra,
      scriptId: (scriptId != null && scriptId.isNotEmpty) ? scriptId : null,
      preferGenerated: scriptId == null || scriptId.isEmpty,
    );
  }

  @override
  Widget build(BuildContext context) =>
      CoachSurface(child: _buildCoachScreen(context));

  Widget _buildCoachScreen(BuildContext context) {
    final LearningSettingsState settings = ref.watch(learningSettingsProvider);
    final DigitalHumanPersona persona = settings.selectedDigitalHuman;
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final String? membership = ref.watch(
      userAssetsProvider.select(
        (async) => (async.asData?.value?.activeMembership ?? '').trim(),
      ),
    );
    final bool quotaUnlimited = isProMembership(membership);
    final bool loggedIn = ref.watch(authSessionProvider).isLoggedIn;
    final String personaName = tutorPersonaDisplayName(
      persona.id,
      persona.displayName,
    );
    final bool hasWords = _labels.isNotEmpty;
    final bool useCartoon =
        settings.cartoonDigitalHuman && persona.hasMotionAtlas;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final CoachViseme mouthViseme = !_speaking
        ? CoachViseme.closed
        : (_mouthTimeline != null ? _mouth : CoachViseme.open);
    final CompanionDhFace teacherFace = CompanionDhFace(
      speech: _speech,
      persona: persona,
      motion: _speaking
          ? CoachMotion.speaking
          : (_busy ? CoachMotion.thinking : CoachMotion.idle),
      viseme: mouthViseme,
      cartoonEnabled: useCartoon,
      // 弱动画机型只降幅，不整块关掉（关掉会读成静态照片）。
      motionScale: reduceMotion ? 0.35 : 1,
      blinkIntervalMin: reduceMotion
          ? const Duration(milliseconds: 6000)
          : const Duration(milliseconds: 3500),
      blinkIntervalMax: reduceMotion
          ? const Duration(milliseconds: 9000)
          : const Duration(milliseconds: 6500),
      // 72px 圆里光流中割帧会读成整脸闪一下，与精讲层同一处理。
      frameCrossfade: true,
      useMidFrames: false,
    );

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: const Color(0xFF1A1240),
      body: CompanionScenicShell(
        showBottomBrand: false,
        topBar: Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/ai-tutor');
                  }
                },
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 18,
                  color: CompanionCourseTokens.text,
                ),
              ),
              if(MediaQuery.sizeOf(context).width>380)const CompanionTopLogoBadge(),
              IconButton(tooltip:'实景回忆册',icon:const Icon(Icons.photo_library_outlined),onPressed:_busy?null:()=>_openLab(album:true)),
              const Spacer(),
              Text(
                quotaUnlimited
                    ? '会员不限次'
                    : loggedIn
                        ? '云端识词 $_freeQuota 次/天'
                        : '今日 $_freeUsed/$_freeQuota',
                style: const TextStyle(
                  color: CompanionCourseTokens.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        // Dense single-screen lobby: DH + photo + chips + sticky CTA.
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: CompanionCircularStage(
                  fullBody: persona.id == 'mia' && !reduceMotion,
                  // 72 → 104：72px 上口型和表情差异看不出来，说话像"没动"。
                  diameter:
                      MediaQuery.sizeOf(context).height >= 720 ? 104 : 88,
                  captionGap: 5,
                  ringWidth: 3,
                  caption: _speaking
                      ? '老师讲解中'
                      : hasWords
                          ? '老师准备好了'
                          : (teacherFace.usesInternalMotion
                              ? '$personaName · 伴读数字人'
                              : (useCartoon
                                  ? '$personaName · 数字人'
                                  : '$personaName · 伴学老师')),
                  child: teacherFace,
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: CompanionGlassCard(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Text(
                            '互动识词课',
                            style: TextStyle(
                              color: CompanionCourseTokens.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: CompanionCourseTokens.pill,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: CompanionCourseTokens.cyan
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                            child: const Text(
                              '认物 → 精讲 → 跟读',
                              style: TextStyle(
                                color: CompanionCourseTokens.cyan,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: _PhotoStage(
                          imagePath: _imagePath,
                          labels: _labels,
                          saved: _saved,
                          // Lesson prep progress runs on the green CTA; keep
                          // the photo overlay only for OCR before words exist.
                          busy: _busy && !hasWords,
                          progress: hasWords ? null : _progress,
                          status: hasWords ? '' : _status,
                          isInWordbook: _isInWordbook,
                          onOpenWord: _openWordCard,
                          onToggle: _toggleRetainWord,
                          onCamera: () => unawaited(_pick(ImageSource.camera)),
                          onGallery: () =>
                              unawaited(_pick(ImageSource.gallery)),
                          fill: true,
                        ),
                      ),
                      // OCR-only status (no green CTA yet). Lesson prep progress
                      // lives on CompanionLimeButton below.
                      if (!hasWords &&
                          (_status.isNotEmpty || _progress != null)) ...<Widget>[
                        const SizedBox(height: 6),
                        if (_progress != null) ...<Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: (_progress! <= 0 || _progress! >= 1)
                                  ? null
                                  : _progress,
                              minHeight: 6,
                              backgroundColor: CompanionCourseTokens.pill,
                              color: CompanionCourseTokens.cyan,
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        if (_status.isNotEmpty)
                          Text(
                            _status,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: CompanionCourseTokens.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                      if (hasWords) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          '点词看详卡 · 点★筛选收藏后开课',
                          style: TextStyle(
                            color: CompanionCourseTokens.muted
                                .withValues(alpha: 0.95),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 34,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: <Widget>[
                              for (final SceneWordLabel label in _labels)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: _WordCollectChip(
                                    word: label.word,
                                    selected: _saved.contains(label.word),
                                    onTap: () => _openWordCard(label),
                                    onToggleFavorite: () =>
                                        _toggleRetainWord(label),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: _TeacherStylePill(
                                label: '中教',
                                selected:
                                    style == CoachExplainStyle.zhTeacher,
                                onTap: () {
                                  unawaited(
                                    ref
                                        .read(
                                          coachExplainStyleProvider.notifier,
                                        )
                                        .setStyle(
                                          CoachExplainStyle.zhTeacher,
                                        ),
                                  );
                                  _kickPrefetch();
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _TeacherStylePill(
                                label: '外教',
                                selected:
                                    style == CoachExplainStyle.enTeacher,
                                onTap: () {
                                  unawaited(
                                    ref
                                        .read(
                                          coachExplainStyleProvider.notifier,
                                        )
                                        .setStyle(
                                          CoachExplainStyle.enTeacher,
                                        ),
                                  );
                                  _kickPrefetch();
                                },
                              ),
                            ),
                          ],
                        ),
                      ] else ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          '拍桌面 / 文具 / 路牌，老师带你认物精讲',
                          style: TextStyle(
                            color: CompanionCourseTokens.muted
                                .withValues(alpha: 0.95),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (hasWords) ...<Widget>[
                const SizedBox(height: 8),
                if (!_busy)
                  Row(children:[
                    Expanded(child:FilledButton.icon(onPressed:()=>_openLab(),icon:const Icon(Icons.auto_awesome,size:17),label:const Text('实景英语'))),
                    Expanded(child:TextButton(onPressed:_openPhotoLesson,child:const Text('Mia 看图聊 · 3 轮'))),
                  ]),
                CompanionLimeButton(
                  label: (_busy && _status.isNotEmpty)
                      ? _status
                      : '★ 开始互动课',
                  dense: true,
                  progress: _busy ? (_progress ?? 0) : null,
                  onPressed:
                      _busy ? null : () => unawaited(_startEtymology()),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoStage extends StatelessWidget {
  const _PhotoStage({
    required this.imagePath,
    required this.labels,
    required this.saved,
    required this.busy,
    required this.isInWordbook,
    required this.onOpenWord,
    required this.onToggle,
    required this.onCamera,
    required this.onGallery,
    this.progress,
    this.status = '',
    this.fill = false,
  });

  final String? imagePath;
  final List<SceneWordLabel> labels;
  final Set<String> saved;
  final bool busy;
  final double? progress;
  final String status;
  final bool Function(String word) isInWordbook;
  final void Function(SceneWordLabel label) onOpenWord;
  final void Function(SceneWordLabel label) onToggle;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final Widget stage = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: CompanionCourseTokens.pill,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Size canvas = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            final List<PlacedSceneWordLabel> placed =
                imagePath != null && labels.isNotEmpty
                ? layoutSceneWordLabels(
                    labels: labels
                        .where(
                          (SceneWordLabel label) => label.source != 'local',
                        )
                        .toList(growable: false),
                    canvasSize: canvas,
                    measure: _measurePhotoChatChip,
                    gap: 6,
                    padding: const EdgeInsetsLike(8, 8, 8, 56),
                  )
                : const <PlacedSceneWordLabel>[];
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (imagePath != null)
                    Image.file(File(imagePath!), fit: BoxFit.cover)
                  else
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: busy ? null : onCamera,
                        child: SizedBox.expand(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: CompanionCourseTokens.cardSolid,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: CompanionCourseTokens.cyan,
                                    width: 1.5,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.photo_camera_outlined,
                                  size: 32,
                                  color: CompanionCourseTokens.text,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                '点击拍照认物',
                                style: TextStyle(
                                  color: CompanionCourseTokens.text,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                '拍桌面 / 文具 / 路牌开始识词',
                                style: TextStyle(
                                  color: CompanionCourseTokens.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 14),
                              OutlinedButton(
                                onPressed: busy ? null : onGallery,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: CompanionCourseTokens.cyan,
                                  side: const BorderSide(
                                    color: CompanionCourseTokens.cyan,
                                    width: 1.2,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                child: const Text(
                                  '从相册导入',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (placed.isNotEmpty)
                    CustomPaint(
                      painter: _SceneLabelLeaderPainter(
                        placed: placed,
                        color: CompanionCourseTokens.cyan.withValues(alpha: 0.7),
                      ),
                    ),
                  for (final PlacedSceneWordLabel item in placed)
                    Positioned(
                      left: item.rect.left,
                      top: item.rect.top,
                      width: item.rect.width,
                      height: item.rect.height,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: busy ? null : () => onOpenWord(item.label),
                          onLongPress:
                              busy ? null : () => onToggle(item.label),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: CompanionCourseTokens.cyan.withValues(
                                alpha: saved.contains(item.label.word)
                                    ? 0.95
                                    : 0.78,
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: saved.contains(item.label.word)
                                    ? CompanionCourseTokens.star
                                    : CompanionCourseTokens.cyan,
                                width: saved.contains(item.label.word) ? 1.6 : 1.2,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    item.label.chinese.isEmpty
                                        ? item.label.word
                                        : '${item.label.word} · ${item.label.chinese}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xFF102018),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: busy
                                      ? null
                                      : () => onToggle(item.label),
                                  child: Icon(
                                    (saved.contains(item.label.word) ||
                                            isInWordbook(item.label.word))
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    size: 14,
                                    color: const Color(0xFF102018),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (imagePath != null)
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy ? null : onCamera,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: CompanionCourseTokens.text,
                                backgroundColor: Colors.black.withValues(
                                  alpha: 0.45,
                                ),
                                side: BorderSide(
                                  color: CompanionCourseTokens.text
                                      .withValues(alpha: 0.7),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                '重新拍照',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy ? null : onGallery,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: CompanionCourseTokens.cyan,
                                backgroundColor: Colors.black.withValues(
                                  alpha: 0.45,
                                ),
                                side: const BorderSide(
                                  color: CompanionCourseTokens.cyan,
                                  width: 1.2,
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                '从相册导入',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (busy)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.42),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  value: (progress == null ||
                                          progress! <= 0 ||
                                          progress! >= 1)
                                      ? null
                                      : progress,
                                  minHeight: 8,
                                  backgroundColor: Colors.white24,
                                  color: CompanionCourseTokens.cyan,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                status.isEmpty ? '处理中…' : status,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
          },
        ),
      ),
    );
    if (fill) {
      return SizedBox.expand(child: stage);
    }
    return AspectRatio(aspectRatio: 4 / 3, child: stage);
  }
}

class _WordCollectChip extends StatelessWidget {
  const _WordCollectChip({
    required this.word,
    required this.selected,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final String word;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onToggleFavorite,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? CompanionCourseTokens.pill
                : CompanionCourseTokens.cardSolid,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? CompanionCourseTokens.star
                  : CompanionCourseTokens.text.withValues(alpha: 0.55),
              width: selected ? 1.5 : 1,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                word,
                style: TextStyle(
                  color: selected
                      ? CompanionCourseTokens.star
                      : CompanionCourseTokens.text,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onToggleFavorite,
                child: Icon(
                  selected ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 15,
                  color: selected
                      ? CompanionCourseTokens.star
                      : CompanionCourseTokens.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeacherStylePill extends StatelessWidget {
  const _TeacherStylePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? CompanionCourseTokens.lavender.withValues(alpha: 0.85)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? CompanionCourseTokens.lavender
                  : CompanionCourseTokens.text.withValues(alpha: 0.45),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? const Color(0xFF1A1230)
                  : CompanionCourseTokens.text,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

Size _measurePhotoChatChip(SceneWordLabel label) {
  final String text = label.chinese.isEmpty
      ? label.word
      : '${label.word} · ${label.chinese}';
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 12,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: 220);
  return Size(
    (painter.width + 20).clamp(48, 220),
    (painter.height + 10).clamp(24, 36),
  );
}

class _SceneLabelLeaderPainter extends CustomPainter {
  const _SceneLabelLeaderPainter({
    required this.placed,
    required this.color,
  });

  final List<PlacedSceneWordLabel> placed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final Paint dot = Paint()..color = color;
    for (final PlacedSceneWordLabel item in placed) {
      if (!item.needsLeader) continue;
      final Offset tip = _nearestPointOnRect(item.rect, item.anchor);
      canvas.drawLine(item.anchor, tip, paint);
      canvas.drawCircle(item.anchor, 2.4, dot);
    }
  }

  Offset _nearestPointOnRect(Rect rect, Offset point) {
    final double x = point.dx.clamp(rect.left, rect.right);
    final double y = point.dy.clamp(rect.top, rect.bottom);
    if (x > rect.left && x < rect.right && y > rect.top && y < rect.bottom) {
      return rect.center;
    }
    return Offset(x, y);
  }

  @override
  bool shouldRepaint(covariant _SceneLabelLeaderPainter oldDelegate) {
    return oldDelegate.placed != placed || oldDelegate.color != color;
  }
}

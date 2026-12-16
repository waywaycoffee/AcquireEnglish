import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../digital_human/data/companion_voice.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/live_scene_camera.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/domain/mia_speech.dart';
import '../../digital_human/presentation/widgets/coach_portrait_frame.dart';
import '../../digital_human/presentation/widgets/companion_dh_face.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/data/word_pronunciation_service.dart';
import '../../shared/presentation/app_orientation.dart';
import '../../shared/presentation/coach_overlay_gate.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/word_lookup_popup.dart';
import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/game/wg_pet_actor.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import '../../words/presentation/word_book_provider.dart';
import '../domain/liveclass_sample_lesson.dart';
import '../domain/tutor_focus_material.dart';
import 'tutor_duration.dart';

/// Args for the K12 replay / live-class player.
class TutorLiveclassArgs {
  const TutorLiveclassArgs({
    this.lesson,
    this.preferNovelSample = false,
    this.minutes,
  });

  /// Frozen when the generated lesson is requested. Samples remain untimed.
  final int? minutes;

  /// When null, uses film or novel sample based on [preferNovelSample].
  final LiveclassLesson? lesson;
  final bool preferNovelSample;
}

/// Approved K12 replay player (Pencil option-2 vibe).
///
/// Portrait-first: soft sky stage + teacher video + student PiP + tabs
/// 课件 | 词汇卡片 | 课堂笔记. Tablet landscape: left video / right content.
class AiTutorLiveclassScreen extends ConsumerStatefulWidget {
  const AiTutorLiveclassScreen({
    this.args = const TutorLiveclassArgs(),
    this.now = DateTime.now,
    super.key,
  });

  final TutorLiveclassArgs args;
  final DateTime Function() now;

  static const String route = '/ai-tutor/liveclass';

  @override
  ConsumerState<AiTutorLiveclassScreen> createState() =>
      _AiTutorLiveclassScreenState();
}

class _AiTutorLiveclassScreenState
    extends ConsumerState<AiTutorLiveclassScreen> {
  late final LiveclassLesson _lesson =
      widget.args.lesson ??
      (widget.args.preferNovelSample
          ? sampleNovelPrinceLesson
          : sampleFilmBorrowLesson);

  final LiveSceneCamera _cam = LiveSceneCamera();
  final Set<String> _addedVocab = <String>{};

  int _sceneIndex = 0;
  int _tabIndex = 0; // 0 课件 · 1 词汇 · 2 笔记
  bool _playing = false;
  bool _speaking = false;
  bool _controlsVisible = true;
  bool _camReady = false;
  String? _camError;
  String? _selectedWord;
  double _speed = 1.0;
  final MiaSpeech _speech = MiaSpeech();
  int _speakGen = 0;
  Timer? _hideControls;
  TutorLessonClock? _clock;
  WordPronunciationService? _player;
  DialogRoute<void>? _lookup;
  bool _ended = false;

  // K12 light palette (approved design); dark falls back to app tokens.
  static const Color _sky = Color(0xFFD6EBF7);
  static const Color _skyDark = Color(0xFF1A2430);
  static const Color _stage = Color(0xFF1E3A5F);
  static const Color _accent = Color(0xFF3B82C4);
  static const Color _accentDeep = Color(0xFF1E4F8C);
  static const Color _chip = Color(0xFFE8F4FC);

  @override
  void initState() {
    super.initState();
    if (widget.args.lesson != null) {
      _clock = TutorLessonClock(
        minutes: widget.args.minutes ?? ref.read(tutorMinutesProvider),
        onEnd: _finishClass,
        now: widget.now,
      );
    }
    unawaited(lockPortraitOrientation());
    unawaited(_startCam());
    _bumpControls();
  }

  Future<void> _startCam() async {
    try {
      await _cam.start(prefer: CameraLensDirection.front);
      if (!mounted || _ended) {
        await _cam.stop();
        return;
      }
      setState(() {
        _camReady = _cam.isReady;
        _camError = _cam.isReady ? null : '摄像头未就绪';
      });
    } catch (_) {
      if (!mounted || _ended) return;
      setState(() {
        _camReady = false;
        _camError = '无法打开前置摄像头';
      });
    }
  }

  @override
  void dispose() {
    _clock?.dispose();
    _hideControls?.cancel();
    unawaited(_stopTeacher());
    unawaited(_cam.stop());
    unawaited(lockPortraitOrientation());
    super.dispose();
  }

  void _finishClass() {
    if (!mounted || _ended) return;
    _clock?.stop();
    _hideControls?.cancel();
    unawaited(_stopTeacher());
    unawaited(_cam.stop());
    final DialogRoute<void>? dialog = _lookup;
    if (dialog != null && dialog.isActive) {
      dialog.navigator?.removeRoute(dialog);
    }
    setState(() {
      _ended = true;
      _playing = false;
      _speaking = false;
      _camReady = false;
    });
  }

  String _teacherLineFor(LiveclassScene scene) {
    final String narration = scene.narration.trim();
    if (narration.isNotEmpty) return narration;
    final String demo = scene.demoText.trim();
    if (demo.isNotEmpty) return demo;
    return scene.title.trim();
  }

  Future<void> _stopTeacher() async {
    _speakGen++;
    _speech.stop();
    final WordPronunciationService? player = _player;
    _player = null;
    try {
      await player?.stop();
    } catch (_) {}
  }

  Future<void> _speakCurrentScene({bool seeking = false}) async {
    _clock?.refresh();
    if (_done) return;
    final LiveclassScene? scene = _scene;
    if (scene == null) return;
    final String spoken = _teacherLineFor(scene);
    if (spoken.isEmpty) return;
    final int gen = ++_speakGen;
    bool current() => mounted && gen == _speakGen && !_ended;
    final LearningSettingsState settings = ref.read(learningSettingsProvider);
    final bool mia = settings.selectedDigitalHuman.id == 'mia';
    try {
      // Don't start a cloud request for every tick of the scrubber.
      if (seeking) {
        await Future<void>.delayed(const Duration(milliseconds: 180));
        if (!current()) return;
      }
      if (!mia) setState(() => _speaking = true);
      final CompanionVoice teacher = ref.read(companionVoiceProvider);
      final String audio = await teacher.resolve(settings, spoken);
      if (!current()) return;
      _clock?.refresh();
      if (!mounted || !current()) return;
      if (ModalRoute.of(context)?.isCurrent != true ||
          ref.read(learningSettingsProvider).selectedDigitalHuman.id !=
              settings.selectedDigitalHuman.id) {
        setState(() { _playing = false; _speaking = false; });
        return;
      }
      if (mia) {
        _speech.prepare(spoken);
        final Uint8List? levels = teacher.envelopeFor(audio);
        if (levels != null) _speech.envelope(levels);
      }
      final WordPronunciationService player = ref.read(
        wordPronunciationServiceProvider,
      );
      _player = player;
      bool attached() => current() && identical(_player, player);
      await player.playRecordingOnly(
        spoken,
        recordedUrl: audio,
        onAudioDuration: mia
            ? (Duration duration) {
                if (attached()) _speech.duration(duration);
              }
            : null,
        onAudioPosition: mia
            ? (Duration position) {
                if (!attached() || position <= Duration.zero) return;
                _speech.position(position);
                if (!_speaking) setState(() => _speaking = true);
              }
            : null,
      );
    } catch (_) {
      if (mounted && gen == _speakGen) {
        setState(() { _playing = false; _speaking = false; });
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('所选音色暂不可用，请重新播放')),
        );
      }
    } finally {
      if (current()) {
        _player = null;
        _speech.stop();
        setState(() => _speaking = false);
      }
    }
    if (!current() || !_playing || _done) return;
    await Future<void>.delayed(
      Duration(milliseconds: (350 / _speed).round()),
    );
    if (!mounted || gen != _speakGen || !_playing) return;
    _clock?.refresh();
    if (_ended) return;
    if (_clock != null &&
        (_clock!.windingDown || _sceneIndex + 1 >= _lesson.scenes.length)) {
      _finishClass();
      return;
    }
    setState(() {
      _sceneIndex += 1;
      _selectedWord = null;
    });
    if (!_done) {
      unawaited(_speakCurrentScene());
    } else {
      setState(() => _playing = false);
    }
  }

  void _bumpControls() {
    _hideControls?.cancel();
    setState(() => _controlsVisible = true);
    _hideControls = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_playing) return;
      setState(() => _controlsVisible = false);
    });
  }

  bool get _done => _ended || _sceneIndex >= _lesson.scenes.length;
  LiveclassScene? get _scene => _done
      ? null
      : _lesson.scenes[_sceneIndex.clamp(0, _lesson.scenes.length - 1)];

  double get _progress {
    if (_lesson.scenes.isEmpty) return 0;
    return ((_done ? _lesson.scenes.length : _sceneIndex + 1) /
            _lesson.scenes.length)
        .clamp(0.0, 1.0);
  }

  String get _timeLabel {
    if (_clock != null) {
      return '第 ${_sceneIndex + 1} / ${_lesson.scenes.length} 环节';
    }
    final int total = _lesson.durationSec > 0
        ? _lesson.durationSec
        : math.max(180, 45 * _lesson.scenes.length);
    final int cur = (_progress * total).round();
    String fmt(int s) =>
        '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
    return '${fmt(cur)} / ${fmt(total)}';
  }

  Color get _canvas => AppDesignTokens.isDark ? _skyDark : _sky;

  Color get _card => AppDesignTokens.appWhite;

  Color get _primaryText => AppDesignTokens.textPrimary;

  Color get _secondaryText => AppDesignTokens.textSecondary;

  void _togglePlay() {
    final bool next = !_playing;
    setState(() {
      _playing = next;
      if (!next) {
        _controlsVisible = true;
        _speaking = false;
      }
    });
    _bumpControls();
    if (next && !_done) {
      unawaited(_speakCurrentScene());
    } else {
      unawaited(_stopTeacher());
    }
  }

  void _nextScene() {
    if (_done) return;
    if (_clock != null &&
        (_clock!.windingDown || _sceneIndex + 1 >= _lesson.scenes.length)) {
      _finishClass();
      return;
    }
    _selectScene(_sceneIndex + 1);
  }

  void _prevScene() {
    if (_sceneIndex > 0) _selectScene(_sceneIndex - 1);
  }

  void _seek(double fraction) {
    if (_lesson.scenes.isEmpty) return;
    _selectScene((fraction * (_lesson.scenes.length - 1)).round(), seeking: true);
  }

  void _selectScene(int index, {bool seeking = false}) {
    if (_ended || index == _sceneIndex) return;
    unawaited(_stopTeacher());
    setState(() {
      _sceneIndex = index;
      _selectedWord = null;
      _speaking = false;
      if (_done) _playing = false;
    });
    _bumpControls();
    if (_playing) unawaited(_speakCurrentScene(seeking: seeking));
  }

  Future<void> _addVocab(String word, {String gloss = ''}) async {
    final String lemma = word.trim().toLowerCase();
    if (lemma.isEmpty) return;
    final String sentence = _lesson.coursewareSentenceFor(_sceneIndex);
    final bool ok = ref
        .read(wordBookProvider.notifier)
        .addFavoriteWord(
          rawWord: lemma,
          episodeId: 'ai_tutor_${_lesson.id}',
          course: 'AI私教',
          episode: _lesson.title,
          time: '',
          lineKey: 'liveclass_${_lesson.id}_$lemma',
          sentence: sentence.isEmpty ? lemma : sentence,
          chinese: gloss,
          generatedDefinition: gloss.isEmpty ? null : gloss,
        );
    if (!mounted) return;
    setState(() => _addedVocab.add(lemma));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已加入背词：$lemma' : '无法加入「$lemma」')),
    );
  }

  String _petLineForScene(LiveclassScene? scene) {
    if (scene == null) return '我在旁边听着。';
    return switch (scene.kind) {
      'shadow' => '跟老师念这一句，我竖起耳朵。',
      'quiz' => '你答，我举着小旗子。',
      'summary' => '今天这几句，我们带走。',
      _ => '老师讲，我陪你听。',
    };
  }

  void _openWordPopup(String raw) {
    final String word = raw.replaceAll(RegExp(r"[^A-Za-z']"), '');
    if (word.isEmpty) return;
    if (_playing) _togglePlay();
    setState(() => _selectedWord = word);
    final String sentence = _lesson.coursewareSentenceFor(_sceneIndex);
    LiveclassVocabItem? known;
    for (final LiveclassVocabItem v in _lesson.vocab) {
      if (v.word.toLowerCase() == word.toLowerCase()) {
        known = v;
        break;
      }
    }
    final DialogRoute<void> dialog = DialogRoute<void>(
      context: context,
      barrierColor: Colors.black38,
      builder: (BuildContext ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 28,
            vertical: 48,
          ),
          child: WordLookupPopupCard(
            rawWord: word,
            contextSentence: sentence,
            fallbackDefinitionCn: known?.gloss,
            onClose: () => Navigator.of(ctx).pop(),
            onFavorite: (String? def) {
              unawaited(_addVocab(word, gloss: def ?? known?.gloss ?? ''));
            },
          ),
        );
      },
    );
    _lookup = dialog;
    unawaited(Navigator.of(context, rootNavigator: true).push(dialog).whenComplete(() {
      if (mounted && _lookup == dialog) {
        setState(() {
          _lookup = null;
          _selectedWord = null;
        });
      }
    }));
  }

  Widget _classSummary() {
    final TutorLessonClock clock = _clock!;
    final String phrase = _lesson.focusSentenceEn.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('课堂小结')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            Text(
              clock.value == 0 ? '${clock.minutes} 分钟到了' : '本节课结束',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Text(_lesson.title, style: Theme.of(context).textTheme.titleLarge),
            if (phrase.isNotEmpty) ...<Widget>[
              const SizedBox(height: 16),
              const Text('带走一句话'),
              const SizedBox(height: 8),
              SelectableText(phrase, style: Theme.of(context).textTheme.titleMedium),
            ],
            if (_addedVocab.isNotEmpty) ...<Widget>[
              const SizedBox(height: 16),
              Text('本节收藏了 ${_addedVocab.length} 个词'),
              Text(_addedVocab.join(' · ')),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => context.pop(),
              child: const Text('结束课堂'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      CoachSurface(child: _buildCoachScreen(context));

  Widget _buildCoachScreen(BuildContext context) {
    if (_ended) return _classSummary();
    ref.listen(
      learningSettingsProvider.select(
        (LearningSettingsState s) => s.selectedDigitalHuman.id,
      ),
      (_, _) {
        if (_playing) _togglePlay();
      },
    );
    final Size size = MediaQuery.sizeOf(context);
    final bool tabletLandscape =
        size.width > size.height && size.shortestSide >= 600;
    final DigitalHumanPersona persona = ref
        .watch(learningSettingsProvider)
        .selectedDigitalHuman;
    final String personaName = tutorPersonaDisplayName(
      persona.id,
      persona.displayName,
    );

    return Scaffold(
      backgroundColor: _canvas,
      body: SafeArea(
        child: tabletLandscape
            ? _buildTablet(persona, personaName)
            : _buildPhone(persona, personaName),
      ),
    );
  }

  Widget _buildPhone(DigitalHumanPersona persona, String personaName) {
    return Column(
      children: <Widget>[
        _Header(
          title: '${_lesson.title} · 直播回放',
          duration: _lesson.durationLabel,
          clock: _clock,
          onFinish: _finishClass,
          onBack: () => context.pop(),
          primary: _primaryText,
          secondary: _secondaryText,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
            children: <Widget>[
              _VideoStage(
                persona: persona,
                personaName: personaName.isNotEmpty
                    ? personaName
                    : _lesson.teacherLabel,
                camReady: _camReady,
                camError: _camError,
                cam: _cam.controller,
                speaking: _speaking,
                speech: _speech,
                statusLabel: _done
                    ? '这节课讲完了'
                    : (_speaking ? '老师正在讲' : (_playing ? '接着下一环节' : '点播放听老师讲')),
                petId: ref.watch(wordGuardCollectiblesProvider).equippedPet,
                petLine: _petLineForScene(_scene),
                onTap: _bumpControls,
              ),
              const SizedBox(height: 10),
              if (_controlsVisible) ...<Widget>[
                _TransportBar(
                  progress: _progress,
                  timeLabel: _timeLabel,
                  accent: _accent,
                  onSeekFraction: _seek,
                ),
                const SizedBox(height: 8),
                _MediaControls(
                  playing: _playing,
                  speed: _speed,
                  accent: _accentDeep,
                  onPlay: _togglePlay,
                  onPrev: _prevScene,
                  onNext: _nextScene,
                  onSpeed: () {
                    setState(() {
                      _speed = _speed >= 1.5 ? 1.0 : (_speed + 0.25);
                    });
                    _bumpControls();
                  },
                ),
                const SizedBox(height: 10),
                _ActionStrip(
                  accent: _accent,
                  onMic: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('跟读评测请在讲解后的跟读环节使用')),
                    );
                  },
                  onVocab: () => setState(() => _tabIndex = 1),
                  onNotes: () => setState(() => _tabIndex = 2),
                  onQuiz: () {
                    final int quiz = _lesson.scenes.indexWhere(
                      (LiveclassScene s) => s.kind == 'quiz',
                    );
                    if (quiz >= 0) _selectScene(quiz);
                  },
                ),
                const SizedBox(height: 12),
              ],
              _TabBar(
                index: _tabIndex,
                onChanged: (int i) => setState(() => _tabIndex = i),
                accent: _accent,
                card: _card,
              ),
              const SizedBox(height: 10),
              _buildTabBody(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTablet(DigitalHumanPersona persona, String personaName) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            flex: 55,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _Header(
                  title: '${_lesson.title} · 直播回放',
                  duration:
                      '${_lesson.durationLabel} · ${_lesson.teacherLabel}',
                  clock: _clock,
                  onFinish: _finishClass,
                  onBack: () => context.pop(),
                  primary: _primaryText,
                  secondary: _secondaryText,
                ),
                Expanded(
                  child: _VideoStage(
                    persona: persona,
                    personaName: personaName.isNotEmpty
                        ? personaName
                        : _lesson.teacherLabel,
                    camReady: _camReady,
                    camError: _camError,
                    cam: _cam.controller,
                    speaking: _speaking,
                    speech: _speech,
                    statusLabel: _done
                        ? '这节课讲完了'
                        : (_speaking
                              ? '老师正在讲'
                              : (_playing ? '接着下一环节' : '点播放听老师讲')),
                    petId: ref.watch(wordGuardCollectiblesProvider).equippedPet,
                    petLine: _petLineForScene(_scene),
                    onTap: _bumpControls,
                    expand: true,
                  ),
                ),
                const SizedBox(height: 8),
                _TransportBar(
                  progress: _progress,
                  timeLabel: _timeLabel,
                  accent: _accent,
                  onSeekFraction: _seek,
                ),
                const SizedBox(height: 6),
                _MediaControls(
                  playing: _playing,
                  speed: _speed,
                  accent: _accentDeep,
                  onPlay: _togglePlay,
                  onPrev: _prevScene,
                  onNext: _nextScene,
                  onSpeed: () {
                    setState(() {
                      _speed = _speed >= 1.5 ? 1.0 : (_speed + 0.25);
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 45,
            child: Column(
              children: <Widget>[
                _ActionStrip(
                  accent: _accent,
                  onMic: () {},
                  onVocab: () => setState(() => _tabIndex = 1),
                  onNotes: () => setState(() => _tabIndex = 2),
                  onQuiz: () {},
                  compact: true,
                ),
                const SizedBox(height: 8),
                _TabBar(
                  index: _tabIndex,
                  onChanged: (int i) => setState(() => _tabIndex = i),
                  accent: _accent,
                  card: _card,
                ),
                const SizedBox(height: 8),
                Expanded(child: SingleChildScrollView(child: _buildTabBody())),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '自适应：左视频 / 右内容',
                    style: TextStyle(color: _secondaryText, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody() {
    switch (_tabIndex) {
      case 1:
        return _VocabTab(
          items: _lesson.vocab,
          added: _addedVocab,
          card: _card,
          chip: _chip,
          accent: _accent,
          primary: _primaryText,
          secondary: _secondaryText,
          onAdd: (LiveclassVocabItem v) => _addVocab(v.word, gloss: v.gloss),
          onOpen: (LiveclassVocabItem v) => _openWordPopup(v.word),
        );
      case 2:
        return _NotesTab(
          notes: _lesson.notes,
          card: _card,
          chip: _chip,
          primary: _primaryText,
          secondary: _secondaryText,
          accent: _accent,
        );
      default:
        return _CoursewareTab(
          lesson: _lesson,
          scene: _scene,
          sceneIndex: _sceneIndex,
          selectedWord: _selectedWord,
          card: _card,
          chip: _chip,
          accent: _accent,
          primary: _primaryText,
          secondary: _secondaryText,
          onWordTap: _openWordPopup,
        );
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.duration,
    required this.clock,
    required this.onFinish,
    required this.onBack,
    required this.primary,
    required this.secondary,
  });

  final String title;
  final String duration;
  final TutorLessonClock? clock;
  final VoidCallback onFinish;
  final VoidCallback onBack;
  final Color primary;
  final Color secondary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: onBack,
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: primary,
              size: 20,
            ),
          ),
          Expanded(
            child: Column(
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: primary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                DefaultTextStyle(
                  style: TextStyle(
                    color: secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  child: clock == null
                      ? Text(duration)
                      : ValueListenableBuilder<int>(
                          valueListenable: clock!,
                          builder: (_, int remaining, _) => Text(
                            '${remaining <= 30 ? '准备下课' : '剩余'} ${clock!.label}',
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (clock != null)
            TextButton(onPressed: onFinish, child: const Text('提前结束'))
          else
            const SizedBox(width: 40),
        ],
      ),
    );
  }
}

class _VideoStage extends StatelessWidget {
  const _VideoStage({
    required this.persona,
    required this.personaName,
    required this.camReady,
    required this.camError,
    required this.cam,
    required this.speaking,
    required this.speech,
    required this.statusLabel,
    required this.petId,
    required this.petLine,
    required this.onTap,
    this.expand = false,
  });

  final DigitalHumanPersona persona;
  final String personaName;
  final bool camReady;
  final String? camError;
  final CameraController? cam;
  final bool speaking;
  final MiaSpeech speech;
  final String statusLabel;
  final WordGuardPetId petId;
  final String petLine;
  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    if (persona.id == 'mia') {
      return GestureDetector(
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: expand ? 16 / 11 : 16 / 10,
          child: _miaStage(context),
        ),
      );
    }
    final Widget stage = AspectRatio(
      aspectRatio: expand ? 16 / 11 : 16 / 10,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _AiTutorLiveclassScreenState._stage,
          borderRadius: BorderRadius.circular(22),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Image.asset(
                persona.assetPath,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.15),
                errorBuilder: (_, __, ___) => const ColoredBox(
                  color: _AiTutorLiveclassScreenState._stage,
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.black.withValues(alpha: 0.15),
                      Colors.black.withValues(alpha: 0.45),
                    ],
                  ),
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AnimatedScale(
                      scale: speaking ? 1.08 : 1,
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeInOut,
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: speaking
                                ? const Color(0xFFFFD57A)
                                : Colors.white54,
                            width: speaking ? 3 : 2,
                          ),
                          boxShadow: speaking
                              ? const <BoxShadow>[
                                  BoxShadow(
                                    color: Color(0x66FFD57A),
                                    blurRadius: 18,
                                  ),
                                ]
                              : null,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Image.asset(
                          persona.assetPath,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -0.2),
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.person_rounded,
                            color: Colors.white70,
                            size: 40,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      personaName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 10,
                bottom: 10,
                child: _PetBuddy(petId: petId, line: petLine),
              ),
              Positioned(
                right: 14,
                bottom: 14,
                child: _StudentPip(
                  ready: camReady,
                  error: camError,
                  controller: cam,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return GestureDetector(onTap: onTap, child: stage);
  }

  // Keep the entire square available for gestures, even while the student
  // preview is live. Tall split panes put the side column below the teacher.
  Widget _miaStage(BuildContext context) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final Widget teacher = CoachPortraitFrame(
      fullBody: true,
      child: reduced
          ? Image.asset(
              'assets/img/digital_human/mia/teacher_waist.webp',
              fit: BoxFit.contain,
            )
          : CompanionDhFace(
              persona: persona,
              speech: speech,
              motion: speaking ? CoachMotion.speaking : CoachMotion.idle,
              viseme: CoachViseme.closed,
              useMidFrames: false,
            ),
    );
    final List<Widget> details = <Widget>[
      Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            personaName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            statusLabel,
            style: const TextStyle(color: Color(0xffcfe7fa), fontSize: 12),
          ),
        ],
      ),
      _StudentPip(ready: camReady, error: camError, controller: cam),
      _PetBuddy(petId: petId, line: petLine),
    ];
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xff346481), _AiTutorLiveclassScreenState._stage],
        ),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final bool wide = box.maxWidth > box.maxHeight * 1.18;
          final double side = wide
              ? math.min(box.maxHeight, box.maxWidth * .65)
              : math.min(box.maxWidth, box.maxHeight * .80);
          return Flex(
            direction: wide ? Axis.horizontal : Axis.vertical,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              SizedBox.square(dimension: side, child: teacher),
              const SizedBox.square(dimension: 8),
              Expanded(
                child: Flex(
                  direction: wide ? Axis.vertical : Axis.horizontal,
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: <Widget>[
                    for (final Widget detail in details)
                      Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: detail)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PetBuddy extends StatelessWidget {
  const _PetBuddy({required this.petId, required this.line});

  final WordGuardPetId petId;
  final String line;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        WgPetActor(
          petId: petId,
          size: 54,
          autoMood: true,
          action: WgPetAction.idle,
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(10),
                bottomLeft: Radius.circular(10),
                bottomRight: Radius.circular(10),
              ),
            ),
            child: Text(
              line,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 10,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StudentPip extends StatelessWidget {
  const _StudentPip({
    required this.ready,
    required this.error,
    required this.controller,
  });

  final bool ready;
  final String? error;
  final CameraController? controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        color: const Color(0xFF2A4A6E),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x44000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: ready && controller != null && controller!.value.isInitialized
          ? CameraPreview(controller!)
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const Icon(
                  Icons.face_retouching_natural,
                  color: Colors.white70,
                  size: 22,
                ),
                Text(
                  error == null ? '我' : '我',
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ],
            ),
    );
  }
}

class _TransportBar extends StatelessWidget {
  const _TransportBar({
    required this.progress,
    required this.timeLabel,
    required this.accent,
    required this.onSeekFraction,
  });

  final double progress;
  final String timeLabel;
  final Color accent;
  final ValueChanged<double> onSeekFraction;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            activeTrackColor: accent,
            inactiveTrackColor: accent.withValues(alpha: 0.25),
            thumbColor: accent,
          ),
          child: Slider(
            value: progress.clamp(0.0, 1.0),
            onChanged: onSeekFraction,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              timeLabel,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MediaControls extends StatelessWidget {
  const _MediaControls({
    required this.playing,
    required this.speed,
    required this.accent,
    required this.onPlay,
    required this.onPrev,
    required this.onNext,
    required this.onSpeed,
  });

  final bool playing;
  final double speed;
  final Color accent;
  final VoidCallback onPlay;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onSpeed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: <Widget>[
        Icon(Icons.volume_up_rounded, color: accent.withValues(alpha: 0.85)),
        IconButton(
          onPressed: onPrev,
          icon: Icon(Icons.skip_previous_rounded, color: accent),
        ),
        Material(
          color: accent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPlay,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: 28,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: onNext,
          icon: Icon(Icons.skip_next_rounded, color: accent),
        ),
        TextButton(
          onPressed: onSpeed,
          child: Text(
            '${speed.toStringAsFixed(1)}x',
            style: TextStyle(color: accent, fontWeight: FontWeight.w800),
          ),
        ),
        Icon(Icons.fullscreen_rounded, color: accent.withValues(alpha: 0.85)),
      ],
    );
  }
}

class _ActionStrip extends StatelessWidget {
  const _ActionStrip({
    required this.accent,
    required this.onMic,
    required this.onVocab,
    required this.onNotes,
    required this.onQuiz,
    this.compact = false,
  });

  final Color accent;
  final VoidCallback onMic;
  final VoidCallback onVocab;
  final VoidCallback onNotes;
  final VoidCallback onQuiz;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final List<({IconData icon, String label, VoidCallback onTap})> items =
        <({IconData icon, String label, VoidCallback onTap})>[
          (icon: Icons.mic_rounded, label: '麦克风', onTap: onMic),
          (icon: Icons.pan_tool_alt_rounded, label: '举手', onTap: () {}),
          (icon: Icons.fact_check_outlined, label: '答题卡', onTap: onQuiz),
          (icon: Icons.chat_bubble_outline_rounded, label: '聊天', onTap: () {}),
          (icon: Icons.menu_book_rounded, label: '生词本', onTap: onVocab),
          (icon: Icons.sticky_note_2_outlined, label: '笔记', onTap: onNotes),
        ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: items
          .map(
            (item) => Expanded(
              child: InkWell(
                onTap: item.onTap,
                borderRadius: BorderRadius.circular(16),
                child: Column(
                  children: <Widget>[
                    Container(
                      width: compact ? 40 : 44,
                      height: compact ? 40 : 44,
                      decoration: BoxDecoration(
                        color: AppDesignTokens.appWhite,
                        shape: BoxShape.circle,
                        boxShadow: AppDesignTokens.toyCardShadow,
                      ),
                      child: Icon(item.icon, color: accent, size: 20),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.label,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
          .toList(growable: false),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.onChanged,
    required this.accent,
    required this.card,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final Color accent;
  final Color card;

  @override
  Widget build(BuildContext context) {
    const List<String> labels = <String>['课件', '词汇卡片', '课堂笔记'];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Row(
        children: List<Widget>.generate(labels.length, (int i) {
          final bool on = i == index;
          return Expanded(
            child: InkWell(
              onTap: () => onChanged(i),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: <Widget>[
                    Text(
                      labels[i],
                      style: TextStyle(
                        color: on ? accent : AppDesignTokens.textSecondary,
                        fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      height: 3,
                      width: on ? 36 : 0,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _CoursewareTab extends StatelessWidget {
  const _CoursewareTab({
    required this.lesson,
    required this.scene,
    required this.sceneIndex,
    required this.selectedWord,
    required this.card,
    required this.chip,
    required this.accent,
    required this.primary,
    required this.secondary,
    required this.onWordTap,
  });

  final LiveclassLesson lesson;
  final LiveclassScene? scene;
  final int sceneIndex;
  final String? selectedWord;
  final Color card;
  final Color chip;
  final Color accent;
  final Color primary;
  final Color secondary;
  final ValueChanged<String> onWordTap;

  @override
  Widget build(BuildContext context) {
    final String sentence = lesson.coursewareSentenceFor(sceneIndex);
    final List<String> tokens = lesson.tokenizeSentence(sentence);
    final String narration = scene?.narration ?? lesson.goal;
    final List<String> tiles = lesson.focusBoard.isNotEmpty
        ? lesson.focusBoard
        : lesson.vocab.take(3).map((LiveclassVocabItem v) => v.word).toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text('★', style: TextStyle(color: Color(0xFFFFC107))),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '互动课件 · ${lesson.unitLabel}',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                '可点词',
                style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: chip,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  sentence.isEmpty ? (scene?.title ?? '本课例句生成中') : sentence,
                  style: TextStyle(
                    color: primary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                  ),
                ),
                if (narration.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    narration,
                    style: TextStyle(
                      color: secondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (tokens.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tokens
                  .map((String t) {
                    final bool wordish = RegExp(r"[A-Za-z]").hasMatch(t);
                    final bool on =
                        selectedWord != null &&
                        t.toLowerCase().contains(selectedWord!.toLowerCase());
                    return InkWell(
                      onTap: wordish ? () => onWordTap(t) : null,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: on ? accent.withValues(alpha: 0.12) : chip,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: on ? accent : Colors.transparent,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          t,
                          style: TextStyle(
                            color: primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    );
                  })
                  .toList(growable: false),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F8EE),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '点亮单词 → 弹出单词卡，联动爱快英语词库',
              style: TextStyle(
                color: AppDesignTokens.isDark
                    ? AppDesignTokens.brandGreen
                    : const Color(0xFF1B7A3A),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (tiles.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            Row(
              children: tiles
                  .take(3)
                  .map((String label) {
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: InkWell(
                          onTap: () => onWordTap(label),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: chip,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              children: <Widget>[
                                Icon(_tileIcon(label), color: accent, size: 28),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: primary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  })
                  .toList(growable: false),
            ),
          ],
        ],
      ),
    );
  }

  IconData _tileIcon(String label) {
    final String s = label.toLowerCase();
    if (s.contains('coffee') || s.contains('latte'))
      return Icons.coffee_rounded;
    if (s.contains('milk')) return Icons.local_drink_rounded;
    if (s.contains('apple')) return Icons.apple;
    if (s.contains('book') || s.contains('borrow'))
      return Icons.menu_book_rounded;
    return Icons.auto_stories_rounded;
  }
}

class _VocabTab extends StatelessWidget {
  const _VocabTab({
    required this.items,
    required this.added,
    required this.card,
    required this.chip,
    required this.accent,
    required this.primary,
    required this.secondary,
    required this.onAdd,
    required this.onOpen,
  });

  final List<LiveclassVocabItem> items;
  final Set<String> added;
  final Color card;
  final Color chip;
  final Color accent;
  final Color primary;
  final Color secondary;
  final ValueChanged<LiveclassVocabItem> onAdd;
  final ValueChanged<LiveclassVocabItem> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '本节课生词 · ${items.length}',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              TextButton(
                onPressed: items.isEmpty
                    ? null
                    : () {
                        for (final LiveclassVocabItem v in items) {
                          onAdd(v);
                        }
                      },
                child: Text(
                  '加入背词',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('暂无生词', style: TextStyle(color: secondary)),
            )
          else
            ...items.map((LiveclassVocabItem v) {
              final bool isAdded = added.contains(v.word.toLowerCase());
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () => onOpen(v),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                    decoration: BoxDecoration(
                      color: chip,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                v.word,
                                style: TextStyle(
                                  color: primary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              if (v.phonetic.isNotEmpty)
                                Text(
                                  v.phonetic,
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 12,
                                  ),
                                ),
                              if (v.gloss.isNotEmpty)
                                Text(
                                  v.gloss,
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: isAdded ? null : () => onAdd(v),
                          style: TextButton.styleFrom(
                            backgroundColor: isAdded
                                ? const Color(0xFFDDF7E8)
                                : accent.withValues(alpha: 0.12),
                            foregroundColor: isAdded
                                ? const Color(0xFF1B7A3A)
                                : accent,
                          ),
                          child: Text(isAdded ? '已加入' : '+ 背词'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.go(AppNavDestination.words.route),
              icon: Icon(Icons.open_in_new_rounded, size: 16, color: accent),
              label: Text(
                '打开背词',
                style: TextStyle(color: accent, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NotesTab extends StatelessWidget {
  const _NotesTab({
    required this.notes,
    required this.card,
    required this.chip,
    required this.primary,
    required this.secondary,
    required this.accent,
  });

  final List<LiveclassNoteItem> notes;
  final Color card;
  final Color chip;
  final Color primary;
  final Color secondary;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppDesignTokens.toyCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text('★', style: TextStyle(color: Color(0xFFFFC107))),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '课堂笔记',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              Text('只读预览', style: TextStyle(color: secondary, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 12),
          if (notes.isEmpty)
            Text('暂无笔记', style: TextStyle(color: secondary))
          else
            ...notes.map((LiveclassNoteItem n) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: chip,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (n.timestamp.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(right: 10, top: 2),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            n.timestamp,
                            style: TextStyle(
                              color: accent,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      Expanded(
                        child: Text(
                          n.text,
                          style: TextStyle(
                            color: primary,
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

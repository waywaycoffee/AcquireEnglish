import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/word_guard_collectibles.dart';
import 'fx/reward_events.dart';
import 'forest_journal.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../authentication/presentation/account_storage.dart';
import 'game/wg_pet_actor.dart';
import 'word_guard_collectibles_provider.dart';

/// 壳层宠物当前所在的路由。
///
/// 之前把 `routerDelegate.currentConfiguration` 在 `MaterialApp.builder` 里当场求值，
/// 路由变化不会让 builder 重建，所以永远拿到初值（空串），各屏的隐藏判断随之全部失效。
/// 改由 router 主动写入，组件监听它。
final ValueNotifier<String> shellRoutePath = ValueNotifier<String>('');

/// 沉浸页计数：战斗 / 全屏播放等页面进入时 +1、离开时 -1，期间壳层宠物不出场。
/// 用计数而不是路由判断，是因为战斗页和结算页共用 '/battle' 路径，
/// 而结算页恰恰是宠物该出现的地方。
final ValueNotifier<int> shellPetQuiet = ValueNotifier<int>(0);

void pushShellPetQuiet() => shellPetQuiet.value++;

void popShellPetQuiet() {
  if (shellPetQuiet.value > 0) shellPetQuiet.value--;
}

/// 宠物的「出场」请求总线。
///
/// 业务侧任意位置调用 `PetShellSummon.instance.summon('连对三题！')` 即可让宠物出来说一句。
/// 是否真的出场由 [PetShellBuddy] 按频次与所在屏幕决定，调用方不需要关心。
class PetShellSummon extends ChangeNotifier {
  PetShellSummon._();

  static final PetShellSummon instance = PetShellSummon._();

  final List<(String, WgPetAction)> _queue = <(String, WgPetAction)>[];

  void summon(String line, {WgPetAction action = WgPetAction.win}) {
    if (line.trim().isEmpty) return;
    if (_queue.length >= 3) return;
    _queue.add((line, action));
    notifyListeners();
  }

  (String, WgPetAction)? take() {
    if (_queue.isEmpty) return null;
    return _queue.removeAt(0);
  }

  void clear() => _queue.clear();
}

/// 把「答对 / 答错」这类学习事件翻译成宠物出场。
///
/// 多邻国的做法是连续答对若干题才插一段奖励动画，而不是每题都动。这里沿用：
/// 连对到 3 题、8 题各出一次；答错把连对清零，但不打断、不提示，避免挫败感。
class PetMomentBus {
  PetMomentBus._();

  static final PetMomentBus instance = PetMomentBus._();

  int _streak = 0;
  int _misses = 0;
  bool _recovering = false;

  int get streak => _streak;

  void noteAnswer({required bool correct}) {
    if (!correct) {
      _streak = 0;
      if (++_misses == 2) {
        _recovering = true;
        PetShellSummon.instance.summon(
          '先看一眼例句，咱们再试一次。',
          action: WgPetAction.cheer,
        );
      }
      return;
    }
    _misses = 0;
    if (_recovering) {
      _recovering = false;
      PetShellSummon.instance.summon(
        '这次想起来了！击个掌。',
        action: WgPetAction.highFive,
      );
    }
    _streak++;
    if (_streak == 3) {
      PetShellSummon.instance.summon('连对 3 题！节奏刚刚好。');
    } else if (_streak == 8) {
      PetShellSummon.instance.summon(
        '连对 8 题！来个庆祝跳。',
        action: WgPetAction.evolve,
      );
    } else if (_streak == 15) {
      PetShellSummon.instance.summon('连续 15 题！我们一起做到了。');
    }
  }

  void reset() {
    _streak = 0;
    _misses = 0;
    _recovering = false;
  }
}

/// 壳层宠物：不再常驻悬浮，而是偶尔「出场」一次，说完就走。
///
/// - 出场是屏幕中下部的短插播（轻暗化 + 宠物 + 一句话），约 2.6 秒自动退场，点击可提前走；
/// - 频次受控：两次出场间隔不少于 45 秒，同一进程最多 4 次，避免变成噪音；
/// - 事件优先、空闲兜底：业务事件（答题、结算）优先，长时间没事件时低概率探头一次；
/// - 战斗 / 播放等沉浸页不出场。
class PetShellBuddy extends ConsumerStatefulWidget {
  const PetShellBuddy({super.key});

  @override
  ConsumerState<PetShellBuddy> createState() => _PetShellBuddyState();
}

const Map<String, (String, WgPetAction)> modulePetMoments =
    <String, (String, WgPetAction)>{
      '/home': ('今天先完成一个小目标吧。', WgPetAction.wave),
      '/home/recommend': ('一起挑一段喜欢的内容。', WgPetAction.collect),
      '/vocab': ('把今天的新词收进来。', WgPetAction.collect),
      '/review': ('想一想，再翻卡。', WgPetAction.think),
      '/library': ('先听一遍，再看字幕。', WgPetAction.listen),
      '/oral': ('你先说一句，我来听！', WgPetAction.speak),
      '/ai-tutor': ('遇到难句，咱们一起拆开读。', WgPetAction.read),
      '/reading': ('挑一本，我趴着听。', WgPetAction.read),
      '/tapbooks': ('点一点，听听它怎么读。', WgPetAction.listen),
      '/reading/tapbooks': ('点一点，听听它怎么读。', WgPetAction.listen),
      '/textbooks': ('跟着课本读一句吧。', WgPetAction.read),
      '/reading/textbooks': ('跟着课本读一句吧。', WgPetAction.read),
      '/reading/novels': ('今天接着读哪本？', WgPetAction.read),
      '/serial-manga': ('猜猜下一句台词？', WgPetAction.think),
      '/grammar': ('找找句子里的主语。', WgPetAction.think),
      '/phrases': ('试试用新短语造句。', WgPetAction.collect),
      '/writing': ('从一句话开始写。', WgPetAction.write),
      '/exam': ('先看题干，再找线索。', WgPetAction.write),
      '/battle': ('我准备好出发啦！', WgPetAction.play),
      '/growth': ('来看看我们一起攒下的星星。', WgPetAction.trophy),
      '/growth/badges': ('一起看看新徽章。', WgPetAction.trophy),
      '/season': ('看看这赛季的成绩吧！', WgPetAction.trophy),
      '/discover': ('走，去发现新内容！', WgPetAction.walk),
      '/guide': ('我来带路。', WgPetAction.wave),
      '/settings': ('按你的习惯来。', WgPetAction.wave),
    };

class _PetShellBuddyState extends ConsumerState<PetShellBuddy>
    with SingleTickerProviderStateMixin {
  static const Duration _minGap = Duration(seconds: 45);
  static const Duration _holdFor = Duration(milliseconds: 2600);
  static const int _maxPerRun = 8;

  static bool _suppressed(String path) {
    if (path.isEmpty) return false;
    if (path.startsWith('/player')) return true;
    if (path.startsWith('/episodes/')) return true;
    if (path.startsWith('/ear-grind/play')) return true;
    if (path.startsWith('/ai-tutor/session')) return true;
    if (path.startsWith('/private-tutor')) return true;
    // 战斗进行中由战斗页自己的出战友负责，结算页交给壳层宠物。
    if (shellPetQuiet.value > 0) return true;
    return false;
  }

  static const List<String> _idleLines = <String>[
    '我在这儿，你随时喊我。',
    '逛到这儿了，看看今天学什么。',
    '我就在旁边，不打扰你。',
  ];

  final math.Random _rng = math.Random();

  bool _visible = false;
  String _line = '';
  WgPetAction _action = WgPetAction.idle;
  int _seq = 0;
  Timer? _pendingTimer;
  (String, WgPetAction)? _pending;
  bool _muted = false;
  void _onQuiet() {
    if (shellPetQuiet.value > 0) {
      _pending = null;
      if (_visible) _startLeave();
    }
  }

  int _runCount = 0;
  DateTime _lastShownAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _greeted = false;

  Timer? _holdTimer;
  Timer? _exitTimer;
  Timer? _idleTimer;
  Timer? _greetTimer;
  Timer? _arriveTimer;
  StreamSubscription<RewardEvent>? _rewardSub;

  late final AnimationController _ctl;
  late final CurvedAnimation _fade;
  late final CurvedAnimation _panel;

  @override
  void initState() {
    super.initState();
    _ctl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _fade = CurvedAnimation(parent: _ctl, curve: Curves.easeOut);
    _panel = CurvedAnimation(
      parent: _ctl,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );

    shellPetQuiet.addListener(_onQuiet);
    shellRoutePath.addListener(_onPathChanged);
    PetShellSummon.instance.addListener(_onSummon);
    ref.listenManual(studyAccountProvider, (prev, next) {
      _pending = null;
      _pendingTimer?.cancel();
      PetMomentBus.instance.reset();
      if (_visible) _startLeave();
    });
    ref.listenManual(learningActivityProvider.select((s) => s.today), (a, b) {
      if (a == null) return;
      final reaction = forestReaction(a, b);
      if (reaction == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_suppressed(shellRoutePath.value)) {
          _pending = (reaction.$2, reaction.$1.action);
        } else {
          _tryShow(reaction.$2, force: true, action: reaction.$1.action);
        }
      });
    });
    _rewardSub = ref.read(rewardBusProvider).stream.listen(_onReward);

    // 进场先给一次，让用户看到形态变了；之后交给事件与空闲兜底。
    _greetTimer = Timer(const Duration(milliseconds: 2400), () {
      _tryShow(_idleLines[0], force: !_greeted);
    });

    _idleTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _idleProbe(),
    );
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    shellPetQuiet.removeListener(_onQuiet);
    shellRoutePath.removeListener(_onPathChanged);
    PetShellSummon.instance.removeListener(_onSummon);
    _rewardSub?.cancel();
    _holdTimer?.cancel();
    _exitTimer?.cancel();
    _idleTimer?.cancel();
    _greetTimer?.cancel();
    _arriveTimer?.cancel();
    _fade.dispose();
    _panel.dispose();
    _ctl.dispose();
    super.dispose();
  }

  void _onPathChanged() {
    if (_visible) _startLeave();
    _arriveTimer?.cancel();
    _arriveTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted || _visible) return;
      final String path = shellRoutePath.value;
      if (!_isMainTab(path)) return;
      final pending = _pending;
      if (pending != null && !_suppressed(path)) {
        _pending = null;
        _tryShow(pending.$1, force: true, action: pending.$2);
        return;
      }
      final (String, WgPetAction)? arrival = modulePetMoments[path];
      if (arrival == null) return;
      _tryShow(arrival.$1, action: arrival.$2);
    });
  }

  static bool _isMainTab(String path) => modulePetMoments.containsKey(path);

  /// 奖励事件也是出场时机：结算拿到糖 / 碎片、首次通关、解锁新宠物。
  /// 击杀掉落、答题小奖励不打扰，只在「有代价换来的结果」上出现。
  void _onReward(RewardEvent event) {
    if (!mounted) return;
    if (event.kind == RewardKind.task) {
      _tryShow(
        '${event.label}完成，击个掌！',
        force: true,
        action: WgPetAction.highFive,
      );
      return;
    }
    final String? line = switch (event.source) {
      'stageReplay' => '又守住了，击个掌！',
      'journal' => '今天的默契又多了一点。',
      'stageFirstClear' => '这一关过了，我记下进度了。',
      'reviewSession' => '今天的复习清空了，不错。',
      'forest' => '森林跑到头了，喘口气。',
      'battle' => '这一局打完了，收工。',
      'pachinko' => '掉出来点东西，收好。',
      _ => null,
    };
    if (event.kind == RewardKind.pet) {
      _tryShow(
        '${event.label.isEmpty ? '新伙伴' : event.label}来了，我也去看看。',
        force: true,
      );
      return;
    }
    if (event.kind == RewardKind.candy && event.amount > 0) {
      _tryShow('收到糖果啦，来吃点心！', action: WgPetAction.eat);
      return;
    }
    // 奖励是明确的正反馈时机，跳过最小间隔与次数上限，只受沉浸页约束。
    if (line != null)
      _tryShow(
        line,
        force: true,
        action: event.source == 'journal'
            ? WgPetAction.highFive
            : WgPetAction.trophy,
      );
  }

  void _onSummon() {
    final (String, WgPetAction)? line = PetShellSummon.instance.take();
    if (line == null) return;
    _tryShow(line.$1, force: true, action: line.$2);
  }

  void _idleProbe() {
    if (!mounted || _visible) return;
    if (_runCount >= _maxPerRun) return;
    if (_suppressed(shellRoutePath.value)) return;
    if (DateTime.now().difference(_lastShownAt) < _minGap) return;
    if (_rng.nextDouble() > 0.45) return;
    if (_rng.nextBool()) {
      _tryShow('我眯一会儿，等你回来。', action: WgPetAction.rest);
    } else {
      _tryShow(_idleLines[_rng.nextInt(_idleLines.length)]);
    }
  }

  bool _canShow({bool force = false}) {
    if (!mounted || _visible) return false;
    if (_suppressed(shellRoutePath.value)) return false;
    // force 表示"这是必须让用户看到的一次"：不进场首次问候与奖励事件都走这条，
    // 只保留"同一时刻不叠加"和"沉浸页不出场"两条硬约束。
    if (force) return true;
    if (_runCount >= _maxPerRun) return false;
    return DateTime.now().difference(_lastShownAt) >= _minGap;
  }

  void _tryShow(
    String line, {
    bool force = false,
    WgPetAction action = WgPetAction.wave,
  }) {
    if (_muted || !mounted || _suppressed(shellRoutePath.value)) return;
    if (force && _visible && line != _line) {
      _pending = (line, action);
      return;
    }
    if (!_canShow(force: force)) return;
    _greeted = true;
    _runCount++;
    _lastShownAt = DateTime.now();
    _holdTimer?.cancel();
    setState(() {
      _visible = true;
      _line = line;
      _action = action;
      _seq++;
    });
    _ctl.duration = const Duration(milliseconds: 340);
    _ctl.forward(from: 0);
    _holdTimer = Timer(_holdFor, _startLeave);
  }

  void _startLeave() {
    if (!mounted || !_visible) return;
    _holdTimer?.cancel();
    _ctl.duration = const Duration(milliseconds: 220);
    _ctl.reverse();
    _exitTimer?.cancel();
    _exitTimer = Timer(const Duration(milliseconds: 240), () {
      if (!mounted) return;
      setState(() {
        _visible = false;
        _line = '';
      });
      final next = _pending;
      _pending = null;
      if (next != null) {
        _pendingTimer?.cancel();
        _pendingTimer = Timer(
          const Duration(milliseconds: 350),
          () => _tryShow(next.$1, force: true, action: next.$2),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();

    final WordGuardCollectiblesState bag = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final WordGuardPetDef pet = petDef(bag.equippedPet);
    final double bottom = MediaQuery.paddingOf(context).bottom;

    final bool reduce = MediaQuery.disableAnimationsOf(context);
    if (MediaQuery.viewInsetsOf(context).bottom > 0 ||
        _suppressed(shellRoutePath.value))
      return const SizedBox.shrink();
    return Positioned(
      left: 10,
      right: 10,
      bottom: bottom + 80,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Material(
          type: MaterialType.transparency,
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              alignment: Alignment.bottomLeft,
              scale: Tween<double>(
                begin: reduce ? 1 : .92,
                end: 1,
              ).animate(_panel),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Semantics(
                    button: true,
                    label: '摸摸${pet.name}，长按本次静音',
                    child: GestureDetector(
                      onLongPress: () {
                        _muted = true;
                        _pending = null;
                        _startLeave();
                      },
                      onTap: () {
                        _exitTimer?.cancel();
                        _ctl.forward();
                        setState(() {
                          _seq++;
                          final bool cuddle = _action != WgPetAction.love;
                          _action = cuddle
                              ? WgPetAction.love
                              : WgPetAction.highFive;
                          _line = cuddle ? '再摸摸我吧！' : 'High five! 一起加油！';
                        });
                        _holdTimer?.cancel();
                        _holdTimer = Timer(_holdFor, _startLeave);
                      },
                      child: TickerMode(
                        enabled: !reduce,
                        child: WgPetActor(
                          petId: pet.id,
                          size: 74,
                          showDisc: false,
                          action: reduce ? WgPetAction.idle : _action,
                          actionSeq: _seq,
                        ),
                      ),
                    ),
                  ),
                  Flexible(
                    child: GestureDetector(
                      onTap: _startLeave,
                      child: _SpeechBubble(text: _line, name: pet.name),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpeechBubble extends StatelessWidget {
  const _SpeechBubble({required this.text, required this.name});

  final String text;
  final String name;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 198),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
        decoration: BoxDecoration(
          color: AppDesignTokens.appWhite,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(16),
          ),
          border: Border.all(color: AppDesignTokens.borderGray),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              name,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: AppDesignTokens.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

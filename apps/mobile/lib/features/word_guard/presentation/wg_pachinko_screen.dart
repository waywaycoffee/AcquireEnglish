import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_fx_atlas.dart';
import 'game/wg_skin.dart';
import 'word_guard_collectibles_provider.dart';

/// 弹珠台：20 糖换 1 颗弹珠（日上限 3），真实重力 + 碰撞，落槽发奖。
class WgPachinkoScreen extends ConsumerStatefulWidget {
  const WgPachinkoScreen({super.key});

  @override
  ConsumerState<WgPachinkoScreen> createState() => _WgPachinkoScreenState();
}

/// 六个奖槽：形态碎片是主产出，进化道具次之（糖 40 / 碎片 30 / 道具 14 /
/// 盾 8 / 返还 6 / 大奖 2）。
enum _Slot { candy, shards, box, shield, refund, jackpot }

class _SlotDef {
  const _SlotDef(this.slot, this.weight, this.label);

  final _Slot slot;
  final int weight;
  final String label;
}

const List<_SlotDef> _kSlots = <_SlotDef>[
  _SlotDef(_Slot.candy, 40, '糖果'),
  _SlotDef(_Slot.shards, 30, '形态碎片'),
  _SlotDef(_Slot.box, 14, '进化道具'),
  _SlotDef(_Slot.shield, 8, '护盾'),
  _SlotDef(_Slot.refund, 6, '返还'),
  _SlotDef(_Slot.jackpot, 2, '大奖'),
];

class _WgPachinkoScreenState extends ConsumerState<WgPachinkoScreen>
    with SingleTickerProviderStateMixin {
  final Random _rng = Random();
  Ticker? _ticker;
  Duration _last = Duration.zero;

  Offset? _ball;
  Offset _vel = Offset.zero;
  int _targetSlot = 0;
  bool _dropping = false;
  bool _settling = false;
  WordGuardFxAtlas? _atlas;
  String _fxName = '';
  int _fxSeq = 0;
  String _resultText = '';

  final List<Offset> _pegs = <Offset>[];
  Size _arenaSize = Size.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAtlas());
    _ticker = createTicker(_tick)..start();
  }

  Future<void> _loadAtlas() async {
    try {
      final WordGuardFxAtlas atlas = await WordGuardFxAtlas.load();
      if (!mounted) return;
      setState(() => _atlas = atlas);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  void _buildPegs(Size size) {
    if (_pegs.isNotEmpty) return;
    for (int row = 0; row < 6; row++) {
      final int count = row.isEven ? 5 : 4;
      for (int i = 0; i < count; i++) {
        final double x = size.width * (0.14 + i * (0.72 / (count - 1 == 0 ? 1 : count - 1)));
        final double y = size.height * (0.22 + row * 0.10);
        _pegs.add(Offset(x, y));
      }
    }
  }

  void _tick(Duration elapsed) {
    final double dt =
        ((elapsed - _last).inMicroseconds / 1000000).clamp(0.0, 0.04);
    _last = elapsed;
    if (!_dropping || _ball == null || _settling) return;
    final Offset? ball = _ball;
    if (ball == null) return;
    final Size size = _arenaSize == Size.zero
        ? const Size(360, 640)
        : _arenaSize;
    final Rect area = Rect.fromLTWH(0, 0, size.width, size.height * 0.86);

    setState(() {
      final double targetX = area.width * (0.09 + _targetSlot * 0.164);
      final double pull = ((targetX - ball.dx) * 5.0).clamp(-320.0, 320.0);
      _vel = Offset(_vel.dx * 0.985 + pull * dt, (_vel.dy + 900 * dt).clamp(0.0, 1400.0));
      Offset next = ball + _vel * dt;

      for (final Offset peg in _pegs) {
        final Offset d = next - peg;
        final double dist = d.distance;
        if (dist < 12 && dist > 0.01) {
          final Offset n = d / dist;
          next = peg + n * 12;
          final double vn = _vel.dx * n.dx + _vel.dy * n.dy;
          _vel = _vel - n * (2 * vn) * 0.72;
          if (_vel.dy.abs() < 40) _vel = Offset(_vel.dx, 40);
        }
      }
      if (next.dx < 14) {
        next = Offset(14, next.dy);
        _vel = Offset(_vel.dx.abs() * 0.7, _vel.dy);
      }
      if (next.dx > area.width - 14) {
        next = Offset(area.width - 14, next.dy);
        _vel = Offset(-_vel.dx.abs() * 0.7, _vel.dy);
      }
      _ball = next;
      if (next.dy >= area.height - 10) {
        _settling = true;
        _ball = Offset(area.width * (0.09 + _targetSlot * 0.164), area.height - 10);
        unawaited(_resolve());
      }
    });
  }

  Future<void> _drop() async {
    if (_dropping) return;
    final WordGuardCollectiblesNotifier notifier =
        ref.read(wordGuardCollectiblesProvider.notifier);
    final bool ok = await notifier.spendMarble();
    if (!mounted) return;
    if (!ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有弹珠了，先去换一颗（20 糖 / 颗）')),
      );
      return;
    }
    final int total = _kSlots.fold(0, (int s, _SlotDef d) => s + d.weight);
    int roll = _rng.nextInt(total);
    int index = 0;
    for (int i = 0; i < _kSlots.length; i++) {
      roll -= _kSlots[i].weight;
      if (roll < 0) {
        index = i;
      }
    }
    final Size size = _arenaSize == Size.zero
        ? const Size(360, 640)
        : _arenaSize;
    _buildPegs(size);
    setState(() {
      _targetSlot = index;
      _ball = Offset(size.width * 0.5, 20);
      _vel = Offset(_rng.nextDouble() * 80 - 40, 60);
      _dropping = true;
      _settling = false;
      _resultText = '';
      _fxName = 'marble-drop';
      _fxSeq++;
    });
  }

  Future<void> _resolve() async {
    final _SlotDef def = _kSlots[_targetSlot];
    final WordGuardCollectiblesNotifier notifier =
        ref.read(wordGuardCollectiblesProvider.notifier);
    String text = '';
    switch (def.slot) {
      case _Slot.candy:
        final int amount = 8 + _rng.nextInt(8);
        await notifier.grantRewards(candy: amount);
        text = '糖果 +$amount';
        _fxName = 'candy-fly';
      case _Slot.shards:
        final int amount = 4 + _rng.nextInt(6);
        await notifier.grantRewards(shards: amount);
        text = '形态碎片 +$amount';
        _fxName = 'egg-hatch';
      case _Slot.box:
        await notifier.grantRewards(boxes: 1);
        text = '进化道具 +1';
        _fxName = 'egg-appear';
      case _Slot.shield:
        await notifier.grantRewards(shards: 3, candy: 4);
        text = '护盾材料 · 碎片 +3 · 糖 +4';
        _fxName = 'shield-on';
      case _Slot.refund:
        await notifier.grantRewards(marbles: 1);
        text = '弹珠返还 +1';
        _fxName = 'marble-hit';
      case _Slot.jackpot:
        await notifier.grantRewards(candy: 40, boxes: 3, shards: 12);
        text = '大奖！糖果 +40 · 进化道具 +3 · 形态碎片 +12';
        _fxName = 'result-stars';
    }
    if (!mounted) return;
    setState(() {
      _dropping = false;
      _settling = false;
      _resultText = text.isEmpty ? '落槽：${def.label}' : text;
      _fxSeq++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    return Scaffold(
      backgroundColor: WgPalette.night,
      body: WgBackdrop(
        asset: WordGuardAssets.bgPachinko,
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                child: Row(
                  children: <Widget>[
                    Material(
                      color: Colors.black38,
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      '糖果弹珠台',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        shadows: <Shadow>[Shadow(color: Colors.black54, blurRadius: 3)],
                      ),
                    ),
                    const Spacer(),
                    WgCurrencyChip(kind: WgCurrency.marble, value: state.marbles),
                    const SizedBox(width: 6),
                    WgCurrencyChip(kind: WgCurrency.candy, value: state.candy),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints c) {
                    final Size next = Size(c.maxWidth, c.maxHeight);
                    if (next != _arenaSize) {
                      _arenaSize = next;
                      _pegs.clear();
                    }
                    _buildPegs(next);
                    final double arenaH = c.maxHeight * 0.86;
                    return Stack(
                      children: <Widget>[
                        // 魔触出的整机立绘当机台内壁：压暗后垫在钉板下面，
                        // 既有机器质感，又不会盖住白球和木钉。
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: 0.5,
                              child: Image.asset(
                                WordGuardAssets.pachinkoMachine,
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _PachinkoPainter(
                              pegs: _pegs,
                              ball: _ball,
                              floorY: arenaH,
                              ballColor: WgPalette.candy,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          top: arenaH + 2,
                          child: Row(
                            children: <Widget>[
                              for (final _SlotDef d in _kSlots)
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 2),
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xE6FFF8E7),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _targetSlot == _kSlots.indexOf(d) && _resultText.isNotEmpty
                                            ? WgPalette.leaf
                                            : const Color(0x33A98C5A),
                                        width: 2,
                                      ),
                                    ),
                                    child: Column(
                                      children: <Widget>[
                                        Text(
                                          d.label,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            color: WgPalette.ink,
                                          ),
                                        ),
                                        Text(
                                          '${d.weight}%',
                                          style: const TextStyle(
                                            fontSize: 9,
                                            color: WgPalette.inkSoft,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_atlas != null && _fxName.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: Center(
                                child: _fx(_atlas!),
                              ),
                            ),
                          ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 8,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (_resultText.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    _resultText,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      shadows: <Shadow>[Shadow(color: Colors.black87, blurRadius: 4)],
                                    ),
                                  ),
                                ),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: WgButton(
                                      label: '买弹珠 20糖（${3 - state.marblesBoughtToday}/3）',
                                      primary: false,
                                      height: 44,
                                      enabled: state.canBuyMarbleNow,
                                      onPressed: () async {
                                        final WordGuardEarnResult r = await ref
                                            .read(wordGuardCollectiblesProvider.notifier)
                                            .buyMarble();
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text(r.message)),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: WgButton(
                                      label: _dropping ? '落珠中…' : '投一颗',
                                      height: 44,
                                      enabled: !_dropping && state.marbles > 0,
                                      onPressed: () => unawaited(_drop()),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fx(WordGuardFxAtlas atlas) {
    final WordGuardFxAnim? anim = atlas[_fxName];
    if (anim == null) return const SizedBox.shrink();
    return WordGuardFxSprite(
      key: ValueKey<int>(_fxSeq),
      anim: anim,
      height: 112,
      repeat: false,
    );
  }
}

class _PachinkoPainter extends CustomPainter {
  _PachinkoPainter({
    required this.pegs,
    required this.ball,
    required this.floorY,
    required this.ballColor,
  });

  final List<Offset> pegs;
  final Offset? ball;
  final double floorY;
  final Color ballColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint pegPaint = Paint()..color = const Color(0xCCFFE9A8);
    final Paint pegShade = Paint()..color = const Color(0x663F2E12);
    for (final Offset p in pegs) {
      canvas
        ..drawCircle(p + const Offset(1.5, 2), 6, pegShade)
        ..drawCircle(p, 6, pegPaint);
    }
    final Paint line = Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, floorY), Offset(size.width, floorY), line);
    final Offset? b = ball;
    if (b != null) {
      canvas
        ..drawCircle(
          b + const Offset(1, 2),
          10,
          Paint()..color = Colors.black26,
        )
        ..drawCircle(b, 9, Paint()..color = ballColor)
        ..drawCircle(
          b + const Offset(-3, -3),
          3.2,
          Paint()..color = Colors.white70,
        );
    }
  }

  @override
  bool shouldRepaint(_PachinkoPainter old) =>
      old.ball != ball || old.pegs.length != pegs.length;
}

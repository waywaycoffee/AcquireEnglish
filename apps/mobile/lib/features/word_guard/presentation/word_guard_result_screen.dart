import '../../phrases/presentation/chunk_studio.dart';
import '../../shared/presentation/prize_burst.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../season/data/season_reporter.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import '../domain/word_guard_models.dart';
import '../domain/word_guard_stages.dart';
import '../domain/wg_stage_tier.dart';
import 'fx/settlement_stars.dart';
import 'fx/mochu_media.dart';
import 'game/wg_pet_actor.dart';
import 'word_guard_bag_sheet.dart';
import 'word_guard_collectibles_provider.dart';
import 'wg_loadout_screen.dart';
import 'wg_stage_map_screen.dart';
import '../../ai_tutor/presentation/tutor_quiz_sheet.dart';

/// End-of-run summary: stats + 复盘 / 再来 / 返回.
class WordGuardResultScreen extends ConsumerStatefulWidget {
  const WordGuardResultScreen({
    required this.result,
    this.earnHint = '',
    this.endlessSummary,
    this.stage,
    this.tier = WgStageTier.normal,
    super.key,
  });

  final WordGuardResult result;

  /// 来自哪一关；有值时“再来一局”直接重打这一关。
  final WordGuardStage? stage;

  /// 本局难度档位，重打时沿用。
  final WgStageTier tier;

  /// 局内已经落账的战利品说明（糖果 / 碎片 / 首通），由战斗页传入。
  final String earnHint;
  final String? endlessSummary;

  @override
  ConsumerState<WordGuardResultScreen> createState() =>
      _WordGuardResultScreenState();
}

class _WordGuardResultScreenState extends ConsumerState<WordGuardResultScreen> {
  String? _earnHint;
  bool _granted = false;
  bool _tutorQuizBusy = false;

  LearnLoopClient _loop() => LearnLoopClient(
    apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
    authToken: ref.read(authSessionProvider).accessToken,
  );

  Future<void> _tutorReviewQuiz() async {
    final List<String> words = widget.result.wrongWords
        .map((WordGuardCard c) => c.lemma)
        .where((String w) => w.trim().isNotEmpty)
        .toList(growable: false);
    if (words.isEmpty || _tutorQuizBusy) return;
    setState(() => _tutorQuizBusy = true);
    try {
      final Map<String, dynamic> res = await _loop().generateTutorQuiz(
        materialId: 'word_guard_review',
        materialType: 'battle',
        words: words.take(20).toList(growable: false),
        count: 3,
      );
      if (!mounted) return;
      final List<Map<String, dynamic>> items =
          (res['items'] as List<dynamic>?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map((Map<dynamic, dynamic> m) => Map<String, dynamic>.from(m))
              .toList(growable: false) ??
          const <Map<String, dynamic>>[];
      if (items.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('伴学出题暂不可用')));
        return;
      }
      await showTutorQuizSheet(
        context: context,
        ref: ref,
        items: items,
        materialId: 'word_guard_review',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('需要登录并连接伴学服务才能出题')));
    } finally {
      if (mounted) setState(() => _tutorQuizBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_grantIfCleared());
  }

  Future<void> _grantIfCleared() async {
    if (_granted || !widget.result.cleared) return;
    _granted = true;
    final WordGuardResult result = widget.result;
    final String stageId =
        widget.stage?.key ??
        'td:${result.bookTitle.trim().isEmpty ? 'today' : result.bookTitle.trim()}';
    unawaited(
      ref
          .read(seasonReporterProvider)
          .towerDefenseFirstClear(stageId, threeStars: result.stars == 3),
    );
    if (!mounted) return;
    // 糖果 / 碎片已在战斗页按击杀与首通结算，这里只做展示，避免重复发奖。
    if (widget.earnHint.isNotEmpty) {
      setState(() => _earnHint = widget.earnHint);
    }
  }

  @override
  Widget build(BuildContext context) {
    final WordGuardResult result = widget.result;
    final bool cleared = result.cleared;
    final WordGuardCollectiblesState bag = ref.watch(
      wordGuardCollectiblesProvider,
    );
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: ListView(
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Icons.park_rounded,
                    color: AppDesignTokens.brandGreen,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '单词守卫森林',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Builder(
                builder: (BuildContext context) {
                  final WordGuardPetDef ally = petDef(bag.equippedPet);
                  return Column(
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (cleared)
                            ForestPortrait(
                              id: ally.id.name,
                              size: 72,
                              fallback: WgPetActor(
                                petId: ally.id,
                                size: 72,
                                action: WgPetAction.win,
                                actionSeq: 1,
                              ),
                            )
                          else
                            ForestPortrait(
                              id: '${ally.id.name}_sleep',
                              size: 72,
                              fallback: WgPetActor(petId: ally.id, size: 72),
                            ),
                          const SizedBox(width: 12),
                          Container(
                            width: 108,
                            height: 108,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: cleared
                                  ? AppDesignTokens.successSoft
                                  : AppDesignTokens.dangerSoft,
                              border: Border.all(
                                color: cleared
                                    ? AppDesignTokens.brandGreen
                                    : AppDesignTokens.dangerText,
                                width: 3,
                              ),
                            ),
                            child: Text(
                              widget.endlessSummary != null
                                  ? '无尽'
                                  : cleared
                                  ? '通关'
                                  : '再试试',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                color: cleared
                                    ? AppDesignTokens.brandGreen
                                    : AppDesignTokens.dangerText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          if(cleared)
                            PrizeBurst(child: Image.asset('assets/img/ae_medal_5.webp',
                              width:72,height:72,cacheWidth:192,semanticLabel:'通关奖杯'))
                          else ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.asset(
                              WordGuardAssets.enemyBatTypoIcon,
                              width: 72,
                              height: 72,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Text(
                                '👾',
                                style: TextStyle(fontSize: 40),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SettlementStars(stars: result.stars, size: 30),
                      const SizedBox(height: 6),
                      Text(
                        ally.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              Text(
                <String>[
                  result.bookTitle.isEmpty ? '本局结算' : result.bookTitle,
                  if (widget.tier != WgStageTier.normal)
                    '${widget.tier.label}难度',
                ].join(' · '),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.endlessSummary ??
                    (cleared
                        ? '${widget.tier.label}档已过关；${WgStarRules.summary}'
                        : WgStarRules.summary),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              if (_earnHint != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _earnHint!,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '🍬 ${bag.candy}  ·  ✨ ${bag.shards}  ·  🛡 ${bag.itemCount(WordGuardItemId.shieldCharm)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppDesignTokens.borderGray),
                  boxShadow: AppDesignTokens.toyCardShadow,
                ),
                child: Column(
                  children: <Widget>[
                    _StatRow(
                      icon: Icons.check_circle_outline,
                      iconColor: AppDesignTokens.brandGreen,
                      label: '答对',
                      value: result.total == 0
                          ? '暂无作答'
                          : '${result.correctCount}/${result.total}',
                    ),
                    const SizedBox(height: 12),
                    _StatRow(
                      icon: Icons.menu_book_outlined,
                      iconColor: AppDesignTokens.primaryBlue,
                      label: '未作答或未评分',
                      value: '${result.skipped} 题',
                    ),
                    const SizedBox(height: 12),
                    _StatRow(
                      icon: Icons.refresh_rounded,
                      iconColor: AppDesignTokens.orange,
                      label: '已加入复习',
                      value: '${result.queued}/${result.wrongWords.length} 词',
                      showChevron: false,
                    ),
                    const SizedBox(height: 8),
                    _StatRow(
                      icon: Icons.shield_moon_outlined,
                      iconColor: AppDesignTokens.brandTeal,
                      label: '屏障剩余',
                      value: '${result.barrierHp}/${result.barrierMax}',
                    ),
                    const SizedBox(height: 12),
                    _StatRow(
                      icon: Icons.warning_amber_rounded,
                      iconColor: AppDesignTokens.dangerText,
                      label: '漏怪',
                      value: '${result.leaks} 只',
                      showChevron: false,
                    ),
                  ],
                ),
              ),
              if (result.wrongWords.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.auto_stories_outlined),
                    title: const Text('和宠物再练一遍'),
                    subtitle: Text(
                      result.queued == result.wrongWords.length
                          ? '点开回看原句和释义'
                          : '部分词未加入，请在这里回顾',
                    ),
                    children: [
                      for (final c in result.wrongWords)
                        ListTile(
                          onTap: () => openChunkStudio(context, sentence: c.example, focus: c.lemma),
                          title: Text('${c.lemma} · ${c.gloss}'),
                          subtitle: Text(
                            [
                              c.source,
                              c.example,
                            ].where((e) => e.isNotEmpty).join('\n'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _ActionButton(
                label: '森林背包',
                icon: Icons.inventory_2_outlined,
                primary: false,
                onTap: () => unawaited(showWordGuardBagSheet(context)),
              ),
              const SizedBox(height: 10),
              if (result.wrongWords.isNotEmpty) ...<Widget>[
                _ActionButton(
                  label: _tutorQuizBusy ? '伴学出题中…' : '伴学错题小测',
                  icon: Icons.quiz_outlined,
                  primary: false,
                  onTap: _tutorQuizBusy
                      ? () {}
                      : () => unawaited(_tutorReviewQuiz()),
                ),
                const SizedBox(height: 10),
              ],
              _ActionButton(
                label: '再来一局',
                icon: Icons.play_arrow_rounded,
                primary: true,
                onTap: () {
                  final WordGuardStage? stage = widget.stage;
                  if (stage == null) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => const WgStageMapScreen(),
                      ),
                    );
                    return;
                  }
                  openTodayBattle(
                    context,
                    ref,
                    stage,
                    tier: widget.tier,
                    replace: true,
                    endless: widget.endlessSummary != null,
                  );
                },
              ),
              const SizedBox(height: 10),
              _ActionButton(
                label: '返回 Battle',
                icon: Icons.shield_outlined,
                primary: false,
                onTap: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => const WgStageMapScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.showChevron = false,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, color: iconColor, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textPrimary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        if (showChevron) ...<Widget>[
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right,
            size: 18,
            color: AppDesignTokens.textSecondary,
          ),
        ],
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.primary,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color bg = primary
        ? AppDesignTokens.brandGreen
        : AppDesignTokens.appWhite;
    final Color fg = primary
        ? AppDesignTokens.onAccent
        : AppDesignTokens.textPrimary;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: primary
                ? null
                : Border.all(color: AppDesignTokens.borderGray),
            boxShadow: primary ? AppDesignTokens.toyButtonShadow : null,
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

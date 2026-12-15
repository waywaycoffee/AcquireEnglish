import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import 'fx/mochu_media.dart';
import 'fx/pet_evolution_dialog.dart';
import 'fx/pet_motion.dart';
import 'pet_companion.dart';
import 'word_guard_collectibles_provider.dart';

Future<void> showWordGuardBagSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => const WordGuardBagSheet(),
  );
}

class WordGuardBagSheet extends ConsumerWidget {
  const WordGuardBagSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordGuardCollectiblesState bag =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardCollectiblesNotifier notifier =
        ref.read(wordGuardCollectiblesProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '森林背包',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '日常复习答对攒糖果与碎片，兑换宠物与护盾符。',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  _CurrencyChip(
                    iconAsset: WordGuardAssets.iconWordCandy,
                    label: '糖果 ${bag.candy}',
                  ),
                  const SizedBox(width: 8),
                  _CurrencyChip(
                    emoji: '✨',
                    label: '碎片 ${bag.shards}',
                  ),
                  const SizedBox(width: 8),
                  _CurrencyChip(
                    iconAsset: WordGuardAssets.iconShieldCharm,
                    label: '护盾 ${bag.itemCount(WordGuardItemId.shieldCharm)}',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Text(
                    '词卡袋',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${bag.wordCards.length} 张',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '击杀关卡里挂单词铭牌的小怪就会收进来，卡片越多说明过词越广。',
                style: TextStyle(
                  fontSize: 11,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              if (bag.wordCards.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.softGray,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '还没有词卡。去打一关，挑挂铭牌的小怪打。',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final WgWordCard c in bag.wordCards.reversed.take(24))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppDesignTokens.softGray,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  c.lemma,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    color: AppDesignTokens.textPrimary,
                                  ),
                                ),
                                if (c.count > 1) ...<Widget>[
                                  const SizedBox(width: 4),
                                  Text(
                                    '×${c.count}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppDesignTokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              c.gloss,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppDesignTokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                decoration: BoxDecoration(
                  color: AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: <Widget>[
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '宠物同学',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '学习时它陪在卡片旁边，只搭话，不讲题。',
                            style: TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: ref.watch(petCompanionEnabledProvider),
                      onChanged: (bool v) => ref
                          .read(petCompanionEnabledProvider.notifier)
                          .set(v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '出战宠物',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              for (final WordGuardPetDef pet in kWordGuardPets) ...<Widget>[
                _PetTile(
                  pet: pet,
                  unlocked: bag.isPetUnlocked(pet.id),
                  equipped: bag.equippedPet == pet.id,
                  shards: bag.shards,
                  candy: bag.boxes,
                  tier: bag.tierOf(pet.id),
                  evolveCost: WordGuardCollectiblesNotifier.evolutionCost(
                    bag.tierOf(pet.id),
                  ),
                  evolveShardCost:
                      WordGuardCollectiblesNotifier.evolutionShardCost(
                    bag.tierOf(pet.id),
                  ),
                  onEvolve: () async {
                    final WordGuardEvolutionOutcome outcome =
                        await notifier.evolvePet(pet.id);
                    if (!context.mounted) return;
                    if (!outcome.ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(outcome.message)),
                      );
                      return;
                    }
                    await showPetEvolutionDialog(
                      context,
                      pet: pet,
                      fromTier: outcome.fromTier,
                      toTier: outcome.toTier,
                      atkBefore: outcome.atkBefore,
                      atkAfter: outcome.atkAfter,
                      hpBefore: outcome.hpBefore,
                      hpAfter: outcome.hpAfter,
                    );
                  },
                  onEquip: () => notifier.equipPet(pet.id),
                  onUnlockShards: () async {
                    final WordGuardEarnResult r =
                        await notifier.unlockPetWithShards(pet.id);
                    if (context.mounted && r.message.isNotEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(r.message)),
                      );
                    }
                  },
                  onUnlockCandy: () async {
                    final WordGuardEarnResult r =
                        await notifier.unlockPetWithCandy(pet.id);
                    if (context.mounted && r.message.isNotEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(r.message)),
                      );
                    }
                  },
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              Text(
                '道具',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              for (final WordGuardItemDef item in kWordGuardItems)
                _ItemTile(
                  item: item,
                  owned: bag.itemCount(item.id),
                  candy: bag.boxes,
                  onBuy: () async {
                    final WordGuardEarnResult r =
                        await notifier.buyItem(item.id);
                    if (context.mounted && r.message.isNotEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(r.message)),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CurrencyChip extends StatelessWidget {
  const _CurrencyChip({
    required this.label,
    this.emoji,
    this.iconAsset,
  });

  final String? emoji;
  final String? iconAsset;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: AppDesignTokens.successSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppDesignTokens.borderGray),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (iconAsset != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  iconAsset!,
                  width: 22,
                  height: 22,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Text(
                    emoji ?? '•',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              )
            else
              Text(emoji ?? '•', style: const TextStyle(fontSize: 14)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PetTile extends StatelessWidget {
  const _PetTile({
    required this.pet,
    required this.unlocked,
    required this.equipped,
    required this.shards,
    required this.candy,
    required this.tier,
    required this.evolveCost,
    required this.evolveShardCost,
    required this.onEvolve,
    required this.onEquip,
    required this.onUnlockShards,
    required this.onUnlockCandy,
  });

  final WordGuardPetDef pet;
  final bool unlocked;
  final bool equipped;
  final int shards;
  final int candy;
  final int tier;
  final int evolveCost;
  final int evolveShardCost;
  final VoidCallback onEvolve;
  final VoidCallback onEquip;
  final VoidCallback onUnlockShards;
  final VoidCallback onUnlockCandy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: equipped
          ? AppDesignTokens.selectedSurface
          : AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                ForestPortrait(
                  id: pet.id.name,
                  size: 56,
                  fallback: PetMotion(
                    size: 56,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        WordGuardAssets.petIcon(pet.id),
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Text(
                          pet.emoji,
                          style: const TextStyle(fontSize: 28),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        pet.name +
                            ' · T$tier' +
                            (equipped ? ' · 出战中' : ''),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      Text(
                        pet.blurb,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (unlocked) ...<Widget>[
                  if (tier < 3)
                    TextButton(
                      onPressed: candy >= evolveCost && shards >= evolveShardCost
                          ? onEvolve
                          : null,
                      child: Text('进化 $evolveShardCost碎片+$evolveCost盒'),
                    ),
                  TextButton(
                    onPressed: equipped ? null : onEquip,
                    child: Text(equipped ? '已出战' : '出战'),
                  ),
                ],
              ],
            ),
            if (!unlocked && !pet.starter) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          shards >= pet.shardCost ? onUnlockShards : null,
                      child: Text('碎片 ${pet.shardCost}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: candy >= pet.candyCost ? onUnlockCandy : null,
                      child: Text('糖果 ${pet.candyCost}'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.owned,
    required this.candy,
    required this.onBuy,
  });

  final WordGuardItemDef item;
  final int owned;
  final int candy;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.softGray,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                WordGuardAssets.iconShieldCharm,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Text(
                  item.emoji,
                  style: const TextStyle(fontSize: 28),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${item.name} · 持有 $owned',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.textPrimary,
                    ),
                  ),
                  Text(
                    item.blurb,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: candy >= item.candyCost ? onBuy : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Image.asset(
                    WordGuardAssets.iconWordCandy,
                    width: 18,
                    height: 18,
                    errorBuilder: (_, __, ___) => const Text('🍬'),
                  ),
                  const SizedBox(width: 4),
                  Text('${item.candyCost}'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

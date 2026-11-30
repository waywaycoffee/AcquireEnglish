import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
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
                '复习攒糖果/碎片 → 收集宠物。进化、攻击、血量、护甲都看日常累计，对局里只负责开火。',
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
                    iconAsset: WordGuardAssets.uiShard,
                    fallbackEmoji: '✨',
                    label: '碎片 ${bag.shards}',
                  ),
                  const SizedBox(width: 8),
                  _CurrencyChip(
                    iconAsset: WordGuardAssets.iconShieldCharm,
                    label: '护盾 ${bag.itemCount(WordGuardItemId.shieldCharm)}',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (BuildContext context) {
                  final WordGuardCombatProfile c = bag.combatProfile;
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.softGray,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        WordGuardSprite(
                          asset: WordGuardAssets.pet(c.pet.id),
                          size: 48,
                          fallbackEmoji: c.pet.emoji,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '出战 ${c.pet.name} · ${c.stageLabel}\n'
                            'ATK ${c.atk} · HP ${c.hp} · 甲 ${c.armor} · 屏障 ${c.barrierMax}\n'
                            '累计学习 🍬${bag.lifetimeCandy} · ✨${bag.lifetimeShards} · 宠 ${bag.rosterSize}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textPrimary,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 18),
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
                  candy: bag.candy,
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
                  candy: bag.candy,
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
    required this.onEquip,
    required this.onUnlockShards,
    required this.onUnlockCandy,
  });

  final WordGuardPetDef pet;
  final bool unlocked;
  final bool equipped;
  final int shards;
  final int candy;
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
                ClipRRect(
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
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        pet.name + (equipped ? ' · 出战中' : ''),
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
                if (unlocked)
                  TextButton(
                    onPressed: equipped ? null : onEquip,
                    child: Text(equipped ? '已出战' : '出战'),
                  ),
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

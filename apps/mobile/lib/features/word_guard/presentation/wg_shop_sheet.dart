import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/word_guard_assets.dart';
import '../domain/word_guard_collectibles.dart';
import 'game/wg_skin.dart';
import 'word_guard_collectibles_provider.dart';

/// 糖果小铺：糖果换弹珠 / 进化盒 / 护盾符，是五环里的资源转换口。
Future<void> showWgCandyShop(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _WgCandyShopSheet(),
  );
}

class _WgCandyShopSheet extends ConsumerWidget {
  const _WgCandyShopSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordGuardCollectiblesState state =
        ref.watch(wordGuardCollectiblesProvider);
    final WordGuardCollectiblesNotifier notifier =
        ref.read(wordGuardCollectiblesProvider.notifier);

    Future<void> buy(Future<WordGuardEarnResult> Function() run) async {
      final WordGuardEarnResult r = await run();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
      child: WgBackdrop(
        asset: 'assets/word_guard/scene_candy_shop.webp',
        scrim: 0.05,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white70,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 10),
              WgPaper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Text(
                          '糖果小铺',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: WgPalette.ink,
                          ),
                        ),
                        const Spacer(),
                        WgCurrencyChip(
                          kind: WgCurrency.candy,
                          value: state.candy,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '学习与复习攒糖果，这里把糖果换成弹珠、进化盒和护盾。',
                      style: TextStyle(fontSize: 11, color: WgPalette.inkSoft),
                    ),
                    const SizedBox(height: 10),
                    _ShopRow(
                      emoji: '🔮',
                      title: '弹珠 ×1',
                      subtitle:
                          '20 糖 · 今日已买 ${state.marblesBoughtToday}/3 · 持有 ${state.marbles}',
                      action: '兑换',
                      enabled: state.canBuyMarbleNow,
                      onTap: () => buy(notifier.buyMarble),
                    ),
                    _ShopRow(
                      emoji: '🎁',
                      title: '进化盒 ×1',
                      subtitle: '12 糖 · 持有 ${state.boxes} · 进化 T1→T2 需 20',
                      action: '兑换',
                      enabled: state.candy >= 12,
                      onTap: () => buy(notifier.buyBoxes),
                    ),
                    _ShopRow(
                      asset: WordGuardAssets.uiIconShield,
                      title: '护盾符 ×1',
                      subtitle:
                          '18 糖 · 持有 ${state.itemCount(WordGuardItemId.shieldCharm)} · 挡一次答错',
                      action: '兑换',
                      enabled: state.candy >= 18,
                      onTap: () => buy(
                        () => notifier.buyItem(WordGuardItemId.shieldCharm),
                      ),
                    ),
                    const SizedBox(height: 6),
                    WgButton(
                      label: '关闭',
                      primary: false,
                      height: 42,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShopRow extends StatelessWidget {
  const _ShopRow({
    this.asset = '',
    this.emoji = '',
    required this.title,
    required this.subtitle,
    required this.action,
    required this.enabled,
    required this.onTap,
  });

  final String asset;
  final String emoji;
  final String title;
  final String subtitle;
  final String action;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          if (emoji.isNotEmpty)
            SizedBox(
              width: 36,
              height: 36,
              child: Center(child: Text(emoji, style: const TextStyle(fontSize: 24))),
            )
          else
            Image.asset(
              asset,
              width: 36,
              height: 36,
              errorBuilder: (_, __, ___) => const Icon(Icons.shopping_bag),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: WgPalette.ink,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10,
                    color: WgPalette.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 84,
            child: WgButton(
              label: action,
              height: 36,
              enabled: enabled,
              onPressed: onTap,
            ),
          ),
        ],
      ),
    );
  }
}

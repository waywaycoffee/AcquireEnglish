import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/word_guard_collectibles.dart';
import 'game/wg_pet_actor.dart';
import 'wg_pet_room_screen.dart';
import 'word_guard_collectibles_provider.dart';

/// 壳层浮宠的隐藏开关：森林大厅（及从大厅 push 出去的关卡/弹珠/宠物房）
/// 自己有大宠，浮宠还会压住底部「弹珠台」入口，由 WgHallScreen 置位。
final ValueNotifier<bool> shellBuddyHidden = ValueNotifier<bool>(false);

/// App 壳层浮动出战宠：学学 / 读读 / 看看等主路径都能看见，点进宠物房。
///
/// 与伴读数字人球错开：宠在左下，球在右下。战斗 / 全屏播放时隐藏。
class PetShellBuddy extends ConsumerWidget {
  const PetShellBuddy({super.key, this.pathOverride});

  /// 壳层浮宠挂在 MaterialApp.builder 上，`GoRouterState.of` 在那个位置拿不到
  /// 当前路由，导致大厅里也浮着，压住底部「弹珠台」入口。由外层把真实路径传进来。
  final String? pathOverride;

  static bool _suppress(String path) {
    if (path.isEmpty) return false;
    if (path.startsWith('/player')) return true;
    if (path.startsWith('/episodes/')) return true;
    if (path.startsWith('/ear-grind/play')) return true;
    if (path.startsWith('/ai-tutor/session')) return true;
    if (path.startsWith('/private-tutor')) return true;
    // 玩玩大厅 / 关卡 / 弹珠已有大宠，不再叠小浮宠。
    if (path == AppNavDestination.battle.route ||
        path.startsWith('${AppNavDestination.battle.route}/')) {
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<bool>(
      valueListenable: shellBuddyHidden,
      builder: (BuildContext context, bool hidden, Widget? _) {
        if (hidden) return const SizedBox.shrink();
        return _buildBuddy(context, ref);
      },
    );
  }

  Widget _buildBuddy(BuildContext context, WidgetRef ref) {
    String path = pathOverride ?? '';
    if (path.isEmpty) {
      try {
        path = GoRouterState.of(context).uri.path;
      } catch (_) {
        path = '';
      }
    }
    if (_suppress(path)) return const SizedBox.shrink();

    final WordGuardCollectiblesState bag = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final WordGuardPetDef pet = petDef(bag.equippedPet);
    final double bottom = MediaQuery.paddingOf(context).bottom;

    return Positioned(
      left: 14,
      bottom: 88 + bottom,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(builder: (_) => const WgPetRoomScreen()),
            );
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: AppDesignTokens.borderGray),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                WgPetActor(
                  petId: pet.id,
                  size: 44,
                  autoMood: true,
                  halo: false,
                ),
                const SizedBox(width: 4),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      pet.name,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '陪你学',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

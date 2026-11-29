import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../authentication/presentation/account_hub_sheet.dart';
import '../../../authentication/presentation/auth_session.dart';
import '../../../home/presentation/widgets/home_membership_section.dart';
import '../../../membership/presentation/pro_member_badge.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../sync/data/user_assets_service.dart';
import '../../../sync/presentation/user_assets_provider.dart';

/// Account hero for 我的 first screen (Pencil confirm-settings-product).
class SettingsAccountHeroCard extends ConsumerWidget {
  const SettingsAccountHeroCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthSessionState auth = ref.watch(authSessionProvider);
    final Color accent = AppDesignTokens.navAccent;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Map<String, dynamic>? trial =
        ref.watch(homeTrialProvider).asData?.value;
    final bool inTrial = trial?['in_trial'] == true;
    int? daysLeft;
    if (inTrial) {
      final DateTime? ends =
          DateTime.tryParse('${trial?['trial_ends_at'] ?? ''}');
      if (ends != null) {
        final Duration diff = ends.toUtc().difference(DateTime.now().toUtc());
        daysLeft = diff.isNegative ? 0 : diff.inDays + 1;
      }
    }
    final UserAssetsSnapshot? assets =
        ref.watch(userAssetsProvider).asData?.value;
    final bool isPro = isProMembership(assets?.activeMembership);

    if (!auth.isLoggedIn) {
      return Material(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => context.push(SGRoute.login.route),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppDesignTokens.navAccentSoft,
                  child: Icon(Icons.person_outline_rounded, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '登录爱快账号',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '同步进度 · 词书 · 会员权益',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  '去登录 ›',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final String name = auth.displayName.trim().isEmpty
        ? (auth.email.trim().isEmpty ? '爱快用户' : auth.email)
        : auth.displayName.trim();
    final String serial = auth.memberNo.trim();

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showAccountHubSheet(context, ref),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 26,
                backgroundColor: AppDesignTokens.navAccentSoft,
                child: Text(
                  name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'A',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    if (serial.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        '注册序号 $serial',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 6),
                    if (isPro)
                      const ProMemberBadge(compact: true)
                    else if (inTrial)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: accent),
                        ),
                        child: Text(
                          daysLeft == null
                              ? '试用中'
                              : '试用剩 $daysLeft 天',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                          ),
                        ),
                      )
                    else
                      Text(
                        '未开通 Pro',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                  ],
                ),
              ),
              Text(
                '管理账户 ›',
                style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pro membership summary card on 我的 first screen.
class SettingsMembershipCard extends ConsumerWidget {
  const SettingsMembershipCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthSessionState auth = ref.watch(authSessionProvider);
    final Color accent = AppDesignTokens.navAccent;
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final UserAssetsSnapshot? assets =
        ref.watch(userAssetsProvider).asData?.value;
    final bool isPro = isProMembership(assets?.activeMembership);
    final Map<String, dynamic>? trial =
        ref.watch(homeTrialProvider).asData?.value;
    final bool inTrial = trial?['in_trial'] == true;
    final int coachMinutes = assets?.coachMinutes ?? 0;

    String subtitle = 'FSRS 词书 · 磨耳朵 · 完整学习报告';
    if (auth.isLoggedIn && inTrial && !isPro) {
      subtitle = '试用含完整权益 · 陪练额度 ${coachMinutes} 分钟';
    } else if (isPro) {
      subtitle = 'Pro 有效 · 陪练额度 ${coachMinutes} 分钟';
    }

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          if (!auth.isLoggedIn) {
            context.push(SGRoute.login.route);
            return;
          }
          context.push(SGRoute.membership.route);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.55)),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Pro 会员',
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isPro ? '续费' : '开通 / 续费',
                  style: TextStyle(
                    color: AppDesignTokens.onAccent,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

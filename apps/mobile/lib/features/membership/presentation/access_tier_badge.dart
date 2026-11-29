import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/content_access.dart';

/// Small 免费 / 会员 chip for catalog rows. Dark-first via [AppDesignTokens].
class AccessTierBadge extends StatelessWidget {
  const AccessTierBadge({
    required this.tier,
    this.compact = false,
    super.key,
  });

  final ResourceAccessTier tier;
  final bool compact;

  bool get _free => tier == ResourceAccessTier.free;

  @override
  Widget build(BuildContext context) {
    final Color background =
        _free ? AppDesignTokens.successSoft : AppDesignTokens.navAccentSoft;
    final Color foreground =
        _free ? AppDesignTokens.brandGreenDark : AppDesignTokens.navAccent;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.45)),
      ),
      child: Text(
        _free ? '免费' : '会员',
        style: TextStyle(
          color: foreground,
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
    );
  }
}

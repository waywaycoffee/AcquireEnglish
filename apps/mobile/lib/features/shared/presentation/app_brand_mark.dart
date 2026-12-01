import 'package:flutter/material.dart';

import 'pad/app_design_tokens.dart';

/// Top-left logo + slogan used by the phone icon rail and pad sidebar.
class AppBrandMark extends StatelessWidget {
  const AppBrandMark({
    super.key,
    this.compact = false,
    this.iconSize,
  });

  /// Narrow left rail: logo stacked above short Chinese lines.
  final bool compact;

  /// Override logo size; defaults suit rail (32) vs sidebar (44–50 via compact).
  final double? iconSize;

  static const String sloganZh = '学英语，就爱快';
  static const String sloganEn = 'AcquireEnglish';
  static const String fullSlogan = '$sloganZh $sloganEn';
  static const String iconAsset = 'assets/img/app_icon.png';

  @override
  Widget build(BuildContext context) {
    return compact ? _buildCompact() : _buildExpanded();
  }

  Widget _buildCompact() {
    final double size = iconSize ?? 32;
    return Tooltip(
      message: fullSlogan,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(
              iconAsset,
              width: size,
              height: size,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '学英语',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.brandTeal,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          Text(
            '就爱快',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.brandTeal,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpanded() {
    final double size = iconSize ?? 48;
    final bool tight = size <= 44;
    return Tooltip(
      message: fullSlogan,
      child: Row(
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppDesignTokens.skyLight,
              borderRadius: BorderRadius.all(Radius.circular(tight ? 16 : 18)),
              boxShadow: AppDesignTokens.toyCardShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(tight ? 16 : 18)),
              child: SizedBox(
                width: size,
                height: size,
                child: Image.asset(iconAsset, fit: BoxFit.cover),
              ),
            ),
          ),
          SizedBox(width: tight ? 10 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  sloganZh,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: tight ? 15 : 17,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                    color: AppDesignTokens.brandGreenDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sloganEn,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: tight ? 11 : 12,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    letterSpacing: 0.2,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

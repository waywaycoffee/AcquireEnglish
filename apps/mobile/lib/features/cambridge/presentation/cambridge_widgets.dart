import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

class CambridgeSurface extends StatelessWidget {
  const CambridgeSurface({
    super.key,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    required this.child,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final Widget body = Padding(padding: padding, child: child);
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: body,
        ),
      ),
    );
  }
}

class CambridgeSectionTitle extends StatelessWidget {
  const CambridgeSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: AppDesignTokens.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w900,
      ),
    );
  }
}

class CambridgeStatusChip extends StatelessWidget {
  const CambridgeStatusChip({required this.ready, super.key});

  final bool ready;

  @override
  Widget build(BuildContext context) {
    final Color color = ready
        ? AppDesignTokens.brandTeal
        : AppDesignTokens.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ready
            ? AppDesignTokens.successSoft
            : AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        ready ? '可打开' : '抽取中',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

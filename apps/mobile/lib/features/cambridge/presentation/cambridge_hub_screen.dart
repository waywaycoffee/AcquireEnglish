import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../domain/cambridge_catalog.dart';
import 'cambridge_widgets.dart';

/// KET / PET / FCE home. [embedded] drops the scaffold so 学学 can host it.
class CambridgeHubScreen extends StatelessWidget {
  const CambridgeHubScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final Widget body = ListView(
      padding: EdgeInsets.fromLTRB(16, embedded ? 8 : 12, 16, 28),
      children: <Widget>[
        Text(
          '剑桥英语',
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w900,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '选择 KET、PET 或 FCE，从词汇和专项训练开始，再做两套计时短模考，按解析重练错题。',
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 13,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 16),
        for (final CambridgeLevel level in kCambridgeLevels) ...<Widget>[
          _LevelCard(level: level),
          const SizedBox(height: 12),
        ],
      ],
    );
    if (embedded) return body;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        title: const Text('剑桥英语'),
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: AppDesignTokens.textPrimary,
        elevation: 0,
      ),
      body: body,
    );
  }
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({required this.level});

  final CambridgeLevel level;

  @override
  Widget build(BuildContext context) {
    return CambridgeSurface(
      onTap: () => context.push(cambridgeLevelRoute(level.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                level.code,
                style: TextStyle(
                  color: AppDesignTokens.navAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${level.cefr} · ${level.examName}',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Icon(
                Icons.chevron_right,
                color: AppDesignTokens.textSecondary,
                size: 20,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            level.blurb,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${level.durationLabel} · ${level.wordTargetLabel}',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

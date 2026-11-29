import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/module_access.dart';
import 'premium_gate.dart';

/// Covers a member-only video tool (LS100 and similar) until 高级会员 is active.
class VideoMemberFeatureShield extends ConsumerStatefulWidget {
  const VideoMemberFeatureShield({
    required this.child,
    required this.label,
    super.key,
  });

  final Widget child;
  final String label;

  @override
  ConsumerState<VideoMemberFeatureShield> createState() =>
      _VideoMemberFeatureShieldState();
}

class _VideoMemberFeatureShieldState
    extends ConsumerState<VideoMemberFeatureShield> {
  bool _loading = true;
  bool _allowed = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_check);
  }

  Future<void> _check() async {
    final bool allowed = await resolveModuleUnlocked(ref, 'video');
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _allowed) return widget.child;
    return GestureDetector(
      onTap: () => showAdvancedMembershipGate(
        context,
        kind: PremiumGateKind.videoFeature,
      ),
      child: Stack(
        children: <Widget>[
          IgnorePointer(child: Opacity(opacity: 0.45, child: widget.child)),
          Positioned(
            top: 8,
            right: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppDesignTokens.navAccentSoft,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AppDesignTokens.navAccent.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                '会员 · ${widget.label}',
                style: TextStyle(
                  color: AppDesignTokens.navAccent,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

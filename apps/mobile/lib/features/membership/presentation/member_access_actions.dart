import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/module_access.dart';
import 'premium_gate.dart';

/// 高级会员, or a legacy module card that is still active for [moduleCode].
Future<bool> ensureMemberModule(
  WidgetRef ref,
  BuildContext context, {
  required String moduleCode,
  required PremiumGateKind kind,
}) async {
  if (kFreeModuleCodes.contains(moduleCode.trim())) return true;
  final bool unlocked = await resolveModuleUnlocked(ref, moduleCode);
  if (unlocked) return true;
  if (context.mounted) {
    await showAdvancedMembershipGate(context, kind: kind);
  }
  return false;
}

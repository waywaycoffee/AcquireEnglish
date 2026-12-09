import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../sync/data/acquire_api_client.dart';
import '../presentation/premium_gate.dart';
import 'free_trial_seeds.dart';

export 'free_trial_seeds.dart'
    show kFreePersonalUploadSlotsMin, kModuleFreePreviewCount;

final Map<String, DateTime> _moduleUnlockUntil = <String, DateTime>{};

/// 阶段性全免费：true 时所有模块/功能先对所有人开放，跳过 Pro 与模块权益校验。
/// 恢复收费时置为 false，回到原权益判断链路。
const bool kFreeAccessMode = true;

/// True when this process already confirmed [moduleCode] recently.
bool isModuleUnlockCached(String moduleCode) {
  final DateTime? until = _moduleUnlockUntil[moduleCode.trim()];
  return until != null && until.isAfter(DateTime.now());
}

void rememberModuleUnlock(String moduleCode) {
  _moduleUnlockUntil[moduleCode.trim()] =
      DateTime.now().add(const Duration(minutes: 30));
}

/// Codes aligned with `services/api/.../commerce/catalog.py` MODULE_DEFS.
const Map<String, String> kModuleTitlesZh = <String, String>{
  'video': '视频模块',
  'reading': '阅读模块',
  'exam': '考试模块',
  'vocab': '单词 / 词书',
  'digital_human': '口语入门探索版',
  'course': '课程板块',
  // Legacy content×capability codes (older clients / cached catalogs).
  'exam_reading': '考试模块',
  'exam_listening': '考试模块',
  'acquire_reading': '阅读模块',
  'acquire_listening': '视频模块',
};

/// Always unlocked without purchase (matches API FREE_MODULE_CODES).
const Set<String> kFreeModuleCodes = <String>{'vocab', 'course'};

bool isFreePreviewIndex(int index) =>
    index >= 0 && index < kModuleFreePreviewCount;

/// Legacy entitlement refs → current product buckets.
const Map<String, List<String>> kLegacyModuleAliases = <String, List<String>>{
  'exam_reading': <String>['exam'],
  'exam_listening': <String>['exam'],
  'acquire_reading': <String>['reading', 'course'],
  'acquire_listening': <String>['video'],
};

Set<String> entitlementRefsForModule(String moduleCode) {
  final String code = moduleCode.trim();
  if (code.isEmpty) return <String>{};
  final Set<String> refs = <String>{code};
  final List<String>? mapped = kLegacyModuleAliases[code];
  if (mapped != null) {
    refs.addAll(mapped);
  }
  for (final MapEntry<String, List<String>> entry
      in kLegacyModuleAliases.entries) {
    if (entry.value.contains(code)) {
      refs
        ..add(entry.key)
        ..addAll(entry.value);
    }
  }
  return refs;
}

bool assetsUnlockModule(Map<String, dynamic>? assets, String moduleCode) {
  final String code = moduleCode.trim();
  if (kFreeModuleCodes.contains(code)) return true;
  if (assets == null) return false;
  final String? membership = assets['active_membership'] as String?;
  if (membership == 'pro') return true;
  final Set<String> accepted = entitlementRefsForModule(moduleCode);
  final Object? unlocked = assets['unlocked_modules'];
  if (unlocked is List &&
      unlocked.map((Object? e) => '$e').any(accepted.contains)) {
    return true;
  }
  final Object? ents = assets['entitlements'];
  if (ents is! List) return false;
  for (final Object? row in ents) {
    if (row is! Map) continue;
    if ('${row['status']}' != 'active') continue;
    if ('${row['asset_kind']}' == 'membership' && '${row['asset_ref']}' == 'pro') {
      return true;
    }
    if ('${row['asset_kind']}' == 'module' &&
        accepted.contains('${row['asset_ref']}')) {
      return true;
    }
  }
  return false;
}

/// Resolves full module unlock (Pro / trial / module 年卡·月卡).
Future<bool> resolveModuleUnlocked(WidgetRef ref, String moduleCode) async {
  if (kFreeAccessMode) return true;
  if (kFreeModuleCodes.contains(moduleCode.trim())) return true;
  if (isModuleUnlockCached(moduleCode)) return true;
  if (!ref.read(authSessionProvider).isLoggedIn) return false;
  try {
    final Map<String, dynamic> assets = await ref
        .read(acquireApiClientProvider)
        .getAssets()
        .timeout(const Duration(seconds: 8));
    if (assetsUnlockModule(assets, moduleCode)) {
      rememberModuleUnlock(moduleCode);
      return true;
    }
    try {
      final Map<String, dynamic> access = await ref
          .read(acquireApiClientProvider)
          .commerceModuleAccess(moduleCode)
          .timeout(const Duration(seconds: 8));
      final bool allowed = access['allowed'] == true;
      if (allowed) rememberModuleUnlock(moduleCode);
      return allowed;
    } catch (_) {
      return false;
    }
  } catch (_) {
    return false;
  }
}

/// True when the user may open this content unit (entitled or free preview).
Future<bool> resolveModuleContentAccess(
  WidgetRef ref, {
  required String moduleCode,
  bool freePreviewAllowed = false,
}) async {
  if (freePreviewAllowed) return true;
  return resolveModuleUnlocked(ref, moduleCode);
}

Future<void> showModulePaywall(
  BuildContext context, {
  required String moduleCode,
}) {
  return showAdvancedMembershipGate(
    context,
    kind: premiumGateKindForModule(moduleCode),
  );
}

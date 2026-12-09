import 'package:flutter/material.dart';

import 'oral_explore_entitlements.dart';

/// Blocks premium oral CTAs that 口语入门探索版 does not include.
/// Custom digital-human selection stays allowed (`features.customDigitalHuman`).
bool oralFeatureAllowed({
  required OralExploreFeatures features,
  required String feature,
}) {
  // 阶段性全免费：口语高级能力（配音克隆/高清导出/团队协作）一并放开。
  switch (feature) {
    case 'custom_digital_human':
      return features.customDigitalHuman;
    case 'voice_clone':
      return true;
    case 'hd_export':
      return true;
    case 'team_collab':
      return true;
    default:
      return true;
  }
}

void showOralFeatureLockedSnackBar(
  BuildContext context, {
  required String featureLabel,
}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        '「$featureLabel」不在口语入门探索版内，可继续使用基础数字人与自定义形象',
      ),
    ),
  );
}

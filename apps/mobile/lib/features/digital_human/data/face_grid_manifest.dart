import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/face_grid_expression.dart';

/// 读角色目录下的 `manifest.json`，供渲染层判断：
/// 1. 哪些表情有闭眼帧（`expressions[expr].blink`）；
/// 2. 统一底色（`bg: [r,g,b]`），用于资产未加载完时的占位底，避免先露黑再跳色。
///
/// 每个角色只读一次，结果在进程内缓存；读不到（老资产或未登记）一律当作无眨眼，
/// 端上回落到睁眼静帧，不会报错。
class FaceGridManifest {
  FaceGridManifest({
    required this.char,
    this.background,
    this.blinkExpressions = const <FaceExpression>{},
    this.midFrames = const <String, String>{},
  });

  factory FaceGridManifest._fromJson(String char, Map<String, dynamic> json) {
    Color? background;
    final List<dynamic>? bg = json['bg'] as List<dynamic>?;
    if (bg != null && bg.length >= 3) {
      background = Color.fromARGB(
        255,
        (bg[0] as num).toInt(),
        (bg[1] as num).toInt(),
        (bg[2] as num).toInt(),
      );
    }

    final Map<String, dynamic> expressions =
        (json['expressions'] as Map<String, dynamic>?) ??
            const <String, dynamic>{};
    final Set<FaceExpression> blink = <FaceExpression>{};
    final Map<String, String> mids = <String, String>{};
    for (final FaceExpression expression in FaceExpression.values) {
      final Map<String, dynamic>? row =
          expressions[expression.slug] as Map<String, dynamic>?;
      if (row == null) {
        continue;
      }
      if (row['blink'] is String) {
        blink.add(expression);
      }
      for (int level = 0; level <= expression.maxMouthLevel; level++) {
        final Object? mid = row['mid$level'];
        if (mid is String) {
          mids['${expression.slug}|$level'] = mid;
        }
      }
    }

    return FaceGridManifest(
      char: char,
      background: background,
      blinkExpressions: blink,
      midFrames: mids,
    );
  }

  final String char;

  /// 全角色统一影棚底 `#EDE9E4`，来自 `matte_assets.py` 写回的 `bg` 字段。
  final Color? background;

  final Set<FaceExpression> blinkExpressions;

  /// 表情过渡帧（光流中割）：key 为 `'<expr>|<mouthLevel>'`。
  ///
  /// 由 `tools/digital_human_coach/scripts/build_transition_frames.py` 生成，
  /// 480px，每角色 19 张（7 个非 neutral 表情 × 各自的档位数）。
  final Map<String, String> midFrames;

  bool hasBlink(FaceExpression expression) => blinkExpressions.contains(expression);

  /// Full asset path for the optical-flow mid frame, or null when missing.
  ///
  /// Manifest rows store bare filenames (`face_praise_mouth0_mid.webp`);
  /// callers must load via [Image.asset], so this always prefixes
  /// `assets/img/digital_human/<char>/` unless the value is already rooted.
  String? midFrame(FaceExpression expression, int mouthLevel) {
    final String? file = midFrames['${expression.slug}|$mouthLevel'];
    if (file == null || file.isEmpty) {
      return null;
    }
    if (file.startsWith('assets/')) {
      return file;
    }
    return '$assetRoot/$char/$file';
  }

  static const String assetRoot = 'assets/img/digital_human';

  static final Map<String, Future<FaceGridManifest>> _cache =
      <String, Future<FaceGridManifest>>{};

  static Future<FaceGridManifest> of(String char) {
    return _cache.putIfAbsent(char, () => _load(char));
  }

  static Future<FaceGridManifest> _load(String char) async {
    try {
      final String raw =
          await rootBundle.loadString('$assetRoot/$char/manifest.json');
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return FaceGridManifest(char: char);
      }
      return FaceGridManifest._fromJson(char, decoded);
    } on Object {
      return FaceGridManifest(char: char);
    }
  }

  /// 仅测试用：清缓存，避免不同用例之间串数据。
  @visibleForTesting
  static void clearCache() => _cache.clear();
}

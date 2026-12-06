import 'package:flutter/material.dart';

import '../library_mock_data.dart';

/// 测试阶段临时开关：视频卡片右上角标注片源。
/// 正式上线前把这里改成 false（或删掉角标调用）即可整体关闭。
const bool kVideoSourceBadgeEnabled = true;

/// 四类片源：自有 OSS / B站 / YouTube / 网盘（OpenList）。
enum VideoSourceKind { oss, bilibili, youtube, openlist }

/// 片源推断：优先看 sourceLabel，再退回 id / 目录特征。
/// 入库清单里已有 source_type 字段，后续接 `LibraryCourseData.sourceType`
/// 时把这里换成直接读取即可。
VideoSourceKind resolveVideoSourceKind(LibraryCourseData course) {
  return videoSourceKindFromRaw(
    '${course.sourceLabel} ${course.category} ${course.id}',
  );
}

/// 从任意片源字符串（服务端 `source` / `source_type`）推断片源。
VideoSourceKind videoSourceKindFromRaw(String rawSource) {
  final String raw = rawSource.toLowerCase();
  if (raw.contains('bilibili') || raw.contains('b站')) {
    return VideoSourceKind.bilibili;
  }
  if (raw.contains('youtube') || raw.contains('油管')) {
    return VideoSourceKind.youtube;
  }
  if (raw.contains('netdisk') ||
      raw.contains('网盘') ||
      raw.contains('openlist') ||
      raw.contains('云课程')) {
    return VideoSourceKind.openlist;
  }
  if (raw.contains('oss')) {
    return VideoSourceKind.oss;
  }
  return VideoSourceKind.oss;
}

String videoSourceLabel(VideoSourceKind kind) => switch (kind) {
  VideoSourceKind.oss => 'OSS',
  VideoSourceKind.bilibili => 'B站',
  VideoSourceKind.youtube => 'YouTube',
  VideoSourceKind.openlist => '网盘',
};

Color _badgeColor(VideoSourceKind kind) => switch (kind) {
  VideoSourceKind.oss => const Color(0xFF2C6BED),
  VideoSourceKind.bilibili => const Color(0xFFFB7299),
  VideoSourceKind.youtube => const Color(0xFFE53935),
  VideoSourceKind.openlist => const Color(0xFF6B7280),
};

/// 小角标：`● B站` 形态，用于卡片封面或元信息行。
class VideoSourceBadge extends StatelessWidget {
  const VideoSourceBadge({
    required this.course,
    this.onDark = false,
    super.key,
  }) : _rawSource = null,
       _kind = null;

  /// 直接按服务端片源字符串渲染（feed / 每日推荐等非课程条目）。
  const VideoSourceBadge.raw({
    required String source,
    this.onDark = false,
    super.key,
  }) : course = null,
       _rawSource = source,
       _kind = null;

  /// 按片源类型渲染。
  const VideoSourceBadge.kind({
    required VideoSourceKind kind,
    this.onDark = false,
    super.key,
  }) : course = null,
       _rawSource = null,
       _kind = kind;

  final LibraryCourseData? course;

  /// 深色封面用半透明底，浅色卡片用白底描边。
  final bool onDark;

  final String? _rawSource;
  final VideoSourceKind? _kind;

  VideoSourceKind get _resolved {
    if (_kind != null) {
      return _kind;
    }
    if (course != null) {
      return resolveVideoSourceKind(course!);
    }
    return videoSourceKindFromRaw(_rawSource ?? '');
  }

  @override
  Widget build(BuildContext context) {
    if (!kVideoSourceBadgeEnabled) {
      return const SizedBox.shrink();
    }
    final VideoSourceKind kind = _resolved;
    final Color color = _badgeColor(kind);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: onDark
            ? Colors.black.withValues(alpha: 0.55)
            : color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: onDark ? 0.8 : 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            videoSourceLabel(kind),
            style: TextStyle(
              fontSize: 9,
              height: 1.1,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: onDark ? Colors.white : color,
            ),
          ),
        ],
      ),
    );
  }
}

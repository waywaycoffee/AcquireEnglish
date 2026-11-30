import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../library_mock_data.dart';
import 'ensuring_course_poster.dart';

/// Pushed overlay for「频道书架」— keeps the new video-home look, never flips
/// [LibraryScreen] back to the legacy [VideoChannelTabs] hub.
class VideoChannelShelfPage extends ConsumerWidget {
  const VideoChannelShelfPage({
    required this.courses,
    required this.onOpenCourse,
    required this.onOpenBilibili,
    required this.onOpenYoutube,
    required this.onOpenDrama,
    this.onOpenFiles,
    this.onOpenDubbing,
    super.key,
  });

  final List<LibraryCourseData> courses;
  final ValueChanged<LibraryCourseData> onOpenCourse;
  final VoidCallback onOpenBilibili;
  final VoidCallback onOpenYoutube;
  final VoidCallback onOpenDrama;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenDubbing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;
    final Color accent = AppDesignTokens.navAccent;
    final Color card = AppDesignTokens.appWhite;
    final List<LibraryCourseData> imported = courses
        .where(
          (LibraryCourseData c) =>
              c.episodes.isNotEmpty ||
              c.progressPercent > 0 ||
              c.lastStudiedAtMs != null,
        )
        .take(40)
        .toList(growable: false);

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        backgroundColor: AppDesignTokens.softWhite,
        foregroundColor: ink,
        elevation: 0,
        title: Text(
          '频道书架',
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            '频道入口',
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _ChannelPill(
                label: 'B站',
                icon: Icons.smart_display_outlined,
                accent: accent,
                onTap: onOpenBilibili,
              ),
              _ChannelPill(
                label: 'YouTube',
                icon: Icons.play_circle_outline_rounded,
                accent: accent,
                onTap: onOpenYoutube,
              ),
              _ChannelPill(
                label: '美剧',
                icon: Icons.tv_outlined,
                accent: accent,
                onTap: onOpenDrama,
              ),
              if (onOpenDubbing != null)
                _ChannelPill(
                  label: '趣配音',
                  icon: Icons.mic_none_rounded,
                  accent: accent,
                  onTap: onOpenDubbing!,
                ),
              if (onOpenFiles != null)
                _ChannelPill(
                  label: '本地文件',
                  icon: Icons.folder_outlined,
                  accent: accent,
                  onTap: onOpenFiles!,
                ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            '已导入片库',
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            imported.isEmpty ? '还没有导入课程 · 从上方频道挑一部开始' : '点封面继续学习',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          if (imported.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppDesignTokens.borderGray),
              ),
              child: Column(
                children: <Widget>[
                  Icon(Icons.video_library_outlined, color: accent, size: 36),
                  const SizedBox(height: 10),
                  Text(
                    '书架空空的',
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '去 B站 / YouTube 精选里挑全英合集',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            )
          else
            for (final LibraryCourseData course in imported)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: card,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onOpenCourse(course),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppDesignTokens.borderGray),
                      ),
                      child: Row(
                        children: <Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 96,
                              height: 64,
                              child: EnsuringCoursePoster(
                                course: course,
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  libraryCourseDisplayTitle(course),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  course.progressPercent > 0
                                      ? '进度 ${course.progressPercent}% · ${course.episodes.length} 集'
                                      : '${course.episodes.length} 集',
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _ChannelPill extends StatelessWidget {
  const _ChannelPill({
    required this.label,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

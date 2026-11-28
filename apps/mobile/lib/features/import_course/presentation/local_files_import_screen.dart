import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../player/presentation/media_container_support.dart';
import '../../player/presentation/widgets/study_shell_tokens.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../data/bilibili_episode_prepare.dart';
import 'import_course_screen.dart';

enum _LocalFileFilter { all, video, subtitle }

class _LocalFileItem {
  const _LocalFileItem({
    required this.name,
    required this.meta,
    required this.date,
    required this.isVideo,
    required this.path,
    this.courseId,
    this.episodeId,
  });

  final String name;
  final String meta;
  final String date;
  final bool isVideo;
  final String path;
  final String? courseId;
  final String? episodeId;
}

/// 本地文件 / 导入 — AE coral (ref-local-files-import-approved.png).
/// Uses left phone rail via [PadScaffold]; no bottom tab bar.
class LocalFilesImportScreen extends ConsumerStatefulWidget {
  const LocalFilesImportScreen({super.key});

  static const String route = '/local-files';

  @override
  ConsumerState<LocalFilesImportScreen> createState() =>
      _LocalFilesImportScreenState();
}

class _LocalFilesImportScreenState
    extends ConsumerState<LocalFilesImportScreen> {
  final TextEditingController _link = TextEditingController();
  _LocalFileFilter _filter = _LocalFileFilter.all;
  int? _usedBytes;
  int? _totalBytes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _probeStorage();
    });
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _probeStorage() async {
    try {
      final Directory root = Directory('/storage/emulated/0');
      if (!root.existsSync()) return;
      final FileStat st = root.statSync();
      // Best-effort: sum local media we know about for "used".
      final List<_LocalFileItem> files = _collectFiles(
        ref.read(libraryCatalogProvider),
      );
      int used = 0;
      for (final _LocalFileItem f in files) {
        final File file = File(f.path);
        if (file.existsSync()) {
          used += file.lengthSync();
        }
      }
      if (!mounted) return;
      setState(() {
        _usedBytes = used;
        // Android often reports free space via StatFs; without a plugin we
        // show known media footprint vs a soft 64 GB budget so the bar moves.
        _totalBytes = st.type == FileSystemEntityType.directory
            ? (used < (64 * 1024 * 1024 * 1024)
                ? 64 * 1024 * 1024 * 1024
                : used * 2)
            : null;
      });
    } catch (_) {
      // Ignore — UI falls back to "统计本地片源".
    }
  }

  List<_LocalFileItem> _collectFiles(List<LibraryCourseData> courses) {
    final DateFormat fmt = DateFormat('MM-dd HH:mm');
    final List<_LocalFileItem> out = <_LocalFileItem>[];
    final Set<String> seen = <String>{};

    void addPath({
      required String? path,
      required bool isVideo,
      required String courseId,
      required String episodeId,
      required String fallbackName,
    }) {
      final String? raw = path?.trim();
      if (raw == null || raw.isEmpty) return;
      if (!isLocalMediaFile(raw) && !raw.startsWith('/')) return;
      if (isVideo && !isUsableLocalVideoPath(raw)) return;
      if (!isVideo && !isUsableSubtitlePath(raw)) return;
      if (!seen.add(raw)) return;
      final File file = File(raw);
      final bool exists = file.existsSync();
      final String name = p.basename(raw).isEmpty ? fallbackName : p.basename(raw);
      String meta;
      String date;
      if (exists) {
        final int bytes = file.lengthSync();
        final DateTime mtime = file.lastModifiedSync();
        meta = isVideo
            ? '${_prettyBytes(bytes)} · 本地视频'
            : '${_prettyBytes(bytes)} · 字幕';
        date = fmt.format(mtime);
      } else {
        meta = isVideo ? '路径已记录 · 文件缺失' : '字幕路径缺失';
        date = '—';
      }
      out.add(
        _LocalFileItem(
          name: name,
          meta: meta,
          date: date,
          isVideo: isVideo,
          path: raw,
          courseId: courseId,
          episodeId: episodeId,
        ),
      );
    }

    for (final LibraryCourseData course in courses) {
      for (final LibraryEpisodeItem ep in course.episodes) {
        addPath(
          path: ep.videoAsset,
          isVideo: true,
          courseId: course.id,
          episodeId: ep.id,
          fallbackName: '${course.title} · ${ep.title}',
        );
        addPath(
          path: ep.enSubtitleAsset,
          isVideo: false,
          courseId: course.id,
          episodeId: ep.id,
          fallbackName: '${ep.title}.en.srt',
        );
        addPath(
          path: ep.cnSubtitleAsset,
          isVideo: false,
          courseId: course.id,
          episodeId: ep.id,
          fallbackName: '${ep.title}.zh.srt',
        );
        for (final LibrarySubtitleTrackItem track in ep.subtitleTracks) {
          addPath(
            path: track.path,
            isVideo: false,
            courseId: course.id,
            episodeId: ep.id,
            fallbackName: '${ep.title}.${track.languageCode}.srt',
          );
        }
      }
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  List<_LocalFileItem> _visible(List<_LocalFileItem> files) {
    switch (_filter) {
      case _LocalFileFilter.video:
        return files.where((_LocalFileItem f) => f.isVideo).toList();
      case _LocalFileFilter.subtitle:
        return files.where((_LocalFileItem f) => !f.isVideo).toList();
      case _LocalFileFilter.all:
        return files;
    }
  }

  void _openItem(_LocalFileItem item) {
    if (item.courseId == null) return;
    context.push(
      Uri(
        path: '/library',
        queryParameters: <String, String>{
          'courseId': item.courseId!,
          if (item.episodeId != null) 'episodeId': item.episodeId!,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<_LocalFileItem> files = _collectFiles(
      ref.watch(libraryCatalogProvider),
    );
    final List<_LocalFileItem> items = _visible(files);
    final int videoCount = files.where((_LocalFileItem f) => f.isVideo).length;
    final int subCount = files.length - videoCount;
    final String storageLabel = () {
      if (_usedBytes == null) {
        return '本地片源 ${files.length} 个文件';
      }
      final String used = _prettyBytes(_usedBytes!);
      if (_totalBytes == null) return '已用 $used';
      return '本地媒体  $used / ${_prettyBytes(_totalBytes!)}';
    }();
    final double? storageProgress = (_usedBytes != null &&
            _totalBytes != null &&
            _totalBytes! > 0)
        ? (_usedBytes! / _totalBytes!).clamp(0.0, 1.0)
        : null;

    return PadScaffold(
      currentDestination: AppNavDestination.library,
      topBar: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
        child: Row(
          children: <Widget>[
            IconButton(
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppNavDestination.library.route);
                }
              },
              icon: Icon(Icons.arrow_back_rounded, color: colors.accent),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '本地文件',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '管理本地视频与字幕文件',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '添加',
              onPressed: () => openImportCourseExperience(context),
              icon: Icon(Icons.create_new_folder_outlined, color: colors.accent),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: <Widget>[
                Icon(Icons.cloud_upload_rounded, color: colors.accent, size: 36),
                const SizedBox(height: 8),
                Text(
                  '导入文件链接',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '支持网盘、相册链接，下载到本地',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.surfaceRaised,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.border),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _link,
                          style: TextStyle(color: colors.textPrimary),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            hintText: '网盘 / 相册 / 链接 / 本地 / 电脑',
                            hintStyle: TextStyle(color: colors.textMuted),
                          ),
                        ),
                      ),
                      Icon(Icons.link_rounded, color: colors.accent, size: 20),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.accentOn,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => openImportCourseExperience(context),
                    icon: const Icon(Icons.download_rounded),
                    label: const Text(
                      '导入',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Icon(Icons.storage_rounded, color: colors.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      storageLabel,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: storageProgress ?? 0.08,
                        minHeight: 6,
                        backgroundColor: colors.progressTrack,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => openImportCourseExperience(context),
                icon: Icon(Icons.folder_open_rounded, color: colors.accent),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              _FilterChip(
                colors: colors,
                label: '全部文件 (${files.length})',
                icon: Icons.folder_rounded,
                selected: _filter == _LocalFileFilter.all,
                onTap: () => setState(() => _filter = _LocalFileFilter.all),
              ),
              _FilterChip(
                colors: colors,
                label: '视频 ($videoCount)',
                selected: _filter == _LocalFileFilter.video,
                onTap: () => setState(() => _filter = _LocalFileFilter.video),
              ),
              _FilterChip(
                colors: colors,
                label: '字幕 ($subCount)',
                selected: _filter == _LocalFileFilter.subtitle,
                onTap: () =>
                    setState(() => _filter = _LocalFileFilter.subtitle),
              ),
              const Spacer(),
              Icon(Icons.sort_rounded, color: colors.textMuted, size: 20),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '还没有本地视频/字幕。点右上角「添加」或上方「导入」从网盘/本地导入。',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            )
          else
            for (final _LocalFileItem item in items) ...<Widget>[
              InkWell(
                onTap: () => _openItem(item),
                child: _FileRow(colors: colors, item: item),
              ),
              Divider(height: 1, color: colors.border),
            ],
        ],
      ),
    );
  }
}

String _prettyBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.colors,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final StudyShellColors colors;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: selected ? colors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(
                    icon,
                    size: 14,
                    color: selected ? colors.accent : colors.textMuted,
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? colors.accent : colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.colors, required this.item});

  final StudyShellColors colors;
  final _LocalFileItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: item.isVideo ? colors.accentSoft : colors.surfaceRaised,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: item.isVideo ? colors.accent : colors.border,
              ),
            ),
            child: Text(
              item.isVideo ? 'MP4' : 'SRT',
              style: TextStyle(
                color: item.isVideo ? colors.accent : colors.textSecondary,
                fontWeight: FontWeight.w900,
                fontSize: 11,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.name,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  item.meta,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Text(
            item.date,
            style: TextStyle(color: colors.textMuted, fontSize: 11),
          ),
          Icon(Icons.more_vert_rounded, color: colors.textMuted, size: 18),
        ],
      ),
    );
  }
}

/// Standalone body used by golden / confirm captures (no PadScaffold rail).
class LocalFilesImportBody extends StatelessWidget {
  const LocalFilesImportBody({super.key});

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Theme.of(context).brightness;
    return const LocalFilesImportScreen();
  }
}

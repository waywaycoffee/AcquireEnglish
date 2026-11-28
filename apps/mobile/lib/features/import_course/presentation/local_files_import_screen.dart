import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../player/presentation/widgets/study_shell_tokens.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import 'import_course_screen.dart';

enum _LocalFileFilter { all, video, subtitle }

class _LocalFileItem {
  const _LocalFileItem({
    required this.name,
    required this.meta,
    required this.date,
    required this.isVideo,
  });

  final String name;
  final String meta;
  final String date;
  final bool isVideo;
}

/// 本地文件 / 导入 — AE coral (ref-local-files-import-approved.png).
/// Uses left phone rail via [PadScaffold]; no bottom tab bar.
class LocalFilesImportScreen extends StatefulWidget {
  const LocalFilesImportScreen({super.key});

  static const String route = '/local-files';

  @override
  State<LocalFilesImportScreen> createState() => _LocalFilesImportScreenState();
}

class _LocalFilesImportScreenState extends State<LocalFilesImportScreen> {
  final TextEditingController _link = TextEditingController();
  _LocalFileFilter _filter = _LocalFileFilter.all;

  static const List<_LocalFileItem> _files = <_LocalFileItem>[
    _LocalFileItem(
      name: '演示视频.mp4',
      meta: '1920×1080 · 05:48 · 128 MB',
      date: '11-28 18:20',
      isVideo: true,
    ),
    _LocalFileItem(
      name: '演示视频.srt',
      meta: 'UTF-8 · 24 KB',
      date: '11-28 18:21',
      isVideo: false,
    ),
    _LocalFileItem(
      name: 'Friends.S01E01.mp4',
      meta: '1280×720 · 22:14 · 410 MB',
      date: '11-27 21:05',
      isVideo: true,
    ),
    _LocalFileItem(
      name: 'Friends.S01E01.en.srt',
      meta: 'UTF-8 · 38 KB',
      date: '11-27 21:06',
      isVideo: false,
    ),
    _LocalFileItem(
      name: 'TED_Learning_Daily.mp4',
      meta: '1920×1080 · 08:47 · 210 MB',
      date: '11-26 09:12',
      isVideo: true,
    ),
    _LocalFileItem(
      name: 'TED_Learning_Daily.zh.srt',
      meta: 'UTF-8 · 19 KB',
      date: '11-26 09:13',
      isVideo: false,
    ),
  ];

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  List<_LocalFileItem> get _visible {
    switch (_filter) {
      case _LocalFileFilter.video:
        return _files.where((_LocalFileItem f) => f.isVideo).toList();
      case _LocalFileFilter.subtitle:
        return _files.where((_LocalFileItem f) => !f.isVideo).toList();
      case _LocalFileFilter.all:
        return _files;
    }
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<_LocalFileItem> items = _visible;
    final int videoCount =
        _files.where((_LocalFileItem f) => f.isVideo).length;
    final int subCount = _files.length - videoCount;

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
                      '本地存储  128.4 GB / 512 GB',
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
                        value: 128.4 / 512,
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
                onPressed: () {},
                icon: Icon(Icons.folder_open_rounded, color: colors.accent),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              _FilterChip(
                colors: colors,
                label: '全部文件 (${_files.length})',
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
          for (final _LocalFileItem item in items) ...<Widget>[
            _FileRow(colors: colors, item: item),
            Divider(height: 1, color: colors.border),
          ],
        ],
      ),
    );
  }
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

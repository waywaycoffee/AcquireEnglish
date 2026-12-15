import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../router/app_router.dart';
import '../../import_course/presentation/import_course_screen.dart';
import '../../import_course/presentation/netdisk_import_sheet.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import 'library_catalog_provider.dart';
import 'library_mock_data.dart';

/// Pencil「本地文件」hub: source chips + local media list.
class LocalFilesHubScreen extends ConsumerStatefulWidget {
  const LocalFilesHubScreen({super.key});

  static const String route = '/library/local-files';

  @override
  ConsumerState<LocalFilesHubScreen> createState() =>
      _LocalFilesHubScreenState();
}

enum _FilesTab { all, video, subtitle }

enum _MediaKind { video, subtitle }

class _LocalMediaRow {
  const _LocalMediaRow({
    required this.kind,
    required this.name,
    required this.meta,
    required this.sideLabel,
    this.path = '',
    this.formatTag = '',
    this.bytes,
    this.modified,
    this.courseId,
    this.episodeId,
  });

  final _MediaKind kind;
  final String name;

  /// e.g. `00:08:42` / `双语` — shown after the format badge.
  final String meta;
  final String sideLabel;
  final String path;
  final String formatTag;
  final int? bytes;
  final DateTime? modified;

  /// 视频/字幕所属的课程与剧集，用来把这一行点开成播放器。
  final String? courseId;
  final String? episodeId;

  _LocalMediaRow withStat(FileStat st) => _LocalMediaRow(
        kind: kind,
        name: name,
        meta: meta,
        sideLabel: sideLabel,
        path: path,
        formatTag: formatTag,
        bytes: st.size,
        modified: st.modified,
        courseId: courseId,
        episodeId: episodeId,
      );
}

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(1)} KB';
}

String _formatModified(DateTime t) {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(t.year, t.month, t.day);
  final String hm = DateFormat('HH:mm').format(t);
  final int diff = today.difference(day).inDays;
  if (diff == 0) return '今天 $hm';
  if (diff == 1) return '昨天 $hm';
  return DateFormat('MM-dd HH:mm').format(t);
}

/// Used / total device storage in bytes via `df` (best effort).
Future<(int used, int total)?> probeDeviceStorage() async {
  try {
    final ProcessResult r = await Process.run('df', <String>[
      '-k',
      Platform.isAndroid ? '/storage/emulated/0' : '/',
    ]);
    if (r.exitCode != 0) return null;
    final List<String> rows = '${r.stdout}'
        .trim()
        .split('\n')
        .where((String l) => l.trim().isNotEmpty)
        .toList();
    if (rows.length < 2) return null;
    final List<String> cols = rows.last.trim().split(RegExp(r'\s+'));
    if (cols.length < 4) return null;
    final int? total = int.tryParse(cols[1]);
    final int? used = int.tryParse(cols[2]);
    if (total == null || used == null || total <= 0) return null;
    return (used * 1024, total * 1024);
  } catch (_) {
    return null;
  }
}

class _LocalFilesHubScreenState extends ConsumerState<LocalFilesHubScreen> {
  _FilesTab _tab = _FilesTab.all;
  (int used, int total)? _storage;
  Map<String, FileStat> _stats = const <String, FileStat>{};
  String _statKey = '';

  @override
  void initState() {
    super.initState();
    unawaited(probeDeviceStorage().then((v) {
      if (mounted) setState(() => _storage = v);
    }));
  }

  Future<void> _loadStats(List<_LocalMediaRow> rows) async {
    final Map<String, FileStat> next = <String, FileStat>{};
    for (final _LocalMediaRow r in rows.take(400)) {
      if (r.path.isEmpty || r.path.startsWith('http')) continue;
      try {
        final FileStat st = await File(r.path).stat();
        if (st.type == FileSystemEntityType.file) next[r.path] = st;
      } catch (_) {}
    }
    if (mounted) setState(() => _stats = next);
  }

  @override
  Widget build(BuildContext context) {
    final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
    final List<_LocalMediaRow> baseRows = _collectRows(courses);
    final String key = baseRows.map((_LocalMediaRow r) => r.path).join('|');
    if (key != _statKey) {
      _statKey = key;
      unawaited(_loadStats(baseRows));
    }
    final List<_LocalMediaRow> rows = baseRows
        .map(
          (_LocalMediaRow r) =>
              _stats[r.path] == null ? r : r.withStat(_stats[r.path]!),
        )
        .toList(growable: false);
    final int videoCount =
        rows.where((_LocalMediaRow r) => r.kind == _MediaKind.video).length;
    final int subtitleCount = rows.length - videoCount;
    final int mediaBytes = rows.fold<int>(
      0,
      (int a, _LocalMediaRow r) => a + (r.bytes ?? 0),
    );
    final List<_LocalMediaRow> filtered = rows.where((_LocalMediaRow r) {
      return switch (_tab) {
        _FilesTab.all => true,
        _FilesTab.video => r.kind == _MediaKind.video,
        _FilesTab.subtitle => r.kind == _MediaKind.subtitle,
      };
    }).toList(growable: false);

    return PadScaffold(
      currentDestination: AppNavDestination.library,
      showNavigation: false,
      showContinueLearning: false,
      topBar: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: '返回',
                onPressed: () => context.pop(),
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: AppDesignTokens.navAccent,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '本地文件',
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '管理本地视频与字幕',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '导入外部资源',
              key: const ValueKey<String>('hub-import-section'),
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          _SourceRow(
            onNetdisk: () => unawaited(showNetdiskImportSheet(context, ref)),
            onAlbum: () => openImportCourseExperience(context),
            onLink: () => context.push('/importCourse'),
            onLocal: () => openImportCourseExperience(context),
            onPc: () => openImportCourseExperience(context),
          ),
          const SizedBox(height: 14),
          _StorageCard(
            fileCount: rows.length,
            mediaBytes: mediaBytes,
            storage: _storage,
          ),
          const SizedBox(height: 14),
          _TabStrip(
            tab: _tab,
            allCount: rows.length,
            videoCount: videoCount,
            subtitleCount: subtitleCount,
            onChanged: (_FilesTab t) => setState(() => _tab = t),
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 36),
              child: Column(
                children: <Widget>[
                  Text(
                    '还没有本地视频或字幕',
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '用上方入口从网盘 / 本地导入到片库。',
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.navAccent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => openImportCourseExperience(context),
                    child: const Text('去导入'),
                  ),
                ],
              ),
            )
          else
            for (final _LocalMediaRow row in filtered) ...<Widget>[
              _FileTile(
                row: row,
                onTap: () => _openRow(context, row),
              ),
              Divider(height: 1, color: AppDesignTokens.borderGray),
            ],
        ],
      ),
    );
  }

  /// 点一行本地视频/字幕：直接进播放器，读本地文件 + 同集字幕。
  void _openRow(BuildContext context, _LocalMediaRow row) {
    final String? courseId = row.courseId;
    final String? episodeId = row.episodeId;
    if (courseId == null || episodeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('这条还没有关联到课程，先导入一次再播放')),
      );
      return;
    }
    context.pushNamed(
      SGRoute.player.name,
      pathParameters: <String, String>{'episodeId': episodeId},
      queryParameters: <String, String>{
        'courseId': courseId,
        'autoplay': '1',
      },
    );
  }

  List<_LocalMediaRow> _collectRows(List<LibraryCourseData> courses) {
    final List<_LocalMediaRow> out = <_LocalMediaRow>[];
    for (final LibraryCourseData course in courses) {
      for (final LibraryEpisodeItem ep in course.episodes) {
        final String base = ep.title.trim().isEmpty
            ? '${libraryCourseDisplayTitle(course)} · 第${ep.numberStr}集'
            : ep.title.trim();
        final bool hasVideo =
            (ep.videoAsset ?? '').isNotEmpty && !ep.videoMissing;
        if (hasVideo) {
          final String asset = ep.videoAsset!;
          final String ext = asset.toLowerCase().contains('.mkv')
              ? 'MKV'
              : asset.toLowerCase().contains('.mov')
              ? 'MOV'
              : 'MP4';
          out.add(
            _LocalMediaRow(
              kind: _MediaKind.video,
              name: base.toLowerCase().endsWith('.${ext.toLowerCase()}')
                  ? base
                  : '$base.${ext.toLowerCase()}',
              meta: '${ep.durationMinutes} 分钟',
              sideLabel: course.sourceLabel,
              path: asset,
              formatTag: ext,
              courseId: course.id,
              episodeId: ep.id,
            ),
          );
        }
        if (ep.hasEnglishSubtitles || ep.hasChineseSubtitles) {
          final String stem = base.replaceAll(
            RegExp(r'\.(mp4|mkv|mov)$', caseSensitive: false),
            '',
          );
          out.add(
            _LocalMediaRow(
              kind: _MediaKind.subtitle,
              name: '$stem.srt',
              meta:
                  '${ep.hasEnglishSubtitles && ep.hasChineseSubtitles ? "双语" : ep.hasEnglishSubtitles ? "英" : "中"}字幕',
              sideLabel: course.sourceLabel,
              path: ep.enSubtitleAsset ?? ep.cnSubtitleAsset ?? '',
              formatTag: 'SRT',
              courseId: course.id,
              episodeId: ep.id,
            ),
          );
        }
      }
    }
    return out;
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.onNetdisk,
    required this.onAlbum,
    required this.onLink,
    required this.onLocal,
    required this.onPc,
  });

  final VoidCallback onNetdisk;
  final VoidCallback onAlbum;
  final VoidCallback onLink;
  final VoidCallback onLocal;
  final VoidCallback onPc;

  @override
  Widget build(BuildContext context) {
    final List<(String, IconData, VoidCallback)> items =
        <(String, IconData, VoidCallback)>[
      ('网盘', Icons.cloud_outlined, onNetdisk),
      ('相册', Icons.photo_outlined, onAlbum),
      ('链接', Icons.link_rounded, onLink),
      ('本地', Icons.folder_outlined, onLocal),
      ('电脑', Icons.desktop_windows_outlined, onPc),
    ];
    return Row(
      children: <Widget>[
        for (final (String label, IconData icon, VoidCallback onTap)
            in items)
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppDesignTokens.navAccent),
                      ),
                      child: Icon(icon, color: AppDesignTokens.navAccent),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StorageCard extends StatelessWidget {
  const _StorageCard({
    required this.fileCount,
    required this.mediaBytes,
    required this.storage,
  });

  final int fileCount;
  final int mediaBytes;
  final (int used, int total)? storage;

  @override
  Widget build(BuildContext context) {
    final (int used, int total)? st = storage;
    final double? ratio = st == null ? null : (st.$1 / st.$2).clamp(0.0, 1.0);
    const String headline = '本地存储';
    final String detail = st == null
        ? (mediaBytes > 0
              ? '片库占用 ${_formatBytes(mediaBytes)} · $fileCount 个条目'
              : '已收录 $fileCount 个视频/字幕条目')
        : '${_formatBytes(st.$1)} / ${_formatBytes(st.$2)}';
    return Container(
      key: const ValueKey<String>('hub-storage-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppDesignTokens.navAccentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.sd_storage_outlined,
              color: AppDesignTokens.navAccent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  headline,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (ratio != null) ...<Widget>[
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  key: const ValueKey<String>('hub-storage-bar'),
                  value: ratio,
                  minHeight: 8,
                  color: AppDesignTokens.navAccent,
                  backgroundColor: AppDesignTokens.borderGray,
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),
          Icon(Icons.folder_outlined, color: AppDesignTokens.textSecondary),
        ],
      ),
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.tab,
    required this.onChanged,
    required this.allCount,
    required this.videoCount,
    required this.subtitleCount,
  });

  final _FilesTab tab;
  final int allCount;
  final int videoCount;
  final int subtitleCount;
  final ValueChanged<_FilesTab> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget chip(_FilesTab value, String label) {
      final bool selected = tab == value;
      return Expanded(
        child: InkWell(
          onTap: () => onChanged(value),
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? AppDesignTokens.navAccent
                        : AppDesignTokens.textSecondary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                height: 2,
                color: selected
                    ? AppDesignTokens.navAccent
                    : Colors.transparent,
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        chip(_FilesTab.all, '全部 $allCount'),
        chip(_FilesTab.video, '视频 $videoCount'),
        chip(_FilesTab.subtitle, '字幕 $subtitleCount'),
      ],
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.row, required this.onTap});

  final _LocalMediaRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool video = row.kind == _MediaKind.video;
    final Color badgeBg =
        video ? AppDesignTokens.navAccent : AppDesignTokens.softGray;
    final Color badgeFg = video ? Colors.white : AppDesignTokens.textPrimary;
    final String sizeText = row.bytes == null ? '' : _formatBytes(row.bytes!);
    final String sideTop = sizeText.isEmpty ? row.sideLabel : sizeText;
    final String sideBottom = row.modified == null
        ? (sizeText.isEmpty ? '' : row.sideLabel)
        : _formatModified(row.modified!);
    return InkWell(
      onTap: onTap,
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              video ? Icons.play_arrow_rounded : Icons.subtitles_outlined,
              color: badgeFg,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: <Widget>[
                    if (row.formatTag.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          row.formatTag,
                          style: TextStyle(
                            color: badgeFg,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '· ${row.meta}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                sideTop,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (sideBottom.isNotEmpty)
                Text(
                  sideBottom,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

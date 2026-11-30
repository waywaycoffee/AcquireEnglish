import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/presentation/module_gate.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/ear_grind_controller.dart';
import '../data/ear_grind_foreground.dart';
import 'ear_polish_theme.dart';
import 'widgets/cd_ball_widget.dart';

class EarGrindHubScreen extends ConsumerWidget {
  const EarGrindHubScreen({super.key});

  Future<void> _openPath(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String path,
  }) async {
    final String resolved = path.trim();
    if (resolved.isEmpty) return;
    final bool remote = resolved.startsWith('http://') ||
        resolved.startsWith('https://') ||
        resolved.startsWith('file:');
    if (!remote && !File(resolved).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本地文件不存在，请先在视频区导入或重新选择')),
      );
      return;
    }
    await EarGrindForeground.requestPermissions();
    final String mediaPath = resolved.startsWith('file:')
        ? Uri.parse(resolved).toFilePath()
        : resolved;
    await ref.read(earGrindProvider.notifier).open(
          EarGrindSession(
            title: title,
            mediaPath: mediaPath,
            isVideo: looksLikeVideoPath(mediaPath) ||
                (!looksLikeAudioPath(mediaPath) &&
                    !mediaPath.toLowerCase().endsWith('.m3u8')),
          ),
        );
    // Prefer shell floating CD over full-screen player.
    if (context.mounted) {
      context.go('/home');
    }
  }

  Future<void> _pickLocal(BuildContext context, WidgetRef ref) async {
    final XFile? file = await openFile(
      acceptedTypeGroups: <XTypeGroup>[
        const XTypeGroup(
          label: 'media',
          extensions: <String>[
            'mp3',
            'm4a',
            'aac',
            'wav',
            'flac',
            'ogg',
            'mp4',
            'mkv',
            'mov',
            'webm',
            'm4v',
          ],
        ),
      ],
    );
    if (file == null) return;
    final String? cached = await copyPickedMediaToCache(file.path, file.name);
    if (!context.mounted) return;
    await _openPath(
      context,
      ref,
      title: file.name,
      path: cached ?? file.path,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
    final EarGrindState grind = ref.watch(earGrindProvider);
    final List<({LibraryCourseData course, LibraryEpisodeItem ep})> playable =
        <({LibraryCourseData course, LibraryEpisodeItem ep})>[];
    for (final LibraryCourseData c in courses) {
      for (final LibraryEpisodeItem e in c.episodes) {
        final String? asset = e.videoAsset;
        if (asset == null || asset.isEmpty || e.videoMissing) continue;
        playable.add((course: c, ep: e));
      }
    }

    final CdBallPlaybackState ballState = grind.session == null
        ? CdBallPlaybackState.idle
        : (grind.playing
            ? CdBallPlaybackState.playing
            : CdBallPlaybackState.paused);
    final double progress = grind.duration.inMilliseconds <= 0
        ? 0
        : grind.position.inMilliseconds / grind.duration.inMilliseconds;

    return ModuleGate(
      moduleCode: 'video',
      title: '视频模块',
      softBrowse: true,
      child: PadScaffold(
        currentDestination: AppNavDestination.library,
        showContinueLearning: false,
        backgroundColor: EarPolishTheme.bg,
        topBar: PadTopBar(
          title: '磨耳朵',
          description: 'CD 球后台循环 · 息屏继续听',
          leading: IconButton(
            tooltip: '返回',
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/home'),
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: EarPolishTheme.textPrimary,
            ),
          ),
        ),
        body: Stack(
          children: <Widget>[
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
              children: <Widget>[
                Text(
                  '循环磨耳朵',
                  style: const TextStyle(
                    color: EarPolishTheme.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '导入音频/视频后循环听；息屏或锁屏只播声音。点右下角 CD 球可展开完整面板。',
                  style: TextStyle(
                    color: EarPolishTheme.textSecondary,
                    height: 1.45,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: EarPolishTheme.limeSoft,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: EarPolishTheme.lime.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.hearing_rounded,
                        color: EarPolishTheme.lime,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          '右下角 CD 球持续旋转 = 磨耳朵进行中，点开可调速 / 循环 / 切换素材',
                          style: TextStyle(
                            color: EarPolishTheme.lime,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  style: EarPolishTheme.primaryButton,
                  onPressed: () => _pickLocal(context, ref),
                  icon: const Icon(Icons.library_music_outlined),
                  label: const Text('导入音频 / 视频开听'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: EarPolishTheme.ghostButton,
                  onPressed: () => context.push('/importCourse'),
                  icon: const Icon(Icons.video_library_outlined),
                  label: const Text('去视频区导入课程'),
                ),
                TextButton(
                  onPressed: () => context.push('/learn/listening'),
                  child: const Text(
                    '短句磨耳朵课（入门）',
                    style: TextStyle(color: EarPolishTheme.limeMuted),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '片库可听',
                  style: TextStyle(
                    color: EarPolishTheme.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                if (playable.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: EarPolishTheme.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: EarPolishTheme.border),
                    ),
                    child: const Text(
                      '暂无已下载媒体。先导入视频或音频。',
                      style: TextStyle(color: EarPolishTheme.textSecondary),
                    ),
                  )
                else
                  for (final ({LibraryCourseData course, LibraryEpisodeItem ep})
                      item in playable.take(40))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Material(
                        color: EarPolishTheme.card,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openPath(
                            context,
                            ref,
                            title: item.ep.title,
                            path: item.ep.videoAsset!,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: EarPolishTheme.cardElevated,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.headphones_rounded,
                                    color: EarPolishTheme.lime,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        item.ep.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: EarPolishTheme.textPrimary,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.course.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: EarPolishTheme.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.play_circle_outline_rounded,
                                  color: EarPolishTheme.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
            Positioned(
              right: 18,
              bottom: 24,
              child: CdBallWidget(
                state: ballState,
                progress: progress,
                onTap: () {
                  if (grind.session != null) {
                    context.push('/ear-grind/play');
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('先选一段媒体，再点 CD 球开听')),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

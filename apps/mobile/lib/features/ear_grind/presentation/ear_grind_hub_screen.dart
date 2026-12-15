import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../daily_path/domain/oral_core_series.dart';
import '../../daily_path/presentation/oral_core_series_provider.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/presentation/module_gate.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../player/presentation/learning_resume_provider.dart';
import '../../reading/presentation/content_media_provider.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../words/domain/foundation_media.dart';
import '../data/ear_grind_controller.dart';
import '../data/ear_grind_foreground.dart';
import '../data/ear_grind_sources.dart';
import 'ear_polish_theme.dart';
import 'widgets/cd_ball_widget.dart';

class EarGrindHubScreen extends ConsumerStatefulWidget {
  const EarGrindHubScreen({
    super.key,
    this.embedded = false,
  });

  /// Inside video channel tabs: skip nested PadScaffold / ModuleGate chrome.
  final bool embedded;


  @override
  ConsumerState<EarGrindHubScreen> createState() => _EarGrindHubScreenState();
}

class _EarGrindHubScreenState extends ConsumerState<EarGrindHubScreen> {
  bool _oralCoreSeeding = false;
  String? _openingId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_ensureOralCore());
    });
  }

  Future<void> _ensureOralCore() async {
    if (_oralCoreSeeding) {
      return;
    }
    _oralCoreSeeding = true;
    try {
      final OralCoreSeries series =
          await ref.read(oralCoreSeriesProvider.future);
      await ref
          .read(libraryCatalogProvider.notifier)
          .ensureOralCoreCourse(series);
    } catch (_) {
      // Asset / API fallback may still populate later; section stays empty.
    } finally {
      _oralCoreSeeding = false;
    }
  }

  Future<void> _openItem(
    BuildContext context,
    EarGrindPlayableItem item,
  ) async {
    if (_openingId != null) {
      return;
    }
    setState(() => _openingId = item.id);
    try {
      final String? resolved = await resolveEarGrindPlayUrl(item);
      if (!context.mounted) {
        return;
      }
      if (resolved == null || resolved.isEmpty) {
        // 云端还没有这段素材的秒播副本时，别停在「暂未就绪」：
        // 直接进常规播放器按原片源（B站 / 网盘）播放。
        final LibraryCourseData? course = item.course;
        final LibraryEpisodeItem? episode = item.episode;
        if (course != null && episode != null) {
          if (!context.mounted) return;
          unawaited(context.pushNamed(
            SGRoute.player.name,
            pathParameters: <String, String>{'episodeId': episode.id},
            queryParameters: <String, String>{
              'courseId': course.id,
              'autoplay': '1',
            },
          ));
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('这段素材还没有可播放的副本，换一段试试'),
          ),
        );
        return;
      }
      await _openPath(
        context,
        title: item.title,
        path: resolved,
        isVideoHint: item.isVideo,
      );
    } finally {
      if (mounted) {
        setState(() => _openingId = null);
      }
    }
  }

  Future<void> _openPath(
    BuildContext context, {
    required String title,
    required String path,
    bool? isVideoHint,
  }) async {
    final String resolved = path.trim();
    if (resolved.isEmpty) {
      return;
    }
    final bool remote = resolved.startsWith('http://') ||
        resolved.startsWith('https://') ||
        resolved.startsWith('file:');
    if (!remote && !File(resolved).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本地文件不存在，请重新选择')),
      );
      return;
    }
    await EarGrindForeground.requestPermissions();
    final String mediaPath = resolved.startsWith('file:')
        ? Uri.parse(resolved).toFilePath()
        : resolved;
    final bool isVideo = isVideoHint ??
        (looksLikeVideoPath(mediaPath) ||
            (!looksLikeAudioPath(mediaPath) &&
                !mediaPath.toLowerCase().endsWith('.m3u8')));
    await ref.read(earGrindProvider.notifier).open(
          EarGrindSession(
            title: title,
            mediaPath: mediaPath,
            isVideo: isVideo,
          ),
        );
    if (context.mounted) {
      context.go('/home');
    }
  }

  Future<void> _pickLocal(BuildContext context) async {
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
    if (file == null) {
      return;
    }
    final String? cached = await copyPickedMediaToCache(file.path, file.name);
    if (!context.mounted) {
      return;
    }
    await _openPath(
      context,
      title: file.name,
      path: cached ?? file.path,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
    final EarGrindState grind = ref.watch(earGrindProvider);
    final LearningActivityState activity = ref.watch(learningActivityProvider);
    final ReadingLibraryState reading = ref.watch(readingLibraryProvider);
    final AsyncValue<FoundationMediaManifest> readingMedia =
        ref.watch(readingContentMediaProvider);
    final AsyncValue<OralCoreSeries> oralSeries =
        ref.watch(oralCoreSeriesProvider);
    final String? lastEpisode = ref.watch(lastLearningEpisodeProvider);

    final List<EarGrindPlayableItem> oralItems = buildEarGrindOralCoreItems(
      courses: courses,
      series: oralSeries.asData?.value,
    );
    final List<EarGrindPlayableItem> watchedItems = buildEarGrindWatchedItems(
      watchedKeys: collectWatchedVideoKeys(activity),
      courses: courses,
      lastEpisodeId: lastEpisode,
    );
    final FoundationMediaManifest manifest =
        readingMedia.asData?.value ?? FoundationMediaManifest.empty;
    final List<EarGrindPlayableItem> readingItems = buildEarGrindReadingItems(
      library: reading,
      manifest: manifest,
    );
    final List<EarGrindPlayableItem> libraryItems =
        buildEarGrindLibraryInstantItems(courses);

    final CdBallPlaybackState ballState = grind.session == null
        ? CdBallPlaybackState.idle
        : (grind.playing
            ? CdBallPlaybackState.playing
            : CdBallPlaybackState.paused);
    final double progress = grind.duration.inMilliseconds <= 0
        ? 0
        : grind.position.inMilliseconds / grind.duration.inMilliseconds;

    final Widget stack = Stack(
          children: <Widget>[
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
              children: <Widget>[
                Text(
                  '循环磨耳朵',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '优先听已缓存到云端的素材，息屏只播声音。点右下角 CD 球可调速 / 循环。',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    height: 1.45,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.selectedSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: EarPolishTheme.lime.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: <Widget>[
                      Icon(
                        Icons.hearing_rounded,
                        color: EarPolishTheme.lime,
                        size: 22,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '右下角 CD 球持续旋转 = 磨耳朵进行中；素材来自 ECS/OSS 秒播缓存',
                          style: TextStyle(
                            color: EarPolishTheme.limeMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _Section(
                  title: '短句磨耳朵',
                  caption: '英语核心口语句型9000句 · /media/course/oral_core_9000',
                  emptyHint: oralSeries.isLoading
                      ? '正在加载口语句型课…'
                      : '口语句型课暂未就绪，请稍后重试',
                  items: oralItems,
                  openingId: _openingId,
                  onTap: (EarGrindPlayableItem item) =>
                      _openItem(context, item),
                ),
                const SizedBox(height: 18),
                _Section(
                  title: '我看过的',
                  caption: 'B站 / YouTube 等已看过集数 · 优先云端缓存流',
                  emptyHint: '还没有看过可秒播的集数。去片库看几集后，会自动出现在这里。',
                  items: watchedItems,
                  openingId: _openingId,
                  onTap: (EarGrindPlayableItem item) =>
                      _openItem(context, item),
                ),
                const SizedBox(height: 18),
                _Section(
                  title: '我读过的',
                  caption: '有声小说 / 绘本朗读 · /media/reading',
                  emptyHint: readingMedia.isLoading
                      ? '正在同步有声清单…'
                      : '读过且带云端音频的书会出现在这里。',
                  items: readingItems,
                  openingId: _openingId,
                  onTap: (EarGrindPlayableItem item) =>
                      _openItem(context, item),
                ),
                const SizedBox(height: 18),
                _Section(
                  title: '片库可听',
                  caption: '仅 ECS/OSS 或本机已缓存 · 不含网盘美剧流',
                  emptyHint: '暂无云端/本机可秒播媒体。先看过视频或读过有声书即可。',
                  items: libraryItems,
                  openingId: _openingId,
                  onTap: (EarGrindPlayableItem item) =>
                      _openItem(context, item),
                ),
                const SizedBox(height: 28),
                Text(
                  '其它',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppDesignTokens.textPrimary,
                    side: BorderSide(color: AppDesignTokens.borderGray),
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => _pickLocal(context),
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('从本机选文件（次要）'),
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
        );

    if (widget.embedded) {
      return ColoredBox(color: AppDesignTokens.softWhite, child: stack);
    }
    return ModuleGate(
      moduleCode: 'video',
      title: '视频模块',
      softBrowse: true,
      child: PadScaffold(
        currentDestination: AppNavDestination.library,
        showContinueLearning: false,
        backgroundColor: AppDesignTokens.softWhite,
        topBar: PadTopBar(
          title: '磨耳朵',
          description: '云端秒播 · CD 球后台循环',
          leading: PadBackButton(
            tooltip: '返回',
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/home'),
          ),
        ),
        body: stack,
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.caption,
    required this.emptyHint,
    required this.items,
    required this.onTap,
    this.openingId,
  });

  final String title;
  final String caption;
  final String emptyHint;
  final List<EarGrindPlayableItem> items;
  final String? openingId;
  final ValueChanged<EarGrindPlayableItem> onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          caption,
          style: TextStyle(
            color: AppDesignTokens.textSecondary,
            fontSize: 12,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Text(
              emptyHint,
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          )
        else
          for (final EarGrindPlayableItem item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: AppDesignTokens.appWhite,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: openingId == null ? () => onTap(item) : null,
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
                            color: AppDesignTokens.softGray,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: openingId == item.id
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: EarPolishTheme.lime,
                                  ),
                                )
                              : Icon(
                                  item.isVideo
                                      ? Icons.headphones_rounded
                                      : Icons.menu_book_rounded,
                                  color: EarPolishTheme.lime,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppDesignTokens.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.needsEcsResolve
                                    ? '${item.subtitle} · 点按解析云端'
                                    : item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppDesignTokens.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.play_circle_outline_rounded,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/domain/content_access.dart';
import '../../membership/presentation/member_access_actions.dart';
import '../../membership/presentation/premium_gate.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

/// Blocks playback unless the episode is on the free list or the account
/// has 高级会员 (including a legacy video card that has not expired).
class VideoPlaybackGate extends ConsumerStatefulWidget {
  const VideoPlaybackGate({
    required this.episodeId,
    required this.child,
    this.courseId,
    super.key,
  });

  final String episodeId;
  final String? courseId;
  final Widget child;

  @override
  ConsumerState<VideoPlaybackGate> createState() => _VideoPlaybackGateState();
}

class _VideoPlaybackGateState extends ConsumerState<VideoPlaybackGate> {
  bool _allowed = false;

  @override
  void initState() {
    super.initState();
    if (kFreeAccessMode) {
      _allowed = true;
    } else {
      Future.microtask(_check);
    }
  }

  @override
  void didUpdateWidget(covariant VideoPlaybackGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episodeId != widget.episodeId ||
        oldWidget.courseId != widget.courseId) {
      Future.microtask(_check);
    }
  }

  LibraryCourseData? _course() {
    final List<LibraryCourseData> courses = ref.read(libraryCatalogProvider);
    final String? courseId = widget.courseId?.trim();
    if (courseId != null && courseId.isNotEmpty) {
      for (final LibraryCourseData course in courses) {
        if (course.id == courseId) return course;
      }
    }
    for (final LibraryCourseData course in courses) {
      for (final LibraryEpisodeItem episode in course.episodes) {
        if (episode.id == widget.episodeId) return course;
      }
    }
    return null;
  }

  LibraryEpisodeItem? _episode(LibraryCourseData? course) {
    if (course == null) return null;
    for (final LibraryEpisodeItem episode in course.episodes) {
      if (episode.id == widget.episodeId) return episode;
    }
    return null;
  }

  bool _freeNow() {
    final LibraryCourseData? course = _course();
    final LibraryEpisodeItem? episode = _episode(course);
    final String number = episode?.numberStr ?? '';
    return videoResourceIsFree(
      courseId: course?.id ?? widget.courseId ?? '',
      episodeId: episode?.id ?? widget.episodeId,
      urls: <String>[
        episode?.sourceUrl ?? '',
        episode?.videoAsset ?? '',
      ],
      pageHint: int.tryParse(number.trim()),
    );
  }

  Future<void> _check() async {
    if (_freeNow()) {
      if (!mounted) return;
      setState(() => _allowed = true);
      return;
    }
    final bool allowed = await ensureMemberModule(
      ref,
      context,
      moduleCode: 'video',
      kind: PremiumGateKind.video,
    );
    if (!mounted) return;
    setState(() => _allowed = allowed);
    if (!allowed && mounted && context.canPop()) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed) return widget.child;
    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      body: const Center(child: CircularProgressIndicator()),
    );
  }
}

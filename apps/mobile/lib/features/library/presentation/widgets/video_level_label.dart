import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library_mock_data.dart';
import '../video_difficulty_provider.dart';

class VideoLevelLabel extends ConsumerWidget {
  const VideoLevelLabel({required this.course, super.key});

  final LibraryCourseData course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String label = ref.watch(
      videoDifficultyProvider.select(
        (VideoDifficultyState state) => audienceLabel(course, state[course.id]),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xE61B2940),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ),
      ),
    );
  }
}

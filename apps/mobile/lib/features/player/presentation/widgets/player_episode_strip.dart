import 'package:flutter/material.dart';

import '../../../library/presentation/library_mock_data.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';

class PlayerEpisodeStrip extends StatelessWidget {
  const PlayerEpisodeStrip({
    required this.episodes,
    required this.activeEpisodeId,
    required this.onOpenEpisode,
    super.key,
  });

  final List<LibraryEpisodeItem> episodes;
  final String activeEpisodeId;
  final ValueChanged<LibraryEpisodeItem> onOpenEpisode;

  @override
  Widget build(BuildContext context) {
    if (episodes.isEmpty) {
      return const SizedBox.shrink();
    }

    final int activeIndex = episodes.indexWhere(
      (LibraryEpisodeItem episode) => episode.id == activeEpisodeId,
    );
    final LibraryEpisodeItem active = activeIndex < 0
        ? episodes.first
        : episodes[activeIndex];
    final int shownIndex = activeIndex < 0 ? 0 : activeIndex;

    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _showEpisodePicker(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.video_library_rounded,
                size: 18,
                color: AppDesignTokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      active.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '合集 · 共 ${episodes.length} 集 · 第 ${shownIndex + 1} 集',
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '查看全部',
                style: TextStyle(
                  color: AppDesignTokens.isDark
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.brandGreenDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showEpisodePicker(BuildContext context) async {
    final LibraryEpisodeItem? selected = await showDialog<LibraryEpisodeItem>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppDesignTokens.appWhite,
          title: Text(
            '选择剧集',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          content: SizedBox(
            width: 420,
            height: 420,
            child: ListView.separated(
              itemCount: episodes.length,
              itemBuilder: (BuildContext context, int index) {
                final LibraryEpisodeItem episode = episodes[index];
                final bool active = episode.id == activeEpisodeId;
                return ListTile(
                  leading: Icon(
                    active
                        ? Icons.play_circle_filled_rounded
                        : Icons.play_circle_outline_rounded,
                    color: active
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textSecondary,
                  ),
                  title: Text('第 ${episode.numberStr} 集'),
                  subtitle: Text(
                    episode.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: active ? const Text('当前') : null,
                  onTap: () => Navigator.of(context).pop(episode),
                );
              },
              separatorBuilder: (_, __) => const Divider(height: 1),
            ),
          ),
        );
      },
    );
    if (selected != null) {
      onOpenEpisode(selected);
    }
  }
}

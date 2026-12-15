import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

/// 看看首页与视频库共用的双列货架。
///
/// 首页原本就是这套「封面 + 等级标签 + 左下角胶囊 + 标题」的卡片和固定的
/// 列高节奏；视频库过去用另一套瀑布流（更高的卡片、白底卡片包住文字），
/// 两处观感不一致。现在两边都走这里，改一处即同时生效。
class WatchShelfEntry {
  const WatchShelfEntry({
    required this.poster,
    required this.title,
    required this.onTap,
    this.topLeft,
    this.pills = const <String>[],
    this.footer,
  });

  /// 封面（会被 8px 圆角裁切并填满卡片上半部分）。
  final Widget poster;
  final String title;
  final VoidCallback onTap;

  /// 封面左上角的标签（例如分级标签）。
  final Widget? topLeft;

  /// 封面左下角的小胶囊，例如「刚看过」「合集 · 共 12 集」。
  final List<String> pills;

  /// 标题下的强调行，例如油管难度阶梯。
  final String? footer;
}

class WatchShelfGrid extends StatelessWidget {
  const WatchShelfGrid({super.key, required this.entries});

  final List<WatchShelfEntry> entries;

  @override
  Widget build(BuildContext context) {
    final List<WatchShelfEntry> left = <WatchShelfEntry>[];
    final List<WatchShelfEntry> right = <WatchShelfEntry>[];
    for (int i = 0; i < entries.length; i++) {
      (i.isEven ? left : right).add(entries[i]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: _ShelfColumn(entries: left, tall: true)),
        const SizedBox(width: 8),
        Expanded(child: _ShelfColumn(entries: right, tall: false)),
      ],
    );
  }
}

class _ShelfColumn extends StatelessWidget {
  const _ShelfColumn({required this.entries, required this.tall});

  final List<WatchShelfEntry> entries;
  final bool tall;

  double _heightAt(int i) =>
      tall ? (i.isEven ? 168 : 132) : (i.isEven ? 148 : 156);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < entries.length; i++) ...<Widget>[
          WatchShelfCard(entry: entries[i], height: _heightAt(i)),
          if (i != entries.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class WatchShelfCard extends StatelessWidget {
  const WatchShelfCard({
    super.key,
    required this.entry,
    required this.height,
  });

  final WatchShelfEntry entry;
  final double height;

  @override
  Widget build(BuildContext context) {
    final String? footer = entry.footer;
    return InkWell(
      onTap: entry.onTap,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ColoredBox(
                    color: AppDesignTokens.softGray,
                    child: entry.poster,
                  ),
                  if (entry.topLeft != null)
                    Positioned(
                      left: 8,
                      right: 36,
                      top: 8,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: entry.topLeft,
                      ),
                    ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppDesignTokens.appWhite,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  if (entry.pills.isNotEmpty)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      right: 8,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final String pill in entry.pills)
                            WatchShelfPill(label: pill),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            entry.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (footer != null && footer.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              footer,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class WatchShelfPill extends StatelessWidget {
  const WatchShelfPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            color: AppDesignTokens.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
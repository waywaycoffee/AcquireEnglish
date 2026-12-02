import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';

import '../../../router/app_router.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../daily_review/presentation/review_clip_player_sheet.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../membership/presentation/pro_member_badge.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../phrases/presentation/phrase_book_provider.dart';
import '../../player/presentation/ocr_subtitle_sampler.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../shared/presentation/tab_switch_placeholder.dart';
import '../../sync/data/user_assets_service.dart';
import '../../sync/presentation/user_assets_provider.dart';
import '../domain/scene_memory_rules.dart';
import '../domain/syllabus_book.dart';
import '../domain/word_review_settings.dart';
import 'syllabus_books_provider.dart';
import 'word_book_provider.dart';
import 'word_video_relink.dart';

/// 《情景记忆》— favorites hub for words / phrases / sentences with source.
///
/// When [embedded] is true (Growth hub tab), skips [PadScaffold] chrome.
class FavoriteWordBookScreen extends ConsumerStatefulWidget {
  const FavoriteWordBookScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<FavoriteWordBookScreen> createState() =>
      _FavoriteWordBookScreenState();
}

class _FavoriteWordBookScreenState
    extends ConsumerState<FavoriteWordBookScreen> {
  String _query = '';
  String _kind = '全部';
  String _scene = '全部场景';
  /// 收藏生词 = active; 我已学会 = archived/known scene favorites.
  String _section = '收藏生词';
  bool _paintReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
    });
  }

  bool _matches(String text, String query) {
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return q
        .split(RegExp(r'\s+'))
        .every((String part) => text.toLowerCase().contains(part));
  }

  String _sceneForPhrase(PhraseEntry phrase) {
    final String id = phrase.episodeId ?? '';
    if (id.startsWith('scene:') || phrase.course == '数字人识物') {
      return '拍照';
    }
    if (id.startsWith('reading:') || phrase.course.startsWith('阅读')) {
      return '阅读';
    }
    if (id.isNotEmpty) return '视频';
    return '其他';
  }

  String _sceneForWord(WordOccurrence? source) {
    if (source == null) return '其他';
    if (source.mediaKind == '文章') return '阅读';
    final String kind = source.mediaKind.trim();
    if (kind.isEmpty) return '视频';
    return kind;
  }

  List<_SavedItem> _buildItems() {
    final bool learnedSection = _section == '我已学会';
    final List<SyllabusBook> books = ref.watch(syllabusBooksProvider).all;
    final List<_SavedItem> items = <_SavedItem>[];
    for (final WordEntry word in ref.watch(wordBookProvider)) {
      if (!word.favorite) continue;
      // Require real scene metadata (video/reading/photo). Cloud stubs stay out.
      if (!hasRealSceneEncounter(word)) continue;
      final bool learned = isSceneMemoryLearned(word);
      if (learnedSection != learned) continue;
      final String kind = switch (word.kind) {
        VocabCardKind.word => '单词',
        VocabCardKind.phrase => '短语',
        VocabCardKind.pattern => '句子',
      };
      if (_kind != '全部' && _kind != kind) continue;
      final WordOccurrence? source = word.occurrences
          .where(isRealSceneOccurrence)
          .firstOrNull;
      final String scene = _sceneForWord(source);
      if (_scene != '全部场景' && _scene != scene) continue;
      final String sourceLabel = source == null
          ? ''
          : '${source.course} · ${source.episode}';
      final String sentence = source?.earliestContext?.sentence ??
          source?.sentence ??
          '';
      if (!_matches(
        '${word.word} ${word.primaryGloss} $sourceLabel $sentence',
        _query,
      )) {
        continue;
      }
      final DateTime? date = word.collectedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(word.collectedAtMs!);
      final List<String> bookTitles = wordBookTitlesForLemma(word.word, books);
      items.add(
        _SavedItem(
          title: word.word,
          translation: word.primaryGloss,
          kind: kind,
          scene: scene,
          source: sourceLabel,
          sentence: sentence,
          date: date,
          word: word.word,
          phrase: null,
          encounterTimes: realEncounterTimes(word),
          sceneCount: realSceneCount(word),
          bookTitles: bookTitles,
        ),
      );
    }
    // Phrases/sentences only in active 收藏; archived phrases stay in phrase book.
    if (!learnedSection) {
      for (final PhraseEntry phrase in ref.watch(phraseBookProvider)) {
        if (phrase.archived) continue;
        final String? episodeId = phrase.episodeId?.trim();
        if (episodeId == null ||
            episodeId.isEmpty ||
            episodeId == kRemoteCloudEpisodeId) {
          continue;
        }
        final String kind = reviewKindForPhraseEntry(phrase) == ReviewKind.sentence
            ? '句子'
            : '短语';
        if (_kind != '全部' && _kind != kind) continue;
        final String scene = _sceneForPhrase(phrase);
        if (_scene != '全部场景' && _scene != scene) continue;
        final String sourceLabel = <String>[
          phrase.course,
          phrase.episode,
        ].where((String name) => name.isNotEmpty).join(' · ');
        if (!_matches(
          '${phrase.english} ${phrase.chinese} $sourceLabel',
          _query,
        )) {
          continue;
        }
        final DateTime? date = DateTime.tryParse(phrase.collectedAt ?? '');
        items.add(
          _SavedItem(
            title: phrase.english,
            translation: phrase.chinese,
            kind: kind,
            scene: scene,
            source: sourceLabel,
            sentence: phrase.english,
            date: date,
            word: null,
            phrase: phrase,
            encounterTimes: 1,
            sceneCount: 1,
            bookTitles: const <String>[],
          ),
        );
      }
    }
    items.sort(
      (_SavedItem a, _SavedItem b) => (b.date?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.date?.millisecondsSinceEpoch ?? 0),
    );
    return items;
  }

  Future<void> _startMemorize() async {
    final UserAssetsSnapshot? assets =
        ref.read(userAssetsProvider).asData?.value;
    if (!isProMembership(assets?.activeMembership)) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          backgroundColor: AppDesignTokens.appWhite,
          title: Text(
            '《情景记忆》开始背',
            style: TextStyle(color: AppDesignTokens.textPrimary),
          ),
          content: Text(
            '浏览收藏与回看原句免费。把《情景记忆》放进遗忘曲线复习是高级功能，开通后可开始背。',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('继续浏览'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppDesignTokens.brandGreen,
                foregroundColor: AppDesignTokens.onAccent,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                context.push(SGRoute.membership.route);
              },
              child: const Text('了解会员'),
            ),
          ],
        ),
      );
      return;
    }
    if (!mounted) return;
    await context.push(
      '${SGRoute.reviewSession.route}'
      '?deck=syllabus&book=${Uri.encodeComponent(kSceneMemoryBookId)}&learn=1',
    );
  }

  void _openItem(_SavedItem item) {
    if (item.word != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FavoriteWordDetailScreen(word: item.word!),
        ),
      );
      return;
    }
    final PhraseEntry? phrase = item.phrase;
    if (phrase == null) return;
    unawaited(_showPhraseSheet(item, phrase));
  }

  Future<void> _showPhraseSheet(_SavedItem item, PhraseEntry phrase) async {
    final List<LibraryCourseData> catalog = ref.read(libraryCatalogProvider);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppDesignTokens.appWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  item.kind,
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (item.translation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    item.translation,
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ],
                if (item.source.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    item.source,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppDesignTokens.brandGreen,
                    foregroundColor: AppDesignTokens.onAccent,
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _jumpPhraseSource(catalog, phrase);
                  },
                  icon: const Icon(Icons.place_outlined),
                  label: const Text('回现场'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _jumpPhraseSource(
    List<LibraryCourseData> catalog,
    PhraseEntry phrase,
  ) {
    final String? episodeId = phrase.episodeId;
    if (episodeId != null && episodeId.startsWith('reading:')) {
      final String docId = episodeId.substring('reading:'.length);
      if (docId.isNotEmpty) {
        context.push('/reading/${Uri.encodeComponent(docId)}');
        return;
      }
    }
    final String? resolved = _resolveEpisodeId(catalog, phrase);
    if (resolved == null || resolved.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('原视频不可用，已保留原句。')),
      );
      return;
    }
    context.pushNamed(
      SGRoute.player.name,
      pathParameters: <String, String>{'episodeId': resolved},
      queryParameters: <String, String>{
        'startTime': phrase.startTime ?? phrase.time,
        'autoplay': '1',
      },
    );
  }

  String? _resolveEpisodeId(
    List<LibraryCourseData> catalog,
    PhraseEntry phrase,
  ) {
    if (phrase.episodeId != null &&
        catalog.any(
          (LibraryCourseData course) => course.episodes.any(
            (LibraryEpisodeItem episode) => episode.id == phrase.episodeId,
          ),
        )) {
      return phrase.episodeId;
    }
    for (final LibraryCourseData course in catalog) {
      if (course.title != phrase.course) continue;
      for (final LibraryEpisodeItem episode in course.episodes) {
        if (phrase.episode.contains(episode.numberStr)) return episode.id;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!_paintReady) {
      return TabSwitchPlaceholder(
        destination: widget.embedded
            ? AppNavDestination.growth
            : AppNavDestination.phrases,
        title: '情景记忆',
      );
    }
    final List<_SavedItem> items = _buildItems();
    final MaterialLocalizations locale = MaterialLocalizations.of(context);
    final Widget body = ListView.builder(
      padding: EdgeInsets.fromLTRB(
        16,
        widget.embedded ? 0 : 8,
        16,
        28,
      ),
      itemCount: items.isEmpty ? 2 : items.length + 1,
      itemBuilder: (BuildContext context, int index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TextField(
                onChanged: (String value) => setState(() => _query = value),
                style: TextStyle(color: AppDesignTokens.textPrimary),
                decoration: InputDecoration(
                  hintText: '搜索收藏的内容',
                  hintStyle: TextStyle(color: AppDesignTokens.textSecondary),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: AppDesignTokens.textSecondary,
                  ),
                  filled: true,
                  fillColor: AppDesignTokens.appWhite,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: AppDesignTokens.borderGray),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: AppDesignTokens.borderGray),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _ChipRow(
                labels: const <String>['收藏生词', '我已学会'],
                selected: _section,
                onSelect: (String value) => setState(() => _section = value),
              ),
              const SizedBox(height: 8),
              _ChipRow(
                labels: const <String>['全部', '单词', '短语', '句子'],
                selected: _kind,
                onSelect: (String value) => setState(() => _kind = value),
              ),
              const SizedBox(height: 8),
              _SceneSourceRow(
                selected: _scene,
                onSelect: (String value) => setState(() => _scene = value),
              ),
              const SizedBox(height: 14),
              if (_section == '收藏生词')
                _StartStrip(
                  count: items.length,
                  onStart:
                      items.isEmpty ? null : () => unawaited(_startMemorize()),
                )
              else
                Text(
                  '已学会的词不再高亮，可回看原场景',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                  ),
                ),
              const SizedBox(height: 14),
            ],
          );
        }
        if (items.isEmpty) {
          return const _EmptyState();
        }
        final _SavedItem item = items[index - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _MemoryCard(
            item: item,
            dateLabel: item.date == null
                ? ''
                : locale.formatShortDate(item.date!.toLocal()),
            onTap: () => _openItem(item),
          ),
        );
      },
    );

    if (widget.embedded) {
      return body;
    }

    return PadScaffold(
      currentDestination: AppNavDestination.phrases,
      topBar: PadTopBar(
        title: '情景记忆',
        description: '视频 · 阅读 · 拍照 收藏可回原句',
        actions: <Widget>[
          TextButton(
            onPressed: () => context.push('/phrases/library'),
            style: TextButton.styleFrom(
              foregroundColor: AppDesignTokens.textSecondary,
            ),
            child: const Text('短语库'),
          ),
        ],
      ),
      body: body,
    );
  }
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final String label in labels) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                selected: selected == label,
                label: Text(label),
                onSelected: (_) => onSelect(label),
                selectedColor: AppDesignTokens.selectedSurface,
                checkmarkColor: AppDesignTokens.brandGreen,
                labelStyle: TextStyle(
                  color: selected == label
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                backgroundColor: AppDesignTokens.appWhite,
                side: BorderSide(
                  color: selected == label
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.borderGray,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SceneSourceRow extends StatelessWidget {
  const _SceneSourceRow({required this.selected, required this.onSelect});

  final String selected;
  final ValueChanged<String> onSelect;

  static const List<({String label, IconData icon})> _sources =
      <({String label, IconData icon})>[
        (label: '全部场景', icon: Icons.grid_view_rounded),
        (label: '视频', icon: Icons.play_circle_outline_rounded),
        (label: '阅读', icon: Icons.menu_book_outlined),
        (label: '拍照', icon: Icons.photo_camera_outlined),
        (label: '其他', icon: Icons.more_horiz_rounded),
      ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final ({String label, IconData icon}) source in _sources)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                selected: selected == source.label,
                avatar: Icon(
                  source.icon,
                  size: 16,
                  color: selected == source.label
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.textSecondary,
                ),
                label: Text(source.label),
                onSelected: (_) => onSelect(source.label),
                selectedColor: AppDesignTokens.selectedSurface,
                checkmarkColor: AppDesignTokens.brandGreen,
                labelStyle: TextStyle(
                  color: selected == source.label
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                backgroundColor: AppDesignTokens.appWhite,
                side: BorderSide(
                  color: selected == source.label
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.borderGray,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StartStrip extends StatelessWidget {
  const _StartStrip({required this.count, required this.onStart});

  final int count;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.selectedSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.brandGreen.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.star_rounded,
            color: AppDesignTokens.brandGreen,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '$count 条收藏',
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                Text(
                  '持续积累，温故知新',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: onStart,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            child: const Text('开始背 >'),
          ),
        ],
      ),
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.item,
    required this.dateLabel,
    required this.onTap,
  });

  final _SavedItem item;
  final String dateLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    _Tag(label: item.kind),
                    const SizedBox(width: 6),
                    _Tag(label: item.scene, soft: true),
                    const Spacer(),
                    if (dateLabel.isNotEmpty)
                      Text(
                        dateLabel,
                        style: TextStyle(
                          color: AppDesignTokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  item.title,
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                  ),
                ),
                if (item.translation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    item.translation,
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ],
                if (item.sentence.isNotEmpty &&
                    item.sentence != item.title) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    item.sentence,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textPrimary,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ],
                if (item.encounterTimes > 0 || item.sceneCount > 0) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '情景再遇 ${item.encounterTimes} 次 · ${item.sceneCount} 个场景',
                    style: TextStyle(
                      color: AppDesignTokens.brandGreen,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (item.bookTitles.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final String title in item.bookTitles.take(4))
                        _Tag(label: title, soft: true),
                    ],
                  ),
                ],
                if (item.source.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    item.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.brandGreen,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.soft = false});

  final String label;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: soft ? AppDesignTokens.infoSoft : AppDesignTokens.successSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: soft ? AppDesignTokens.primaryBlue : AppDesignTokens.brandGreen,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 28),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.auto_stories_outlined,
            size: 36,
            color: AppDesignTokens.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            '还没有情景收藏',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '只显示「遇见过并收藏」的词。在视频字幕、阅读正文里点词收藏后，会带着观看时间与原视频记录出现在这里。',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedItem {
  const _SavedItem({
    required this.title,
    required this.translation,
    required this.kind,
    required this.scene,
    required this.source,
    required this.sentence,
    required this.date,
    required this.word,
    required this.phrase,
    this.encounterTimes = 0,
    this.sceneCount = 0,
    this.bookTitles = const <String>[],
  });

  final String title;
  final String translation;
  final String kind;
  final String scene;
  final String source;
  final String sentence;
  final DateTime? date;
  final String? word;
  final PhraseEntry? phrase;
  final int encounterTimes;
  final int sceneCount;
  final List<String> bookTitles;
}

int favoriteWordReviewCount(WordEntry word, Map<String, ReviewRecord> records) {
  final int current = WordPracticeMode.values.fold<int>(
    0,
    (int count, WordPracticeMode mode) =>
        count + (records[vocabFsrsKey(word.word, mode)]?.reviews ?? 0),
  );
  return current > 0
      ? current
      : (records[legacyWordFsrsKey(word.word)]?.reviews ?? word.repetitions);
}

/// One scene per distinct video/article/book (not every timeline hit).
int favoriteWordSceneCount(WordEntry word) =>
    favoriteWordDistinctScenes(word).length;

/// Same-video repeats collapse to the earliest timeline hit only.
List<({WordOccurrence occurrence, WordContext scene})>
favoriteWordDistinctScenes(WordEntry word) {
  final Map<String, ({WordOccurrence occurrence, WordContext scene})> byKey =
      <String, ({WordOccurrence occurrence, WordContext scene})>{};
  for (final WordOccurrence occurrence in word.occurrences) {
    final WordContext? scene = occurrence.earliestContext;
    if (scene == null) continue;
    final String dedupeKey = occurrence.episodeId.trim().isNotEmpty
        ? occurrence.episodeId.trim()
        : '${occurrence.course.trim()}|${occurrence.episode.trim()}';
    final ({WordOccurrence occurrence, WordContext scene})? existing =
        byKey[dedupeKey];
    if (existing == null) {
      byKey[dedupeKey] = (occurrence: occurrence, scene: scene);
      continue;
    }
    final int? existingMs = WordOccurrence.contextStartMs(existing.scene);
    final int? nextMs = WordOccurrence.contextStartMs(scene);
    if (nextMs != null && (existingMs == null || nextMs < existingMs)) {
      byKey[dedupeKey] = (occurrence: occurrence, scene: scene);
    }
  }
  return byKey.values.toList(growable: false);
}

int favoriteSceneClipStartMs(int positionMs) => positionMs < 0 ? 0 : positionMs;

class FavoriteWordDetailScreen extends ConsumerWidget {
  const FavoriteWordDetailScreen({required this.word, super.key});
  final String word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordEntry? entry = ref
        .watch(wordBookProvider)
        .where((WordEntry item) => item.word == word && item.favorite)
        .firstOrNull;
    if (entry == null) {
      return PadScaffold(
        currentDestination: AppNavDestination.phrases,
        showNavigation: false,
        topBar: PadTopBar(
          title: '情景记忆',
          leading: PadBackButton(onPressed: () => Navigator.of(context).pop()),
        ),
        body: Center(
          child: Text(
            '这个词已从情景记忆移除。',
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
        ),
      );
    }
    final int scenes = favoriteWordSceneCount(entry);
    return PadScaffold(
      currentDestination: AppNavDestination.phrases,
      showNavigation: false,
      topBar: PadTopBar(
        title: '收藏词详情',
        leading: PadBackButton(onPressed: () => Navigator.of(context).pop()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Text(
            entry.word,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            <String>[
              if ((entry.phonetic ?? '').isNotEmpty) entry.phonetic!,
              if (entry.primaryGloss.isNotEmpty) entry.primaryGloss,
            ].join('   '),
            style: TextStyle(color: AppDesignTokens.textSecondary),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppDesignTokens.navAccentSoft,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppDesignTokens.navAccent.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              '见过 $scenes 个场景',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.navAccent,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '见过的场景',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          if (scenes == 0)
            Text(
              '这个词暂无带时间轴的场景。',
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          for (final ({WordOccurrence occurrence, WordContext scene}) item
              in favoriteWordDistinctScenes(entry))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _FavoriteSceneCard(
                occurrence: item.occurrence,
                scene: item.scene,
              ),
            ),
        ],
      ),
    );
  }
}

class _FavoriteSceneCard extends ConsumerWidget {
  const _FavoriteSceneCard({required this.occurrence, required this.scene});
  final WordOccurrence occurrence;
  final WordContext scene;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<WordVideoCandidate> videos = resolveWordVideoCandidates(
      courses: ref.watch(libraryCatalogProvider),
      occurrence: occurrence,
    );
    final String? videoPath = occurrence.mediaKind == '视频' && videos.length == 1
        ? videos.single.episode.videoAsset
        : null;
    final int? positionMs = WordOccurrence.contextStartMs(scene);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (videoPath != null && positionMs != null) ...<Widget>[
            _SceneFrame(
              key: ValueKey<String>('$videoPath:$positionMs'),
              videoPath: videoPath,
              positionMs: positionMs,
            ),
            const SizedBox(height: 10),
          ],
          Text(
            '${occurrence.course} · ${occurrence.episode} · ${scene.time}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppDesignTokens.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            scene.sentence,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppDesignTokens.textPrimary,
            ),
          ),
          if (scene.chinese.isNotEmpty)
            Text(
              scene.chinese,
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          if (videoPath != null && positionMs != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppDesignTokens.brandGreen,
                ),
                onPressed: () => showReviewClipPlayerSheet(
                  context,
                  title: '${occurrence.course} · ${scene.time}',
                  videoPath: videoPath,
                  startMs: favoriteSceneClipStartMs(positionMs),
                  durationMs: 4000,
                ),
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: const Text('从时间点播放 4 秒'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '原视频不可用，已保留原句和时间点。',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SceneFrame extends StatefulWidget {
  const _SceneFrame({
    required this.videoPath,
    required this.positionMs,
    super.key,
  });
  final String videoPath;
  final int positionMs;

  @override
  State<_SceneFrame> createState() => _SceneFrameState();
}

class _SceneFrameState extends State<_SceneFrame> {
  Uint8List? image;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_capture());
  }

  Future<void> _capture() async {
    final Player player = Player();
    try {
      await player.open(Media(widget.videoPath), play: false);
      await player.seek(Duration(milliseconds: widget.positionMs));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final Uint8List? captured = await OcrSubtitleSampler.defaultCaptureFrame(
        player: player,
        videoPath: widget.videoPath,
        positionMs: widget.positionMs,
      );
      if (mounted) setState(() => image = captured);
    } catch (_) {
      // An old saved video may have moved; the sentence and time remain useful.
    } finally {
      await player.dispose();
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: image != null
              ? Image.memory(image!, fit: BoxFit.cover)
              : ColoredBox(
                  color: AppDesignTokens.softGray,
                  child: Center(
                    child: loading
                        ? const CircularProgressIndicator(strokeWidth: 2)
                        : Text(
                            '暂无时间点截图',
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                            ),
                          ),
                  ),
                ),
        ),
      );
}

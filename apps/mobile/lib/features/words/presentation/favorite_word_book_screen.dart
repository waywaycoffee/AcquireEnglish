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

/// 《情景记忆》— scalable favorites hub (Pencil scene-memory-scalable).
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
  /// 全部 | 视频 | 阅读 | 拍照 | 待复习
  String _filter = '全部';
  /// 收藏生词 | 我已学会
  String _section = '收藏生词';
  bool _compact = false;
  bool _sortAz = true;
  bool _paintReady = false;
  final ScrollController _scroll = ScrollController();
  final Map<String, GlobalKey> _letterKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _paintReady = true);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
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
    if (id.startsWith('scene:') ||
        id.startsWith('photo_tutor:') ||
        phrase.course == '数字人识物' ||
        phrase.course == '拍照识词') {
      return '拍照';
    }
    if (id.startsWith('reading:') || phrase.course.startsWith('阅读')) {
      return '阅读';
    }
    if (id.isNotEmpty) return '视频';
    return '其他';
  }

  List<_SavedItem> _buildItems() {
    final bool learnedSection = _section == '我已学会';
    final List<SyllabusBook> books = ref.watch(syllabusBooksProvider).all;
    final List<_SavedItem> items = <_SavedItem>[];
    for (final WordEntry word in ref.watch(wordBookProvider)) {
      if (!word.favorite) continue;
      if (!hasRealSceneEncounter(word)) continue;
      final bool learned = isSceneMemoryLearned(word);
      if (learnedSection != learned) continue;
      final WordOccurrence? source = word.occurrences
          .where(isRealSceneOccurrence)
          .firstOrNull;
      final String scene = sceneMemorySourceKind(source);
      final bool due = isSceneMemoryDue(word);
      if (_filter == '待复习') {
        if (learnedSection || !due) continue;
      } else if (_filter != '全部' && _filter != scene) {
        continue;
      }
      final String sourceLabel = source == null
          ? ''
          : '${source.course} · ${source.episode}'
              '${source.time.trim().isEmpty ? '' : '  ·  ${source.time}'}';
      final String sentence =
          source?.earliestContext?.sentence ?? source?.sentence ?? '';
      final List<String> bookTitles = wordBookTitlesForLemma(word.word, books);
      if (!_matches(
        '${word.word} ${word.primaryGloss} $sourceLabel $sentence '
        '${bookTitles.join(' ')}',
        _query,
      )) {
        continue;
      }
      final DateTime? date = word.collectedAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(word.collectedAtMs!);
      final String kind = switch (word.kind) {
        VocabCardKind.word => '单词',
        VocabCardKind.phrase => '短语',
        VocabCardKind.pattern => '句子',
      };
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
          dueToday: due,
          learned: learned,
        ),
      );
    }
    if (!learnedSection) {
      for (final PhraseEntry phrase in ref.watch(phraseBookProvider)) {
        if (phrase.archived) continue;
        final String? episodeId = phrase.episodeId?.trim();
        if (episodeId == null ||
            episodeId.isEmpty ||
            episodeId == kRemoteCloudEpisodeId) {
          continue;
        }
        final String kind =
            reviewKindForPhraseEntry(phrase) == ReviewKind.sentence
                ? '句子'
                : '短语';
        final String scene = _sceneForPhrase(phrase);
        if (_filter == '待复习') continue;
        if (_filter != '全部' && _filter != scene) continue;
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
            dueToday: false,
            learned: false,
          ),
        );
      }
    }
    if (_sortAz) {
      items.sort((_SavedItem a, _SavedItem b) {
        final int letter = sceneMemoryLetter(a.title)
            .compareTo(sceneMemoryLetter(b.title));
        if (letter != 0) return letter;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    } else {
      items.sort(
        (_SavedItem a, _SavedItem b) => (b.date?.millisecondsSinceEpoch ?? 0)
            .compareTo(a.date?.millisecondsSinceEpoch ?? 0),
      );
    }
    return items;
  }

  ({int active, int learned}) _sectionCounts() {
    int active = 0;
    int learned = 0;
    for (final WordEntry word in ref.watch(wordBookProvider)) {
      if (!word.favorite || !hasRealSceneEncounter(word)) continue;
      if (isSceneMemoryLearned(word)) {
        learned++;
      } else {
        active++;
      }
    }
    if (_section == '收藏生词') {
      for (final PhraseEntry phrase in ref.watch(phraseBookProvider)) {
        if (phrase.archived) continue;
        final String? episodeId = phrase.episodeId?.trim();
        if (episodeId == null ||
            episodeId.isEmpty ||
            episodeId == kRemoteCloudEpisodeId) {
          continue;
        }
        active++;
      }
    }
    return (active: active, learned: learned);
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

  void _jumpLetter(String letter) {
    final GlobalKey? key = _letterKeys[letter];
    final BuildContext? ctx = key?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.08,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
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
    final ({int active, int learned}) counts = _sectionCounts();
    final int total = counts.active + counts.learned;
    final bool learnedSection = _section == '我已学会';
    final bool pro = isProMembership(
      ref.watch(userAssetsProvider).asData?.value?.activeMembership,
    );
    final int sceneBookCount =
        ref.watch(syllabusBooksProvider).bookById(kSceneMemoryBookId)?.wordCount ??
            0;

    final List<String> letters = <String>[];
    if (_sortAz) {
      final Set<String> seen = <String>{};
      for (final _SavedItem item in items) {
        final String letter = sceneMemoryLetter(item.title);
        if (seen.add(letter)) letters.add(letter);
      }
    }

    final Widget body = Stack(
      children: <Widget>[
        ListView.builder(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            16,
            widget.embedded ? 0 : 8,
            _sortAz && letters.isNotEmpty ? 28 : 16,
            28,
          ),
          itemCount: items.isEmpty ? 2 : items.length + 1,
          itemBuilder: (BuildContext context, int index) {
            if (index == 0) {
              return _ListHeader(
                embedded: widget.embedded,
                total: total,
                activeCount: counts.active,
                learnedCount: counts.learned,
                section: _section,
                filter: _filter,
                query: _query,
                compact: _compact,
                sortAz: _sortAz,
                learnedSection: learnedSection,
                pro: pro,
                sceneBookCount: sceneBookCount,
                startEnabled: !learnedSection && counts.active > 0,
                onQuery: (String v) => setState(() => _query = v),
                onSection: (String v) => setState(() => _section = v),
                onFilter: (String v) {
                  setState(() {
                    _filter = v;
                    if (v == '待复习') _sortAz = true;
                  });
                },
                onToggleAz: () => setState(() => _sortAz = !_sortAz),
                onToggleCompact: () => setState(() => _compact = !_compact),
                onStart: () => unawaited(_startMemorize()),
              );
            }
            if (items.isEmpty) {
              return const _EmptyState();
            }
            final _SavedItem item = items[index - 1];
            final String letter = sceneMemoryLetter(item.title);
            final bool showLetterHeader = _sortAz &&
                (index == 1 ||
                    sceneMemoryLetter(items[index - 2].title) != letter);
            if (showLetterHeader) {
              _letterKeys.putIfAbsent(letter, GlobalKey.new);
            }
            final int dueInLetter = showLetterHeader
                ? items
                    .where(
                      (_SavedItem i) =>
                          sceneMemoryLetter(i.title) == letter && i.dueToday,
                    )
                    .length
                : 0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (showLetterHeader)
                  Padding(
                    key: _letterKeys[letter],
                    padding: const EdgeInsets.only(top: 6, bottom: 8),
                    child: Text(
                      dueInLetter > 0
                          ? '$letter · ${item.title} · 今日到期 $dueInLetter'
                          : letter,
                      style: TextStyle(
                        color: AppDesignTokens.brandGreen,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _compact
                      ? _CompactRow(item: item, onTap: () => _openItem(item))
                      : _MemoryCard(
                          item: item,
                          learnedSection: learnedSection,
                          onTap: () => _openItem(item),
                        ),
                ),
              ],
            );
          },
        ),
        if (_sortAz && letters.isNotEmpty)
          Positioned(
            right: 2,
            top: 160,
            bottom: 48,
            child: _AlphabetRail(
              letters: letters,
              onLetter: _jumpLetter,
            ),
          ),
      ],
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

class _ListHeader extends StatelessWidget {
  const _ListHeader({
    required this.embedded,
    required this.total,
    required this.activeCount,
    required this.learnedCount,
    required this.section,
    required this.filter,
    required this.query,
    required this.compact,
    required this.sortAz,
    required this.learnedSection,
    required this.pro,
    required this.sceneBookCount,
    required this.startEnabled,
    required this.onQuery,
    required this.onSection,
    required this.onFilter,
    required this.onToggleAz,
    required this.onToggleCompact,
    required this.onStart,
  });

  final bool embedded;
  final int total;
  final int activeCount;
  final int learnedCount;
  final String section;
  final String filter;
  final String query;
  final bool compact;
  final bool sortAz;
  final bool learnedSection;
  final bool pro;
  final int sceneBookCount;
  final bool startEnabled;
  final ValueChanged<String> onQuery;
  final ValueChanged<String> onSection;
  final ValueChanged<String> onFilter;
  final VoidCallback onToggleAz;
  final VoidCallback onToggleCompact;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (embedded) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '情景记忆',
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              TextButton(
                onPressed: onToggleCompact,
                style: TextButton.styleFrom(
                  foregroundColor: AppDesignTokens.brandGreen,
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  compact ? '卡片视图' : '紧凑视图',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            learnedSection
                ? '已学会 · 不再高亮 · 仍可回看原场景'
                : '遇见并收藏 · 可回原句 · $total 词',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
        ] else ...<Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onToggleCompact,
              style: TextButton.styleFrom(
                foregroundColor: AppDesignTokens.brandGreen,
              ),
              child: Text(
                compact ? '卡片视图' : '紧凑视图',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
        TextField(
          onChanged: onQuery,
          style: TextStyle(color: AppDesignTokens.textPrimary),
          decoration: InputDecoration(
            hintText: '搜索词 / 场景 / 词书',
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
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SectionToggle(
          activeLabel: '收藏生词 $activeCount',
          learnedLabel: '我已学会 $learnedCount',
          learnedSelected: learnedSection,
          onSelectActive: () => onSection('收藏生词'),
          onSelectLearned: () => onSection('我已学会'),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final String label in const <String>[
                '全部',
                '视频',
                '阅读',
                '拍照',
                '待复习',
                'A–Z',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _FilterPill(
                    label: label,
                    selected: label == 'A–Z' ? sortAz : filter == label,
                    onTap: () {
                      if (label == 'A–Z') {
                        onToggleAz();
                      } else {
                        onFilter(label);
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!learnedSection)
          _PlanStrip(
            sceneBookCount: sceneBookCount,
            pro: pro,
            startEnabled: startEnabled,
            onStart: onStart,
          )
        else
          Text(
            '大词表：字母索引 + 搜索 + 场景/词书筛选，避免只露出前几条',
            style: TextStyle(
              color: AppDesignTokens.textSecondary,
              fontSize: 12,
            ),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _SectionToggle extends StatelessWidget {
  const _SectionToggle({
    required this.activeLabel,
    required this.learnedLabel,
    required this.learnedSelected,
    required this.onSelectActive,
    required this.onSelectLearned,
  });

  final String activeLabel;
  final String learnedLabel;
  final bool learnedSelected;
  final VoidCallback onSelectActive;
  final VoidCallback onSelectLearned;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _SegButton(
              label: activeLabel,
              selected: !learnedSelected,
              onTap: onSelectActive,
              selectedFill: AppDesignTokens.brandGreen,
              selectedText: AppDesignTokens.softWhite,
            ),
          ),
          Expanded(
            child: _SegButton(
              label: learnedLabel,
              selected: learnedSelected,
              onTap: onSelectLearned,
              selectedFill: AppDesignTokens.selectedSurface,
              selectedText: AppDesignTokens.brandGreen,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegButton extends StatelessWidget {
  const _SegButton({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.selectedFill,
    required this.selectedText,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color selectedFill;
  final Color selectedText;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? selectedFill : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: selected ? selectedText : AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppDesignTokens.selectedSurface
          : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.brandGreen.withValues(alpha: 0.35)
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.brandGreen
                  : AppDesignTokens.textSecondary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanStrip extends StatelessWidget {
  const _PlanStrip({
    required this.sceneBookCount,
    required this.pro,
    required this.startEnabled,
    required this.onStart,
  });

  final int sceneBookCount;
  final bool pro;
  final bool startEnabled;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: AppDesignTokens.selectedSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppDesignTokens.brandGreen.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.auto_stories_rounded,
            color: AppDesignTokens.brandGreen,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '词书已同步 $sceneBookCount 词',
                  style: TextStyle(
                    color: AppDesignTokens.brandGreen,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
                Text(
                  pro
                      ? '已纳入今日遗忘曲线复习（与当前词书并行）'
                      : '浏览免费 · 点「开始背」一键纳入复习计划',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: startEnabled ? onStart : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppDesignTokens.brandGreen,
              foregroundColor: AppDesignTokens.onAccent,
              disabledBackgroundColor:
                  AppDesignTokens.brandGreen.withValues(alpha: 0.35),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            child: const Text('开始背 ›'),
          ),
        ],
      ),
    );
  }
}

class _AlphabetRail extends StatelessWidget {
  const _AlphabetRail({required this.letters, required this.onLetter});

  final List<String> letters;
  final ValueChanged<String> onLetter;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final String letter in letters)
            InkWell(
              onTap: () => onLetter(letter),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 1, horizontal: 4),
                child: Text(
                  letter,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.item,
    required this.learnedSection,
    required this.onTap,
  });

  final _SavedItem item;
  final bool learnedSection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final int progress = item.encounterTimes > kSceneMemoryEncounterGoal
        ? kSceneMemoryEncounterGoal
        : item.encounterTimes;
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        item.title,
                        style: TextStyle(
                          color: learnedSection
                              ? AppDesignTokens.textSecondary
                              : AppDesignTokens.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (!learnedSection && item.dueToday)
                      Text(
                        '今日复习',
                        style: TextStyle(
                          color: AppDesignTokens.orange,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                  ],
                ),
                if (item.translation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    learnedSection
                        ? '${item.translation}  ·  已停止高亮'
                        : item.translation,
                    style: TextStyle(color: AppDesignTokens.textSecondary),
                  ),
                ],
                if (!learnedSection) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '情景再遇 $progress/$kSceneMemoryEncounterGoal'
                    '${item.sceneCount > 0 ? ' · ${item.sceneCount} 个场景' : ''}',
                    style: TextStyle(
                      color: AppDesignTokens.brandGreen,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ] else ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '曾见 ${item.sceneCount} 个场景'
                    '${item.source.isEmpty ? '' : ' · ${item.scene}'}',
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 12,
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
                      if (item.scene.isNotEmpty &&
                          item.scene != '其他' &&
                          !learnedSection)
                        _Tag(label: item.scene, soft: true),
                    ],
                  ),
                ] else if (item.source.isNotEmpty && !learnedSection) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    item.kind == '短语' || item.kind == '句子'
                        ? '${item.kind} · ${item.source}'
                        : item.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppDesignTokens.textSecondary,
                      fontSize: 11,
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

class _CompactRow extends StatelessWidget {
  const _CompactRow({required this.item, required this.onTap});

  final _SavedItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final int progress = item.encounterTimes > kSceneMemoryEncounterGoal
        ? kSceneMemoryEncounterGoal
        : item.encounterTimes;
    final String meta = item.dueToday
        ? '$progress/$kSceneMemoryEncounterGoal · 今日到期'
        : '${item.translation.isEmpty ? item.kind : item.translation}'
            '  ·  $progress/$kSceneMemoryEncounterGoal'
            '${item.bookTitles.isNotEmpty ? ' · ${item.bookTitles.first}' : ''}';
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: item.dueToday
                            ? const Color(0xFFFFD58C)
                            : AppDesignTokens.textSecondary,
                        fontSize: 11,
                        fontWeight:
                            item.dueToday ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppDesignTokens.textSecondary,
              ),
            ],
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
        borderRadius: BorderRadius.circular(8),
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
    this.dueToday = false,
    this.learned = false,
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
  final bool dueToday;
  final bool learned;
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
    if (!isRealSceneOccurrence(occurrence)) continue;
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
    final List<SyllabusBook> books = ref.watch(syllabusBooksProvider).all;
    final List<String> bookTitles = wordBookTitlesForLemma(entry.word, books);
    final int scenes = favoriteWordSceneCount(entry);
    final int progress = sceneEncounterProgress(entry);
    final bool learned = isSceneMemoryLearned(entry);
    final bool due = isSceneMemoryDue(entry);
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
                  fontWeight: FontWeight.w900,
                  fontSize: 34,
                  color: AppDesignTokens.textPrimary,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            <String>[
              if ((entry.phonetic ?? '').isNotEmpty) entry.phonetic!,
              if (entry.primaryGloss.isNotEmpty) entry.primaryGloss,
            ].join('   '),
            style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            decoration: BoxDecoration(
              color: AppDesignTokens.selectedSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppDesignTokens.brandGreen.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  learned
                      ? '已学会 · 所有场景停止高亮'
                      : '情景再遇 $progress/$kSceneMemoryEncounterGoal'
                          '${due ? ' · 已进入今日复习' : ''}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '见过 $scenes 个场景'
                  '${bookTitles.isEmpty ? '' : ' · ${bookTitles.length} 本词书'}',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (bookTitles.isNotEmpty) ...<Widget>[
            const SizedBox(height: 18),
            Text(
              '相关词书',
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final String title in bookTitles.take(6))
                  _Tag(label: title, soft: true),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Text(
            '见过的场景',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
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
          if (!learned) ...<Widget>[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.brandGreen,
                  foregroundColor: const Color(0xFF12141A),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () async {
                  ref.read(wordBookProvider.notifier).archiveWord(entry.word);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已标记为「我已学会」，场景将停止高亮'),
                      ),
                    );
                    Navigator.of(context).pop();
                  }
                },
                child: const Text(
                  '标记为「我已学会」',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '学会后：所有场景停止高亮，卡片移入「我已学会」',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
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
    final String kind = sceneMemorySourceKind(occurrence);
    final bool isReading = kind == '阅读';
    final String? videoPath = occurrence.mediaKind == '视频' && videos.length == 1
        ? videos.single.episode.videoAsset
        : null;
    final int? positionMs = WordOccurrence.contextStartMs(scene);
    final Color kindColor =
        isReading ? AppDesignTokens.primaryBlue : AppDesignTokens.brandGreen;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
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
            '$kind · ${occurrence.course}'
            '${occurrence.episode.trim().isEmpty ? '' : ' ${occurrence.episode}'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: kindColor,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          if (scene.sentence.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '“${scene.sentence}”',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppDesignTokens.textPrimary,
                fontSize: 13,
              ),
            ),
          ],
          if (scene.chinese.isNotEmpty)
            Text(
              scene.chinese,
              style: TextStyle(color: AppDesignTokens.textSecondary),
            ),
          const SizedBox(height: 8),
          if (videoPath != null && positionMs != null)
            InkWell(
              onTap: () => showReviewClipPlayerSheet(
                context,
                title: '${occurrence.course} · ${scene.time}',
                videoPath: videoPath,
                startMs: favoriteSceneClipStartMs(positionMs),
                durationMs: 4000,
              ),
              child: Text(
                '观看 ${scene.time.isEmpty ? _fmtMs(positionMs) : scene.time}'
                ' · 回放片段 ›',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            )
          else if (isReading)
            InkWell(
              onTap: () {
                final String id = occurrence.episodeId.trim();
                if (id.startsWith('reading:')) {
                  final String docId = id.substring('reading:'.length);
                  if (docId.isNotEmpty) {
                    context.push('/reading/${Uri.encodeComponent(docId)}');
                    return;
                  }
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('原文暂不可用，已保留句子。')),
                );
              },
              child: Text(
                '段落定位 · 打开原文 ›',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            )
          else
            Text(
              '原视频不可用，已保留原句和时间点。',
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }

  String _fmtMs(int ms) {
    final int total = (ms / 1000).floor();
    final int m = total ~/ 60;
    final int s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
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

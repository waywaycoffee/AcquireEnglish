import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../reading/data/reading_cover_cache.dart';
import '../../reading/domain/reading_doc.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../reading/presentation/reading_recent_provider.dart';
import '../../reading/presentation/tap_picture_book_reader_screen.dart';
import '../../serial_manga/presentation/shared_novel_reader_screen.dart';
import '../../shared/presentation/media/cover_image.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../word_guard/presentation/wg_hall_screen.dart';
import '../../word_guard/presentation/wg_pet_room_screen.dart';
import '../../words/presentation/syllabus_book_browse_screen.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import 'shell_page.dart';

typedef _ReadingCategory = ({
  String label,
  String subtitle,
  IconData icon,
  String route,
});
typedef _RecentReadingLink = ({
  String title,
  String label,
  int openedAtMs,
  String coverUrl,
  VoidCallback open,
});

class ReadDoorScreen extends ConsumerWidget {
  const ReadDoorScreen({super.key});

  static const List<_ReadingCategory> _categories = <_ReadingCategory>[
    (
      label: '小说',
      subtitle: '经典名著与英文读物',
      icon: Icons.menu_book_outlined,
      route: '/reading/catalog?source=standardebooks',
    ),
    (
      label: '绘本',
      subtitle: '互动点读与跟读',
      icon: Icons.auto_stories_outlined,
      route: '/reading/tapbooks',
    ),
    (
      label: '杂志',
      subtitle: 'VOA 和分级新闻',
      icon: Icons.article_outlined,
      route: '/reading/catalog?source=voa',
    ),
    (
      label: '漫画',
      subtitle: '词汇漫剧',
      icon: Icons.collections_bookmark_outlined,
      route: '/serial-manga',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ReadingLibraryState library = ref.watch(readingLibraryProvider);
    final List<ReadingRecentItem> media = ref.watch(readingRecentProvider);
    final Map<String, String> pictureCovers =
        ref.watch(recentPictureBookCoversProvider).value ?? const <String, String>{};
    final ReadingRecentItem? legacyPictureBook =
        media.any(
          (ReadingRecentItem item) =>
              item.kind == ReadingRecentKind.pictureBook,
        )
        ? null
        : ref.watch(legacyRecentPictureBookProvider).value;
    final List<_RecentReadingLink> recent =
        <_RecentReadingLink>[
          for (final ReadingDoc doc in library.all)
            if (library.progressFor(doc.id)?.lastOpenedAt
                case final DateTime opened)
              (
                title: doc.displayTitle,
                coverUrl: doc.coverUrl.trim().isNotEmpty
                    ? doc.coverUrl
                    : featuredReadingCoverRelativeForTitle(doc.title) ?? '',
                label: doc.sourceLabel.trim(),
                openedAtMs: opened.millisecondsSinceEpoch,
                open: () =>
                    context.push('/reading/${Uri.encodeComponent(doc.id)}'),
              ),
          for (final ReadingRecentItem item in <ReadingRecentItem>[
            ...media,
            ?legacyPictureBook,
          ])
            (
              title: item.title,
              coverUrl: item.coverUrl.isNotEmpty
                  ? item.coverUrl
                  : item.kind == ReadingRecentKind.pictureBook
                      ? pictureCovers[item.bookId] ?? ''
                      : '',
              label: switch (item.kind) {
                ReadingRecentKind.pictureBook => '绘本',
                ReadingRecentKind.comic => '漫画 · 第 ${item.chapter} 章',
              },
              openedAtMs: item.openedAtMs,
              open: () => Navigator.of(context, rootNavigator: true).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => switch (item.kind) {
                    ReadingRecentKind.pictureBook => TapPictureBookReaderScreen(
                      bookId: item.bookId,
                    ),
                    ReadingRecentKind.comic => SharedNovelReaderScreen(
                      bookId: item.bookId,
                      genre: item.genre,
                      initialChapter: item.chapter,
                      storyTitle: item.title,
                    ),
                  },
                ),
              ),
            ),
        ]..sort(
          (_RecentReadingLink a, _RecentReadingLink b) =>
              b.openedAtMs.compareTo(a.openedAtMs),
        );

    return ShellPage(
      destination: AppNavDestination.reading,
      title: '读读',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          Text('最近读过 / 看过', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (recent.isEmpty && library.ready) const Text('读过的内容会出现在这里'),
          for (final _RecentReadingLink item in recent.take(
            readingRecentLimit,
          )) ...<Widget>[
            _LinkRow(
              icon: Icons.history,
              title: item.title,
              coverUrl: item.coverUrl,
              subtitle: item.label.isEmpty ? '继续阅读' : item.label,
              onTap: item.open,
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          for (final _ReadingCategory category in _categories) ...<Widget>[
            _LinkRow(
              icon: category.icon,
              title: category.label,
              coverUrl: switch (category.label) {
                '小说' => kWizardOfOzCoverRelative,
                '绘本' => pictureCovers.values.where((String url) => url.trim().isNotEmpty).firstOrNull ??
                    '/media/reading/tapbooks/raz-a-a-fish-sees/v2-06b7a6ba2676/cover.jpg',
                _ => '',
              },
              subtitle: category.subtitle,
              onTap: () => context.push(category.route),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

/// 今日学习里的课程，加上音素示范。
const List<({String title, String subtitle, String route, IconData icon})>
kStudyCourses =
    <({String title, String subtitle, String route, IconData icon})>[
      (
        title: '国际音标',
        subtitle: 'BBC 跟读和基础练习',
        route: '/courses/british-ipa',
        icon: Icons.graphic_eq,
      ),
      (
        title: '美式音标',
        subtitle: '慢速跟读，20 个音',
        route: '/courses/american-ipa',
        icon: Icons.record_voice_over_outlined,
      ),
      (
        title: '自然拼读',
        subtitle: '字母组合和示范词',
        route: '/courses/phonics',
        icon: Icons.spellcheck,
      ),
      (
        title: '应用语块',
        subtitle: '整句学，直接用',
        route: '/learn/chunks',
        icon: Icons.chat_bubble_outline,
      ),
      (
        title: '场景对话',
        subtitle: '在情境里开口',
        route: '/learn/dialogue',
        icon: Icons.forum_outlined,
      ),
      (
        title: '核心口语 9000 句',
        subtitle: '情景课，跟读再开口',
        route: '/courses/oral-core-9000',
        icon: Icons.school_outlined,
      ),
      (
        title: '音素示范',
        subtitle: '看口型，听这一音怎么发',
        route: '/phoneme-lab',
        icon: Icons.face_retouching_natural_outlined,
      ),
    ];

/// 学学: 单词、语法、课本、测验、课程.
class StudyDoorScreen extends ConsumerStatefulWidget {
  const StudyDoorScreen({super.key});

  @override
  ConsumerState<StudyDoorScreen> createState() => _StudyDoorScreenState();
}

class _StudyDoorScreenState extends ConsumerState<StudyDoorScreen> {
  int _index = 0;

  static const List<String> _labels = <String>['单词', '语法', '课本', '测验', '课程'];

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.words,
      title: '学学',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _Segment(
            labels: _labels,
            index: _index,
            onChanged: (int value) => setState(() => _index = value),
          ),
          const SizedBox(height: 16),
          switch (_index) {
            0 => _WordSection(
              bookTitle: ref.watch(syllabusBooksProvider).activeBook?.title,
              onReview: () => context.go('/review/session?due=1'),
              onPickBook: () => context.push('/words/syllabus'),
              onFlashcards: () => context.push('/words/flashcards'),
              onWordList: () {
                final String id = ref.read(syllabusBooksProvider).activeBookId;
                if (id.isEmpty) {
                  context.push('/words/syllabus');
                  return;
                }
                context.push(syllabusBookBrowseRoute(id));
              },
            ),
            1 => _OpenCard(
              eyebrow: '语法',
              title: '知识点和图谱',
              subtitle: '初高中语法，按路径往下走',
              action: '打开语法',
              onPressed: () => context.go('/grammar'),
            ),
            2 => _OpenCard(
              eyebrow: '课本',
              title: '教材',
              subtitle: '人教、译林和新概念',
              action: '打开课本',
              onPressed: () => context.go('/reading/textbooks'),
            ),
            3 => _OpenCard(
              eyebrow: '测验',
              title: '专项、模考、错题本',
              subtitle: '考试收在这里',
              action: '去测验',
              onPressed: () => context.go('/exam'),
            ),
            _ => const _CourseSection(),
          },
        ],
      ),
    );
  }
}

class _WordSection extends StatelessWidget {
  const _WordSection({
    required this.bookTitle,
    required this.onReview,
    required this.onPickBook,
    required this.onFlashcards,
    required this.onWordList,
  });

  final String? bookTitle;
  final VoidCallback onReview;
  final VoidCallback onPickBook;
  final VoidCallback onFlashcards;
  final VoidCallback onWordList;

  @override
  Widget build(BuildContext context) {
    final String title = (bookTitle ?? '').trim();
    return Column(
      children: <Widget>[
        _OpenCard(
          eyebrow: '富词卡',
          title: '今天到期的词',
          subtitle: '精讲、例句、词根、拼读，一张卡背完',
          action: '开始背',
          onPressed: onReview,
        ),
        const SizedBox(height: 12),
        _LinkRow(
          icon: Icons.menu_book_outlined,
          title: '选词书',
          subtitle: title.isEmpty ? '先挑一本正在背的' : '正在背「$title」',
          onTap: onPickBook,
        ),
        const SizedBox(height: 12),
        _LinkRow(
          icon: Icons.style_outlined,
          title: '单词闪卡',
          subtitle: '视频、阅读里收藏的词',
          onTap: onFlashcards,
        ),
        const SizedBox(height: 12),
        _LinkRow(
          icon: Icons.list_alt_rounded,
          title: '词表',
          subtitle: title.isEmpty ? '选好词书后看已学和未学' : '「$title」的已学和未学',
          onTap: onWordList,
        ),
      ],
    );
  }
}

class _CourseSection extends StatelessWidget {
  const _CourseSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < kStudyCourses.length; i++) ...<Widget>[
          _LinkRow(
            icon: kStudyCourses[i].icon,
            title: kStudyCourses[i].title,
            subtitle: kStudyCourses[i].subtitle,
            onTap: () => context.push(kStudyCourses[i].route),
          ),
          if (i != kStudyCourses.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}

/// 玩玩: 游戏系统、宠物系统、成长系统.
class PlayDoorScreen extends StatelessWidget {
  const PlayDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.battle,
      title: '玩玩',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _OpenCard(
            eyebrow: '游戏系统',
            title: '森林守卫',
            subtitle: '学习攒糖果，听音辨词，守住这一关',
            action: '继续这一关',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const WgHallScreen()),
              );
            },
          ),
          const SizedBox(height: 12),
          _OpenCard(
            eyebrow: '宠物系统',
            title: '宠物房',
            subtitle: '弹珠养成的那只，在这里',
            action: '去看宠物',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const WgPetRoomScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          _OpenCard(
            eyebrow: '成长系统',
            title: '这周的收获',
            subtitle: '情景记忆、投入和六维',
            action: '打开成长',
            onPressed: () => context.go('/growth'),
          ),
        ],
      ),
    );
  }
}

/// 我的: 资源（原社区）和设置.
class MineDoorScreen extends StatelessWidget {
  const MineDoorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellPage(
      destination: AppNavDestination.settings,
      title: '我的',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: <Widget>[
          _LinkRow(
            icon: Icons.groups_outlined,
            title: '资源',
            subtitle: '真题、素材和互评',
            onTap: () => context.go('/discover'),
          ),
          const SizedBox(height: 12),
          _LinkRow(
            icon: Icons.settings_outlined,
            title: '设置',
            subtitle: '目标、水平、播放与界面',
            onTap: () => context.go('/settings/preferences'),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: <Widget>[
            for (int i = 0; i < labels.length; i++)
              Expanded(
                child: Material(
                  color: i == index
                      ? AppDesignTokens.navAccentSoft
                      : AppDesignTokens.appWhite,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    onTap: () => onChanged(i),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        labels[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: labels.length > 4 ? 12 : 13,
                          fontWeight: FontWeight.w700,
                          color: i == index
                              ? AppDesignTokens.navAccent
                              : AppDesignTokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OpenCard extends StatelessWidget {
  const _OpenCard({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onPressed,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              eyebrow,
              style: TextStyle(
                color: AppDesignTokens.navAccent,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                color: AppDesignTokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: AppDesignTokens.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: onPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: AppDesignTokens.navAccent,
                  foregroundColor: AppDesignTokens.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  action,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.coverUrl = '',
  });

  final IconData icon;
  final String title;
  final String coverUrl;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Row(
            children: <Widget>[
              if (coverUrl.trim().isEmpty)
                Icon(icon, color: AppDesignTokens.navAccent, size: 20)
              else
                SizedBox(
                  width: 40,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: CoverImage(
                      path: coverUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Icon(icon, color: AppDesignTokens.navAccent, size: 20),
                    ),
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: AppDesignTokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: AppDesignTokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

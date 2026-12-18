import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../word_guard/presentation/pet_companion.dart';
import '../../cambridge/presentation/cambridge_hub_screen.dart';
import '../../flashcards/presentation/recent_flashcards.dart';
import '../../grammar_level/presentation/grammar_path_screen.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../reading/domain/intl_course_catalog.dart';
import '../../reading/presentation/k12_textbook_shelf_screen.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../../vocab/presentation/vocab_hub_screen.dart';
import '../../vocab/presentation/vocab_list_tab.dart';
import '../../shared/presentation/pad/arcade_hub_theme.dart';
import '../../shared/presentation/pad/pencil_hub.dart';
import '../../grammar/presentation/grammar_hub_screen.dart';
import 'shell_page.dart';
import '../../words/presentation/syllabus_books_provider.dart';
import '../../words/domain/syllabus_book.dart';
import 'door_screens.dart';

/// `/vocab` — 学学页签。第一页是背单词。
class StudyHubScreen extends ConsumerStatefulWidget {
  const StudyHubScreen({
    super.key,
    this.initialSection = -1,
    this.initialVocabTab = 0,
    this.initialListFilter,
  });

  final int initialSection;
  final int initialVocabTab;
  final VocabListFilter? initialListFilter;

  @override
  ConsumerState<StudyHubScreen> createState() => _StudyHubScreenState();
}

class _StudyHubScreenState extends ConsumerState<StudyHubScreen> {
  late int _section;
  final Set<int> _mounted = <int>{};

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection.clamp(-1, kStudyHubTabs.length - 1);
    _mounted.add(_section);
  }

  void _select(int index) {
    setState(() {
      _section = index;
      _mounted.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_section == -1) return _overview(context);
    final Widget? railBack = padSidebarRevealLeading(ref);
    return PadScaffold(
      currentDestination: AppNavDestination.words,
      showContinueLearning: false,
      arcadeHub: true,
      body: Column(
        children: <Widget>[
          if (railBack != null)
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Align(alignment: Alignment.centerLeft, child: railBack),
              ),
            ),
          Row(
            children: <Widget>[
              IconButton(
                tooltip: '学学首页',
                onPressed: () => _select(-1),
                icon: const Icon(Icons.dashboard_outlined),
              ),
              Expanded(
                child: _StudyTabBar(index: _section, onChanged: _select),
              ),
              PopupMenuButton<String>(
                tooltip: '学习工具',
                icon: Icon(Icons.tune_rounded, color: context.arcade.coral),
                onSelected: (String route) => context.push(route),
                itemBuilder: (_) => <PopupMenuEntry<String>>[
                  for (final (label, route) in const <(String, String)>[
                    ('学习配置', '/home/config'),
                    ('选词书', '/words/syllabus'),
                    ('单词闪卡', '/words/flashcards'),
                    ('考试备考', '/exam'),
                    ('错题本', '/exam/errorbook'),
                    ('整卷模考', '/exam/mock'),
                    ('听力小测', '/skill-probe?skill=listening'),
                    ('阅读小测', '/skill-probe?skill=reading'),
                    ('素材课程', '/material-courses'),
                  ])
                    PopupMenuItem<String>(value: route, child: Text(label)),
                  for (final course in kStudyCourses)
                    PopupMenuItem<String>(
                      value: course.route,
                      child: Text(course.title),
                    ),
                ],
              ),
            ],
          ),
          Expanded(
            child: IndexedStack(
              index: _section,
              children: <Widget>[
                for (int i = 0; i < kStudyHubTabs.length; i++)
                  TickerMode(
                    enabled: _section == i,
                    child: _mounted.contains(i)
                        ? _pane(i)
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _overview(BuildContext context) {
    final SyllabusBook? book = ref.watch(
      syllabusBooksProvider.select((state) => state.activeBook),
    );
    return ShellPage(
      destination: AppNavDestination.words,
      title: '学学',
      trailing: IconButton(
        tooltip: '学习配置',
        icon: const Icon(Icons.tune),
        onPressed: () => context.push('/home/config'),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        children: <Widget>[
          PencilHero(
            title: '今日单词',
            subtitle: book?.title ?? '按当前计划背单词',
            action: '开始背词',
            previewIcon: Icons.abc,
            coverPath: book?.coverUrl.isNotEmpty == true
                ? book!.coverUrl
                : 'assets/img/word_books/current_word_book_cover.jpg',
            tint: HubTint.blue,
            height: 144,
            petMotion: DoorPetMotion.study,
            onPressed: () => _select(0),
          ),
          const RecentFlashcards(),
          const SizedBox(height: 12),
          PencilGrid(
            actions: <HubAction>[
              (label: '单词', icon: Icons.abc, open: () => _select(0)),
              hubLink(context, '复习', Icons.replay, '/review'),
              (
                label: '语法闯关',
                icon: Icons.flag_outlined,
                open: () => _select(1),
              ),
              hubLink(context, '考试备考', Icons.assignment_outlined, '/exam'),
              hubLink(
                context,
                '选词书',
                Icons.menu_book_outlined,
                '/words/syllabus',
              ),
              hubLink(
                context,
                '单词闪卡',
                Icons.style_outlined,
                '/words/flashcards',
              ),
              (
                label: '语法图谱',
                icon: Icons.hub_outlined,
                open: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const GrammarHubScreen(initialTab: 1),
                  ),
                ),
              ),
              hubLink(context, '写作训练', Icons.edit_outlined, '/writing'),
            ],
          ),
          const PencilHeading('测验与巩固'),
          PencilGrid(
            actions: <HubAction>[
              hubLink(
                context,
                '听力小测',
                Icons.headphones,
                '/skill-probe?skill=listening',
              ),
              hubLink(
                context,
                '阅读小测',
                Icons.chrome_reader_mode_outlined,
                '/skill-probe?skill=reading',
              ),
              hubLink(
                context,
                '错题本',
                Icons.fact_check_outlined,
                '/exam/errorbook',
              ),
              hubLink(context, '整卷模考', Icons.timer_outlined, '/exam/mock'),
            ],
          ),
          const PencilHeading('课程'),
          PencilGrid(
            actions: <HubAction>[
              for (final course in kStudyCourses)
                hubLink(context, course.title, course.icon, course.route),
              hubLink(
                context,
                '素材课程',
                Icons.folder_open_outlined,
                '/material-courses',
              ),
            ],
          ),
          TextButton.icon(
            onPressed: () => context.push('/home?tab=study'),
            icon: const Icon(Icons.checklist),
            label: const Text('今日任务'),
          ),
          const PencilHeading('学习分栏'),
          PencilGrid(
            actions: <HubAction>[
              for (int index = 2; index < kStudyHubTabs.length; index++)
                (
                  label: kStudyHubTabs[index],
                  icon: Icons.school_outlined,
                  open: () => _select(index),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pane(int index) {
    return switch (index) {
      0 => VocabHubScreen(
        embedded: true,
        initialTab: widget.initialVocabTab,
        initialListFilter: widget.initialListFilter,
      ),
      1 => const GrammarPathScreen(embedded: true),
      2 => const _K12Pane(),
      3 => const _TrackPane(links: _kIntlLinks),
      4 => const _TrackPane(links: _kCollegeLinks),
      5 => const _TrackPane(links: _kAbroadLinks),
      _ => const CambridgeHubScreen(embedded: true),
    };
  }
}

class _StudyTabBar extends StatelessWidget {
  const _StudyTabBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < kStudyHubTabs.length; i++)
            Padding(
              padding: EdgeInsets.only(
                right: i == kStudyHubTabs.length - 1 ? 0 : 8,
              ),
              child: Material(
                color: i == index ? context.arcade.tile : context.arcade.panel,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: () => onChanged(i),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.arcade.edge),
                    ),
                    child: Text(
                      kStudyHubTabs[i],
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: i == index
                            ? context.arcade.coral
                            : context.arcade.mist,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TrackLink {
  const _TrackLink({
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final String title;
  final String subtitle;
  final String route;
}

String _catalogRoute(String path) {
  final String encoded = Uri.encodeComponent(path);
  return '/words/syllabus/catalog?path=$encoded';
}

const List<_TrackLink> _kCollegeLinks = <_TrackLink>[
  _TrackLink(title: '大学英语', subtitle: '大学英语词书', route: 'college-base'),
  _TrackLink(title: '四级', subtitle: 'CET-4 词书，备考走测验', route: 'cet4'),
  _TrackLink(title: '六级', subtitle: 'CET-6 词书', route: 'cet6'),
  _TrackLink(title: '专四', subtitle: '英语专业四级', route: 'tem4'),
  _TrackLink(title: '专八', subtitle: '英语专业八级', route: 'tem8'),
  _TrackLink(title: '考研', subtitle: '考研英语词书', route: 'kaoyan'),
  _TrackLink(title: '考博', subtitle: '考博英语词书', route: 'phd'),
];

const List<_TrackLink> _kIntlLinks = <_TrackLink>[
  _TrackLink(title: 'Power Up', subtitle: '剑桥小学原版，6 个级别', route: 'power-up'),
  _TrackLink(title: 'Think', subtitle: '剑桥中学原版，Starter 到 5', route: 'think'),
  _TrackLink(title: 'Side by Side', subtitle: '朗文国际英语教程', route: 'intl'),
  _TrackLink(
    title: '剑桥国际英语教程',
    subtitle: 'Interchange，词表在国际英语库',
    route: 'intl',
  ),
];

const List<_TrackLink> _kAbroadLinks = <_TrackLink>[
  _TrackLink(title: '雅思', subtitle: 'IELTS 词书', route: 'ielts'),
  _TrackLink(title: '托福', subtitle: 'TOEFL 词书', route: 'toefl'),
  _TrackLink(title: 'SAT / GRE', subtitle: '留学标化词书', route: 'us'),
];

String _trackRoute(String id) {
  return switch (id) {
    'cet4' => _catalogRoute('3.四级'),
    'cet6' => _catalogRoute('4.六级'),
    'tem4' => _catalogRoute('3.专四'),
    'tem8' => _catalogRoute('4.专八'),
    'kaoyan' => _catalogRoute('5.考研'),
    'phd' => _catalogRoute('6.考博'),
    'power-up' => intlCourseRoute('power-up'),
    'think' => intlCourseRoute('think'),
    'ielts' => _catalogRoute('7.雅思'),
    'toefl' => _catalogRoute('7.托福'),
    'us' => _catalogRoute('9.其他（更多）'),
    'intl' => _catalogRoute('8.国际英语'),
    'sync' => _catalogRoute('1.全国各大教材版本中小学同步'),
    'zhongkao' => _catalogRoute('2.中考'),
    'gaokao' => _catalogRoute('2.高考'),
    _ => _catalogRoute('3.大学英语'),
  };
}

class _K12Pane extends StatelessWidget {
  const _K12Pane();

  @override
  Widget build(BuildContext context) {
    const List<({String label, String id})> chips =
        <({String label, String id})>[
          (label: '同步词书', id: 'sync'),
          (label: '中考', id: 'zhongkao'),
          (label: '高考', id: 'gaokao'),
        ];
    return Column(
      children: <Widget>[
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            children: <Widget>[
              for (final ({String label, String id}) chip in chips)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(chip.label),
                    backgroundColor: context.arcade.panel,
                    side: BorderSide(color: context.arcade.edge),
                    labelStyle: TextStyle(
                      color: context.arcade.snow,
                      fontWeight: FontWeight.w700,
                    ),
                    onPressed: () => context.push(_trackRoute(chip.id)),
                  ),
                ),
            ],
          ),
        ),
        const Expanded(child: K12TextbookShelfScreen(embedded: true)),
      ],
    );
  }
}

class _TrackPane extends StatelessWidget {
  const _TrackPane({required this.links});

  final List<_TrackLink> links;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        for (int i = 0; i < links.length; i++) ...<Widget>[
          Material(
            color: context.arcade.panel,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              onTap: () => context.push(_trackRoute(links[i].route)),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: context.arcade.edge),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      links[i].title,
                      style: TextStyle(
                        color: context.arcade.snow,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      links[i].subtitle,
                      style: TextStyle(
                        color: context.arcade.mist,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (i != links.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}

import 'package:go_router/go_router.dart';
import 'dart:convert';
import 'package:hive_ce/hive.dart';
import '../../reading/presentation/tap_picture_book_reader_screen.dart';
import 'family_session.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'private_reference_screen.dart';
import 'package:flutter/material.dart';
import '../../sync/data/acquire_api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_tutor/presentation/page_companion.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../../digital_human/presentation/oral_teacher_selector.dart';
import '../domain/chunk_course.dart';
import '../data/chunk_library.dart';
import '../domain/chunk_practice.dart';
import 'chunk_stage.dart';
import 'phrase_book_provider.dart';

part 'scene_card.dart';

Future<void> openChunkStudio(
  BuildContext context, {
  String sentence = '',
  bool fromPage = false,
  String focus = '',
}) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => ChunkStudioDirectory(focus, sentence, fromPage),
    ),
  );
}

class ChunkContextLink extends ConsumerWidget {
  const ChunkContextLink({
    super.key,
    required this.sentence,
    required this.focus,
    this.episode,
    this.time,
  });
  final String sentence, focus;
  final String? episode, time;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = sentence.trim().isEmpty ? focus : sentence;
    final words = text.trim().split(RegExp(r'\s+'));
    final marks = sceneMarks(words, ref.watch(chunkLibraryProvider));
    String clean(String word) =>
        word.replaceAll(RegExp("[^A-Za-z']"), '').toLowerCase();
    final hits = <ChunkSense>{
      for (final entry in marks.entries)
        if (clean(words[entry.key]) == clean(focus)) ...entry.value.senses,
    }.toList();
    if (hits.isEmpty &&
        !ref
            .watch(chunkLibraryProvider)
            .byWord
            .containsKey(focus.toLowerCase()))
      return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => hits.isEmpty
          ? openChunkStudio(context, sentence: text, focus: focus)
          : openSceneCard(
              context,
              hits,
              sentence: text,
              origin: episode == null ? '原句查词' : '视频 · ${time ?? ""}',
              episode: episode,
              time: time,
            ),
      icon: const Icon(Icons.extension_outlined),
      label: Text(hits.isEmpty ? '相关语块' : '学本句语块 · ${hits.first.phrase}'),
    );
  }
}

class ChunkStudioDirectory extends ConsumerStatefulWidget {
  const ChunkStudioDirectory([
    this.focus = '',
    this.sentence = '',
    this.fromPage = false,
  ]);
  final String focus;
  final String sentence;
  final bool fromPage;
  @override
  ConsumerState<ChunkStudioDirectory> createState() => _StudioState();
}

class _StudioState extends ConsumerState<ChunkStudioDirectory> {
  bool loading = false;
  String filter = '原文';
  Future<void> sync() async {
    setState(() => loading = true);
    try {
      final count = await ref.read(chunkLibraryProvider.notifier).refresh();
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('语块库已更新，共 $count 个义项')));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时无法更新，继续使用本地语块库')));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String query = '';
  @override
  Widget build(BuildContext context) {
    final library = ref.watch(chunkLibraryProvider);
    final matches = contextualLessons(
      widget.sentence,
      library: library,
    ).toList();
    if (matches.isEmpty)
      matches.addAll(library.byWord[widget.focus.toLowerCase()] ?? const []);
    if (widget.focus.isNotEmpty) {
      final priority = contextualLessons(
        widget.focus,
        library: library,
      ).toSet();
      matches.sort(
        (a, b) =>
            (priority.contains(b) ? 1 : 0) - (priority.contains(a) ? 1 : 0),
      );
    }
    final selected = filter == '原文' && matches.isEmpty ? '全部' : filter;
    final entries = {
      for (final row in ref.watch(phraseBookProvider))
        if (!row.archived) row.id: row,
    };
    final saved = library.lessons
        .where((c) => entries.containsKey(c.cardId))
        .toList();
    int score(ChunkSense c) {
      final row = entries[c.cardId]!;
      return (row.isDue() ? 1000 : 0) + row.lapseCount * 10 - row.rating;
    }

    saved.sort((a, b) => score(b).compareTo(score(a)));
    final now = DateTime.now();
    final story = dailyScenes(
      saved,
      now.year * 10000 + now.month * 100 + now.day,
      lessons: library.lessons,
    ).map((c) => c.at(entries[c.cardId]?.reviewCount ?? 0)).toList();
    final items =
        (switch (selected) {
              '原文' => matches,
              '已收藏' => saved,
              '待复习' => saved.where((c) => entries[c.cardId]!.isDue()),
              '全部' => library.lessons,
              _ => library.lessons.where((c) => c.scene == filter),
            })
            .where(
              (c) =>
                  '${c.phrase} ${c.aliases.join(' ')} ${c.meaning} ${c.example} ${c.skill?.examples.map((x) => [x.english, x.zh, x.scene].join(' ')).join(' ') ?? ''}'
                      .toLowerCase()
                      .contains(query),
            )
            .toList();
    void lesson(List<ChunkSense> group, int index) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _Lesson(
            group,
            index,
            selected == '原文' && identical(group, items) ? widget.sentence : '',
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('语块情景课', style: TextStyle(fontSize: 18)),
        actions: [
          Text('${library.lessons.length} 个义项'),
          IconButton(
            tooltip: '选择数字人',
            icon: const Icon(Icons.person_outline),
            onPressed: () => openOralTeacherPicker(context, ref),
          ),
          IconButton(
            tooltip: '更新语块库',
            onPressed: loading ? null : sync,
            icon: Icon(
              loading ? Icons.hourglass_top : Icons.cloud_download_outlined,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const ReferenceLink(),
                if (widget.sentence.isEmpty &&
                    query.isEmpty &&
                    selected == '全部')
                  ListTile(
                    leading: const Icon(Icons.directions_walk),
                    title: const Text('亲子互动 · 出门散步'),
                    subtitle: const Text("Let's go for a walk."),
                    onTap: () =>
                        lesson([library.byCard['phrase-chunk-v1-walk']!], 0),
                  ),
                _StoryCard(
                  key: ValueKey(story.map((c) => c.id).join('|')),
                  scenes: story,
                  saved: saved.isNotEmpty,
                  support: story.any(
                    (c) => entries[c.cardId]?.isDue() ?? false,
                  ),
                  onStudy: (i) => lesson(story, i),
                ),
                const SizedBox(height: 14),
                TextField(
                  onChanged: (v) =>
                      setState(() => query = v.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜索词组、释义或例句',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final f in [
                      if (matches.isNotEmpty) '原文',
                      '全部',
                      school,
                      home,
                      travel,
                      '已收藏',
                      '待复习',
                    ])
                      ChoiceChip(
                        label: Text(f),
                        selected: selected == f,
                        onSelected: (_) => setState(() => filter = f),
                      ),
                  ],
                ),
                if (widget.fromPage && matches.isEmpty)
                  const Text('本页暂未匹配到课程语块，可以先浏览全部课程。'),
                if (selected == '原文')
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      widget.sentence,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('暂无匹配，试试其他场景或关键词。'),
                  ),
                for (final (i, c) in items.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      child: Text(
                        c.scene,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    title: Text(c.phrase),
                    subtitle: Text(c.meaning),
                    trailing: Icon(
                      entries.containsKey(c.cardId)
                          ? Icons.bookmark
                          : Icons.chevron_right,
                    ),
                    onTap: () => lesson(items, i),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _talk(
  BuildContext context,
  WidgetRef ref,
  ChunkSense c,
  String passage, {
  List<ChunkSense>? targets,
  bool support = false,
}) => openCompanionPassage(
  context,
  CompanionPassage(
    c.example,
    <String>[
      c.example,
      c.meaning,
      passage,
      tutorPlan(targets ?? [c], support: support),
    ].where((String line) => line.trim().isNotEmpty).join('\n'),
    type: 'reading',
    id: c.cardId,
    page: CompanionPage(
      title: c.example,
      number: 1,
      total: targets?.length ?? 1,
      unit: '条',
    ),
  ),
);

class _Lesson extends ConsumerStatefulWidget {
  const _Lesson(this.items, this.initial, this.source, {this.free = false});
  final bool free;
  final List<ChunkSense> items;
  final int initial;
  final String source;
  @override
  ConsumerState<_Lesson> createState() => _LessonState();
}

class _LessonState extends ConsumerState<_Lesson> {
  final cursors = <String, int>{};
  late int index = widget.initial;
  ChunkTask? task;
  late final quizLessons = ref.read(chunkLibraryProvider).lessons;
  final mistakes = <String>{};
  final answers = <(String, ChunkTask), String>{};
  final seed = DateTime.now().millisecondsSinceEpoch;
  bool chatting = false;
  @override
  Widget build(BuildContext context) {
    final base = widget.items[index];
    final record = ref.watch(
      phraseBookProvider.select(
        (rows) =>
            rows.where((e) => !e.archived && e.id == base.cardId).firstOrNull,
      ),
    );
    final c = base.at(
      cursors.putIfAbsent(
        base.id,
        () => widget.free ? base.selected : record?.reviewCount ?? 0,
      ),
    );
    final source = sourceForSense(
      widget.source,
      c,
      ref.read(chunkLibraryProvider),
    );
    final saved = record != null;
    final mode = task;
    final q = mode == null || mode == ChunkTask.talk
        ? null
        : challengeFor(c, mode, seed + index, lessons: quizLessons);
    final chosen = mode == null ? null : answers[(c.id, mode)];
    final text = switch (mode) {
      ChunkTask.blank => c.blank,
      ChunkTask.talk => c.question,
      _ => c.example,
    };
    void move(int delta) => setState(() {
      index += delta;
      task = null;
    });
    return Scaffold(
      appBar: AppBar(
        title: Text('${index + 1} / ${widget.items.length}  ·  ${c.scene}'),
        actions: [
          IconButton(
            tooltip: saved ? '已加入短语库' : '收藏到短语库',
            onPressed: saved
                ? null
                : () => ref
                      .read(phraseBookProvider.notifier)
                      .studySense(c, source: source),
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: LayoutBuilder(
              builder: (context, bounds) => Column(
                children: [
                  if (!chatting)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: bounds.maxHeight * .56,
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: ChunkStage(
                          lesson: c,
                          neighbors: [
                            if (index + 1 < widget.items.length)
                              widget.items[index + 1],
                            if (index > 0) widget.items[index - 1],
                          ],
                          text: text,
                          reaction: chosen == null
                              ? (mode == null
                                    ? CoachMotion.idle
                                    : CoachMotion.listening)
                              : chosen == q?.answer
                              ? CoachMotion.celebrating
                              : CoachMotion.encouraging,
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      key: ValueKey(c.id),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('示范'),
                              selected: mode == null,
                              onSelected: (_) => setState(() => task = null),
                            ),
                            for (final m in ChunkTask.values)
                              ChoiceChip(
                                label: Text(m.title),
                                selected: mode == m,
                                onSelected: (_) => setState(() => task = m),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (mode == null) ...[
                          if (c.active case final x?) ...[
                            Text('${x.scene} · ${x.level}  ${x.zh}'),
                            Text('${x.trigger} · ${x.action}'),
                            Wrap(
                              spacing: 6,
                              children: [
                                for (
                                  var i = 0;
                                  i < c.skill!.examples.length;
                                  i++
                                )
                                  ChoiceChip(
                                    label: Text('${i + 1}'),
                                    selected: c.selected == i,
                                    onSelected: (_) =>
                                        setState(() => cursors[c.id] = i),
                                  ),
                              ],
                            ),
                            if (c.skill!.guide.isNotEmpty)
                              FilledButton.tonal(
                                onPressed: () {
                                  final account = ref.read(
                                    studyAccountProvider,
                                  );
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (ctx) => Consumer(
                                        builder: (_, r, child) {
                                          if (r.watch(studyAccountProvider) !=
                                              account)
                                            return Scaffold(
                                              appBar: AppBar(
                                                title: const Text('账号已切换'),
                                              ),
                                            );
                                          return FamilySession(
                                            c.skill!,
                                            studyStorageKey(
                                              'family_observation.${c.id}',
                                              account,
                                            ),
                                            (line) => _talk(ctx, r, c, line),
                                          );
                                        },
                                      ),
                                    ),
                                  );
                                },
                                child: const Text('亲子互动'),
                              ),
                          ],
                          TweenAnimationBuilder<double>(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 210),
                            tween: Tween(begin: 0, end: 1),
                            curve: Curves.easeOutCubic,
                            builder: (_, t, child) => Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, 10 * (1 - t)),
                                child: child,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.phrase,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineMedium,
                                ),
                                Text(
                                  c.meaning,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ],
                            ),
                          ),

                          if (source.isNotEmpty) Text('原句 · $source'),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: () =>
                                setState(() => task = ChunkTask.meaning),
                            child: const Text('开始练习'),
                          ),
                        ] else if (q != null) ...[
                          Text(
                            q.prompt,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          for (final option in q.options)
                            OutlinedButton(
                              onPressed: chosen != null
                                  ? null
                                  : () async {
                                      setState(
                                        () => answers[(c.id, mode)] = option,
                                      );
                                      final failed = option != q.answer;
                                      final firstError =
                                          failed && mistakes.add(c.id);
                                      final completed = ChunkTask.values
                                          .take(4)
                                          .every(
                                            (m) =>
                                                answers.containsKey((c.id, m)),
                                          );
                                      if (widget.free) return;
                                      final account = ref.read(
                                        studyAccountProvider,
                                      );
                                      final key = 'phrase:${c.cardId}';
                                      final grade =
                                          firstError ||
                                          completed && !mistakes.contains(c.id);
                                      final reviews = grade
                                          ? ref
                                                    .read(dailyReviewProvider)
                                                    .records[key]
                                                    ?.reviews ??
                                                0
                                          : 0;
                                      await ref
                                          .read(phraseBookProvider.notifier)
                                          .studySense(c, source: source);
                                      if (grade &&
                                          mounted &&
                                          ref.read(studyAccountProvider) ==
                                              account) {
                                        try {
                                          await ref
                                              .read(
                                                dailyReviewProvider.notifier,
                                              )
                                              .grade(
                                                key,
                                                firstError
                                                    ? fsrs.Rating.again
                                                    : fsrs.Rating.good,
                                                expectedReviews: reviews,
                                              );
                                        } on StateError catch (e) {
                                          if (context.mounted)
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(e.message),
                                              ),
                                            );
                                        }
                                      }
                                    },
                              child: Text(
                                chosen != null && option == q.answer
                                    ? '✓  $option'
                                    : chosen == option
                                    ? '✗  $option'
                                    : option,
                              ),
                            ),
                          if (chosen != null) ...[
                            Text(
                              chosen == q.answer
                                  ? '答对了 · 本题已完成'
                                  : '再看一遍 · 已加入待复习',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(q.reason),
                            if (chosen != q.answer)
                              TextButton.icon(
                                icon: const Icon(Icons.replay),
                                label: const Text('重试本题 · 保留复习记录'),
                                onPressed: () => setState(
                                  () => answers.remove((c.id, mode)),
                                ),
                              ),
                            FilledButton(
                              onPressed: () => setState(
                                () => task = ChunkTask.values[mode.index + 1],
                              ),
                              child: const Text('继续'),
                            ),
                          ] else
                            const Text('作答后自动收藏。四题全对延长复习间隔，错题保留在待复习。'),
                        ] else ...[
                          Text('用 ${c.phrase} 回答老师，试着换一个场景。'),
                          FilledButton.icon(
                            onPressed: () async {
                              setState(() => chatting = true);
                              try {
                                await _talk(
                                  context,
                                  ref,
                                  c,
                                  '${c.setup} ${c.example}',
                                  support:
                                      mistakes.contains(c.id) ||
                                      (record?.isDue() ?? false),
                                );
                              } finally {
                                if (mounted) setState(() => chatting = false);
                              }
                            },
                            icon: const Icon(Icons.forum_outlined),
                            label: const Text('进入伴读对话'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            TextButton(
              onPressed: index == 0 ? null : () => move(-1),
              child: const Text('上一条'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.free ? '返回场景' : '回到目录'),
            ),
            TextButton(
              onPressed: index + 1 == widget.items.length
                  ? null
                  : () => move(1),
              child: const Text('下一条'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StoryCard extends ConsumerStatefulWidget {
  const _StoryCard({
    super.key,
    required this.scenes,
    required this.saved,
    required this.support,
    required this.onStudy,
  });
  final List<ChunkSense> scenes;
  final bool saved, support;
  final ValueChanged<int> onStudy;
  @override
  ConsumerState<_StoryCard> createState() => _StoryCardState();
}

class _StoryCardState extends ConsumerState<_StoryCard> {
  bool busy = false;
  String? generated, title, question;
  Future<void> generate() async {
    if (busy) return;
    setState(() => busy = true);
    final scenes = widget.scenes;
    try {
      final response = await ref
          .read(acquireApiClientProvider)
          .chunkPractice(
            chunks: scenes.map((c) => c.phrase).toList(),
            sentences: scenes.map((c) => c.example).toList(),
            cefr: widget.support ? 'A2' : 'B1',
          );
      if (!mounted) return;
      if (!coversLessons(
        response.story,
        scenes,
        ref.read(chunkLibraryProvider),
      )) {
        throw const FormatException('Missing targets');
      }
      setState(() {
        generated = response.story.replaceAll('**', '');
        title = response.title;
        question = response.question;
      });
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未能生成包含全部目标语块的故事，已保留当前故事。')),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scenes = widget.scenes;
    final text = generated ?? storyFor(scenes);
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ExpansionTile(
        leading: const Icon(Icons.mark_email_unread_outlined),
        title: Text('今日故事 · ${title ?? "时光胶囊"}'),
        subtitle: Text(widget.saved ? '优先练习待复习和易错语块' : '先读一篇示范故事，收藏后优先复习你的语块'),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          Text(text, style: const TextStyle(fontSize: 17, height: 1.45)),
          if (question != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                question!,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          Wrap(
            children: [
              for (int i = 0; i < scenes.length; i++)
                TextButton(
                  onPressed: () => widget.onStudy(i),
                  child: Text(scenes[i].phrase),
                ),
            ],
          ),
          if (generated == null)
            OutlinedButton(
              onPressed: busy ? null : generate,
              child: Text(busy ? '正在编写故事…' : '用这三个语块生成故事'),
            ),
          FilledButton.tonal(
            onPressed: () => _talk(
              context,
              ref,
              scenes.first,
              text,
              targets: scenes,
              support: widget.support,
            ),
            child: const Text('和老师一起续写'),
          ),
        ],
      ),
    );
  }
}

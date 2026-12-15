import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai_tutor/presentation/immersive_tutor_launch.dart';
import '../../digital_human/domain/coach_animation_timeline.dart';
import '../domain/chunk_course.dart';
import '../data/chunk_library.dart';
import '../domain/chunk_practice.dart';
import 'chunk_stage.dart';
import 'phrase_book_provider.dart';

Future<void> openChunkStudio(
  BuildContext context, {
  String sentence = '',
  bool fromPage = false,
  String focus = '',
}) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(builder: (_) => _Studio(focus, sentence, fromPage)),
  );
}

class ChunkContextLink extends ConsumerWidget {
  const ChunkContextLink({
    super.key,
    required this.sentence,
    required this.focus,
  });
  final String sentence, focus;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = sentence.trim().isEmpty ? focus : sentence;
    final hits = contextualLessons(
      text,
      library: ref.watch(chunkLibraryProvider),
    );
    if (hits.isEmpty) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => openChunkStudio(context, sentence: text, focus: focus),
      icon: const Icon(Icons.extension_outlined),
      label: Text('学本句语块 · ${hits.first.phrase}'),
    );
  }
}

class _Studio extends ConsumerStatefulWidget {
  const _Studio(this.focus, this.sentence, this.fromPage);
  final String focus;
  final String sentence;
  final bool fromPage;
  @override
  ConsumerState<_Studio> createState() => _StudioState();
}

class _StudioState extends ConsumerState<_Studio> {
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
    final matches = contextualLessons(widget.sentence, library: library);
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
    );
    final items =
        (switch (selected) {
              '原文' => matches,
              '已收藏' => saved,
              '待复习' => saved.where((c) => entries[c.cardId]!.isDue()),
              '全部' => library.lessons,
              _ => library.lessons.where((c) => c.scene == filter),
            })
            .where(
              (c) => '${c.phrase} ${c.meaning} ${c.example}'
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
            selected == '原文' && !widget.fromPage ? widget.sentence : '',
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('语块情景课'),
        actions: [
          Text('${library.lessons.length} 个义项'),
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
                Card(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: ExpansionTile(
                    leading: const Icon(Icons.mark_email_unread_outlined),
                    title: const Text('今日故事 · 时光胶囊'),
                    subtitle: Text(
                      saved.isEmpty ? '先读一篇示范故事，收藏后优先复习你的语块' : '根据收藏与复习记录选词',
                    ),
                    childrenPadding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        storyFor(story),
                        style: const TextStyle(fontSize: 17, height: 1.45),
                      ),
                      Wrap(
                        children: [
                          for (final c in story)
                            TextButton(
                              onPressed: () => lesson(story, story.indexOf(c)),
                              child: Text(c.phrase),
                            ),
                        ],
                      ),
                      FilledButton.tonal(
                        onPressed: () =>
                            _talk(context, ref, story.last, storyFor(story)),
                        child: const Text('和老师一起续写'),
                      ),
                    ],
                  ),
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
  String passage,
) => openImmersiveTutorOrGrammar(
  context,
  ref,
  asSheet: true,
  launch: ImmersiveTutorLaunchContext(
    materialType: 'reading',
    materialId: c.cardId,
    contextExcerpt: c.example,
    chinese: c.meaning,
    contextPassage:
        '$passage\nPractice "${c.phrase}" (${c.meaning}). Ask one question at a time. ${c.question}',
  ),
);

class _Lesson extends ConsumerStatefulWidget {
  const _Lesson(this.items, this.initial, this.source);
  final List<ChunkSense> items;
  final int initial;
  final String source;
  @override
  ConsumerState<_Lesson> createState() => _LessonState();
}

class _LessonState extends ConsumerState<_Lesson> {
  late int index = widget.initial;
  ChunkTask? task;
  late final quizLessons = ref.read(chunkLibraryProvider).lessons;
  final mistakes = <String>{};
  final answers = <(String, ChunkTask), String>{};
  final seed = DateTime.now().millisecondsSinceEpoch;
  bool chatting = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.items[index];
    final saved = ref.watch(
      phraseBookProvider.select(
        (rows) => rows.any((e) => !e.archived && e.id == c.cardId),
      ),
    );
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
                      .studySense(c, source: widget.source),
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!chatting)
                  ChunkStage(
                    lesson: c,
                    text: text,
                    reaction: chosen == null
                        ? (mode == null
                              ? CoachMotion.idle
                              : CoachMotion.listening)
                        : chosen == q?.answer
                        ? CoachMotion.celebrating
                        : CoachMotion.encouraging,
                  ),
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
                  Text(
                    c.phrase,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Text(
                    c.meaning,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (widget.source.isNotEmpty) Text('原句 · ${widget.source}'),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => setState(() => task = ChunkTask.meaning),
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
                              setState(() => answers[(c.id, mode)] = option);
                              final failed = option != q.answer;
                              final firstError = failed && mistakes.add(c.id);
                              final completed = ChunkTask.values
                                  .take(4)
                                  .every((m) => answers.containsKey((c.id, m)));
                              await ref
                                  .read(phraseBookProvider.notifier)
                                  .studySense(
                                    c,
                                    source: widget.source,
                                    result: firstError
                                        ? PhraseReviewResult.needPractice
                                        : completed && !mistakes.contains(c.id)
                                        ? PhraseReviewResult.canUse
                                        : null,
                                  );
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
                      chosen == q.answer ? '答对了 · 本题已完成' : '再看一遍 · 已加入待复习',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(q.reason),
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
                        await _talk(context, ref, c, '${c.setup} ${c.example}');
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
              child: const Text('回到目录'),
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../authentication/presentation/account_storage.dart';
import '../data/book_lesson_memory.dart';
import '../data/reading_class_recap.dart';
import '../data/reading_learning_memory.dart';
import 'reading_recent_provider.dart';

Future<bool> showReadingMemory(
  BuildContext context,
  ReadingProfile profile,
  String page, {
  Map<String, dynamic>? currentLesson,
  String? currentTitle,
}) async {
  final String account = _account(context);
  final List<String> words = profile.reviewWords(<String>[page], limit: 5);
  return await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (BuildContext sheet) => Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? child) =>
              ref.watch(studyAccountProvider) != account
              ? const _ChangedAccount()
              : SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '学习记忆',
                          style: Theme.of(sheet).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        Text('整本伴读已完成 ${profile.completedLessons} 节课'),
                        const SizedBox(height: 10),
                        if (words.isNotEmpty) ...<Widget>[
                          const Text('本页可以再练的词'),
                          Wrap(
                            spacing: 7,
                            children: <Widget>[
                              for (final String word in words)
                                Chip(label: Text(word)),
                            ],
                          ),
                        ] else
                          const Text('这页暂时没有需要复习的旧词。'),
                        Text(
                          profile.needsHints
                              ? '遇到难题时，老师会先给一个简短线索。'
                              : '独立答对后，老师会拉长再次复习的间隔。',
                        ),
                        if (currentLesson != null)
                          _LessonProgress(currentTitle ?? '', currentLesson),
                        if (account.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => showReadingRecaps(sheet),
                            icon: const Icon(Icons.history_rounded),
                            label: const Text('最近绘本与课堂回顾'),
                          ),
                        const Divider(height: 28),
                        const Text('跨书记忆按账号保存在本机，只记录课次数、教材词和练习表现，不保存录音和对话原文。'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          children: <Widget>[
                            TextButton(
                              onPressed: () async {
                                final bool? clear = await showDialog<bool>(
                                  context: sheet,
                                  builder: (BuildContext dialog) => AlertDialog(
                                    title: const Text('清除跨书学习记忆？'),
                                    content: const Text(
                                      '课次数和跨书复习记录会被清除。单本书的续课进度、课堂回顾、错题本和收藏都会保留。',
                                    ),
                                    actions: <Widget>[
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, false),
                                        child: const Text('取消'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, true),
                                        child: const Text('确认清除'),
                                      ),
                                    ],
                                  ),
                                );
                                if ((clear ?? false) && sheet.mounted) {
                                  Navigator.pop(sheet, true);
                                }
                              },
                              child: const Text('清除跨书记忆'),
                            ),
                            FilledButton.tonal(
                              onPressed: () => Navigator.pop(sheet, false),
                              child: const Text('继续阅读'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ) ??
      false;
}

String _account(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(studyAccountProvider);

class _ChangedAccount extends StatelessWidget {
  const _ChangedAccount();

  @override
  Widget build(BuildContext context) => const SafeArea(
    child: Padding(padding: EdgeInsets.all(22), child: Text('账号已切换，请重新打开。')),
  );
}

class _LessonProgress extends StatelessWidget {
  const _LessonProgress(this.title, this.lesson);
  final String title;
  final Map<String, dynamic> lesson;

  @override
  Widget build(BuildContext context) {
    final String phase = switch (lesson['stage']) {
      'story' => '读故事',
      'words' => '练词句',
      'quiz' => '随堂小测',
      'reflection' => '分享想法',
      'done' => '已完成',
      _ => '进行中',
    };
    final List<String> questions =
        (lesson['recent'] as List<Object?>? ?? const <Object?>[])
            .whereType<String>()
            .toList();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('本节进度与练习题'),
      subtitle: Text('$title · $phase'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '小测首答正确 ${lesson['correct'] ?? 0} / ${lesson['attempts'] ?? 0} · 跳过 ${lesson['skipped'] ?? 0}',
        ),
        if (lesson['echo'] case final String echo when echo.isNotEmpty)
          Text('待跟读  $echo'),
        if (lesson['prompt'] case final String prompt
            when prompt.isNotEmpty && lesson['done'] != true)
          Text('当前任务  $prompt'),
        if (questions.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          const Text('最近练习题（相邻重复题已合并，不代表实际对话次数）'),
          for (final String line in questions.reversed.take(8))
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(line)),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

Future<void> showReadingRecaps(BuildContext context) async {
  final String owner = _account(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ReadingRecaps(owner),
  );
}

class _ReadingRecaps extends ConsumerStatefulWidget {
  const _ReadingRecaps(this.owner);
  final String owner;

  @override
  ConsumerState<_ReadingRecaps> createState() => _ReadingRecapsState();
}

class _ReadingRecapsState extends ConsumerState<_ReadingRecaps> {
  late final ReadingClassRecaps _store;
  RecapState? _state;
  bool _saving = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _store = ReadingClassRecaps(bookLessonScope(ref));
    if (widget.owner.isNotEmpty &&
        ref.read(studyAccountProvider) == widget.owner) {
      _refresh();
    }
  }

  Future<void> _refresh({Future<void> Function()? save}) async {
    if (_saving || ref.read(studyAccountProvider) != widget.owner) return;
    setState(() => _saving = true);
    try {
      if (save != null) await save();
      _state = await _store.read();
      _error = false;
    } catch (_) {
      _error = true;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clear({required bool turnOff}) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: Text(turnOff ? '关闭并清除课堂回顾？' : '清除课堂回顾？'),
        content: const Text('仅删除当前账号在本机的对话文字，保留练习进度和收藏。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('确认清除'),
          ),
        ],
      ),
    );
    if ((yes ?? false) && mounted) {
      await _refresh(
        save: turnOff ? () => _store.setEnabled(false) : _store.clear,
      );
    }
  }

  String _time(int millis) {
    final DateTime time = DateTime.fromMillisecondsSinceEpoch(millis);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${time.month} 月 ${time.day} 日 ${two(time.hour)}:${two(time.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(studyAccountProvider) != widget.owner) {
      return const _ChangedAccount();
    }
    if (widget.owner.isEmpty) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('登录后可查看这个账号的本机阅读记录。'),
        ),
      );
    }
    final List<ReadingRecentItem> books = ref
        .watch(readingRecentProvider)
        .where(
          (ReadingRecentItem entry) =>
              entry.kind == ReadingRecentKind.pictureBook,
        )
        .toList();
    final RecapState? state = _state;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
        children: <Widget>[
          Text('最近绘本与课堂回顾', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          const Text(
            '本机最近打开的绘本',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          if (books.isEmpty) const Text('这个账号还没有绘本打开记录。'),
          for (final ReadingRecentItem item in books)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(item.title),
              subtitle: Text(_time(item.openedAtMs)),
            ),
          if (books.isNotEmpty)
            const Text('这里只记录最近打开时间。进入对应的整本伴读，点「学习记忆」可查看本节进度和练习题。'),
          const Divider(height: 28),
          if (_error)
            TextButton(
              onPressed: _refresh,
              child: const Text('本机课堂回顾暂时不可用，点此重试'),
            )
          else if (state != null) ...<Widget>[
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: state.enabled,
              title: const Text('在本机保存伴读对话文字'),
              subtitle: const Text(
                '只保存开启后孩子和外教的文字，不保留录音，不同步到云端。最多保留近 7 天的 5 节课，每节最近 40 条，清理缓存后会丢失。',
              ),
              onChanged: _saving
                  ? null
                  : (bool on) {
                      if (on) {
                        _refresh(save: () => _store.setEnabled(true));
                      } else {
                        _clear(turnOff: true);
                      }
                    },
            ),
            if (state.classes.isEmpty)
              Text(state.enabled ? '下次和外教对话后，就可以在这里回顾。' : '未开启期间的对话无法回放。'),
            for (final ClassRecap entry in state.classes)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(entry.title),
                subtitle: Text(
                  '${_time(entry.lines.last.at)} · ${entry.lines.length} 条',
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final RecapLine line in entry.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('${line.child ? '孩子' : '老师'}  ${line.text}'),
                    ),
                ],
              ),
            if (state.classes.isNotEmpty)
              TextButton.icon(
                onPressed: _saving ? null : () => _clear(turnOff: false),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('清除课堂回顾'),
              ),
          ] else
            const LinearProgressIndicator(),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ),
        ],
      ),
    );
  }
}

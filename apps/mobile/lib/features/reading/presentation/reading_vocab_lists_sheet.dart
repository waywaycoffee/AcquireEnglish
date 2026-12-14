import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../words/presentation/word_book_provider.dart';
import '../data/reading_vocab_lists.dart';

Future<void> showReadingVocabListsSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext ctx) {
      return const _ReadingVocabListsSheet();
    },
  );
}

class _ReadingVocabListsSheet extends ConsumerStatefulWidget {
  const _ReadingVocabListsSheet();

  @override
  ConsumerState<_ReadingVocabListsSheet> createState() =>
      _ReadingVocabListsSheetState();
}

class _ReadingVocabListsSheetState
    extends ConsumerState<_ReadingVocabListsSheet> {
  final TextEditingController _input = TextEditingController();
  int _tab = 0;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _loadFile() async {
    try {
      final XFile? file = await openFile(
        acceptedTypeGroups: const <XTypeGroup>[
          XTypeGroup(
            label: '词表',
            extensions: <String>['txt', 'csv'],
            mimeTypes: <String>['text/plain', 'text/csv'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > 1024 * 1024) throw const FormatException();
      final String text = await file.readAsString();
      if (mounted) await _confirm(text);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请选择 1 MB 以内的 UTF-8 纯英文词表（TXT 或 CSV）')),
        );
    }
  }

  Future<void> _confirm(String text) async {
    final Set<String> words = parseReadingWords(text);
    final ReadingVocabLists current = ref.read(readingVocabListsProvider);
    final bool known = _tab == 0;
    words.removeAll(known ? current.known : current.focus);
    final int moved = words
        .intersection(known ? current.focus : current.known)
        .length;
    final String target = known ? '已会词' : '重点词';
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('导入到$target'),
        content: Text(
          words.isEmpty
              ? '没有新词。请用空格、逗号或换行分隔英文单词。'
              : '去重后新增 ${words.length} 个词，其中 $moved 个将从另一名单移入。\n\n${words.take(16).join(" · ")}${words.length > 16 ? "…" : ""}',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          if (words.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认导入'),
            ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await ref
        .read(readingVocabListsProvider.notifier)
        .importWords(words, known: known);
    if (!mounted) return;
    _input.clear();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已导入 ${words.length} 个词到$target')));
  }

  Future<void> _addCurrent() async {
    if (_input.text.trim().contains(RegExp(r'[\s,;，；]'))) {
      await _confirm(_input.text);
      return;
    }
    final String word = normalizeWord(_input.text);
    if (word.length < 2) return;
    if (_tab == 0) {
      await ref.read(readingVocabListsProvider.notifier).markKnown(word);
    } else {
      await ref.read(readingVocabListsProvider.notifier).markFocus(word);
    }
    if (mounted) _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final ReadingVocabLists lists = ref.watch(readingVocabListsProvider);
    final List<String> words = (_tab == 0 ? lists.known : lists.focus).toList()
      ..sort();
    final double bottom = MediaQuery.paddingOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 16),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.62,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                '词表导入与管理',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 4),
              const Text(
                '已会词不计入生词，重点词优先练习。粘贴英文词表或选择 TXT、CSV，确认后导入。',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              SegmentedButton<int>(
                segments: <ButtonSegment<int>>[
                  ButtonSegment<int>(
                    value: 0,
                    label: Text('已会词 ${lists.knownCount}'),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    label: Text('重点词 ${lists.focusCount}'),
                    icon: const Icon(Icons.flag_outlined, size: 18),
                  ),
                ],
                selected: <int>{_tab},
                onSelectionChanged: (Set<int> next) {
                  setState(() => _tab = next.first);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: _tab == 0 ? '加入已会单词' : '加入强制生词',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _addCurrent(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '选择词表文件',
                    onPressed: _loadFile,
                    icon: const Icon(Icons.upload_file),
                  ),
                  FilledButton(
                    onPressed: _addCurrent,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppDesignTokens.brandGreenDark,
                    ),
                    child: const Text('添加'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: words.isEmpty
                    ? Center(
                        child: Text(
                          _tab == 0 ? '还没有已会词' : '还没有重点词',
                          style: const TextStyle(color: Color(0xFF8A8A8A)),
                        ),
                      )
                    : ListView.separated(
                        itemCount: words.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (BuildContext context, int index) {
                          final String w = words[index];
                          return ListTile(
                            dense: true,
                            title: Text(w),
                            trailing: IconButton(
                              tooltip: '移除',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                if (_tab == 0) {
                                  unawaited(
                                    ref
                                        .read(
                                          readingVocabListsProvider.notifier,
                                        )
                                        .removeKnown(w),
                                  );
                                } else {
                                  unawaited(
                                    ref
                                        .read(
                                          readingVocabListsProvider.notifier,
                                        )
                                        .removeFocus(w),
                                  );
                                }
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Set<String> parseReadingWords(String text) => text
    .toLowerCase()
    .replaceAll('\ufeff', '')
    .split(RegExp(r'[\s,;，；"]+'))
    .where((String word) => RegExp(r"^[a-z][a-z'-]{0,62}[a-z]$").hasMatch(word))
    .map(normalizeWord)
    .toSet();

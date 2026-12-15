import 'package:flutter/material.dart';

import '../data/reading_learning_memory.dart';

Future<bool> showReadingMemory(
  BuildContext context,
  ReadingProfile profile,
  String page,
) async {
  final List<String> words = profile.reviewWords(<String>[page], limit: 5);
  return await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (BuildContext sheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('学习记忆', style: Theme.of(sheet).textTheme.titleLarge),
                const SizedBox(height: 12),
                Text('整本伴读已完成 ${profile.completedLessons} 节课'),
                const SizedBox(height: 10),
                if (words.isNotEmpty) ...<Widget>[
                  const Text('本页可以再练的词'),
                  Wrap(
                    spacing: 7,
                    children: <Widget>[
                      for (final String word in words) Chip(label: Text(word)),
                    ],
                  ),
                ] else
                  const Text('这页暂时没有需要复习的旧词。'),
                Text(
                  profile.needsHints
                      ? '遇到难题时，老师会先给一个简短线索。'
                      : '独立答对后，老师会拉长再次复习的间隔。',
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
                              '课次数和跨书复习记录会被清除。单本书的续课进度、错题本和收藏都会保留。',
                            ),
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
                        if (clear == true && sheet.mounted)
                          Navigator.pop(sheet, true);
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
      ) ??
      false;
}

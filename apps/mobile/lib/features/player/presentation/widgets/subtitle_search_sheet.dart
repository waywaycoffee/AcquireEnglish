import 'package:flutter/material.dart';

import '../player_mock_state.dart';

Future<int?> showSubtitleSearchSheet(
  BuildContext context,
  List<PlayerSubtitleLine> lines,
) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext context) {
      String query = '';
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter refresh) {
          final String needle = query.trim().toLowerCase();
          final List<int> matches = <int>[
            if (needle.isNotEmpty)
              for (int index = 0; index < lines.length; index++)
                if (lines[index].english.toLowerCase().contains(needle) ||
                    lines[index].chinese.toLowerCase().contains(needle))
                  index,
          ];
          final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
          return Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: FractionallySizedBox(
              heightFactor: 0.78,
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        autofocus: true,
                        onChanged: (String text) => refresh(() => query = text),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          labelText: '搜索本集字幕',
                          hintText: '输入英文或中文',
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        needle.isEmpty
                            ? '输入关键词后，点结果定位到原句'
                            : '找到 ${matches.length} 句',
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (BuildContext context, int index) {
                          final int lineIndex = matches[index];
                          final PlayerSubtitleLine line = lines[lineIndex];
                          return ListTile(
                            leading: Text(line.startTime),
                            title: Text(
                              line.english.isEmpty
                                  ? line.chinese
                                  : line.english,
                            ),
                            subtitle:
                                line.english.isNotEmpty &&
                                    line.chinese.isNotEmpty
                                ? Text(line.chinese)
                                : null,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).pop(lineIndex),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

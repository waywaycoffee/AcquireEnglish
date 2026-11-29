import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import 'word_book_library_theme.dart';

enum AewbImportMode { aewb, list, script }

/// Dark-first chooser for custom word books on the 词书 shelf.
Future<AewbImportMode?> showAewbImportSheet(BuildContext context) {
  final WordBookLibraryTheme theme = WordBookLibraryTheme.of(context);
  return showModalBottomSheet<AewbImportMode>(
    context: context,
    backgroundColor: AppDesignTokens.appWhite,
    showDragHandle: true,
    builder: (BuildContext ctx) {
      Widget tile({
        required IconData icon,
        required String title,
        required String subtitle,
        required AewbImportMode mode,
      }) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: AppDesignTokens.softGray,
            borderRadius: BorderRadius.circular(14),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: AppDesignTokens.borderGray),
              ),
              leading: Icon(icon, color: theme.accent),
              title: Text(
                title,
                style: TextStyle(
                  color: theme.title,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                subtitle,
                style: TextStyle(color: theme.subtitle, fontSize: 12),
              ),
              onTap: () => Navigator.pop(ctx, mode),
            ),
          ),
        );
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '导入词书',
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: theme.title,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '游戏台词、兴趣词表都可以做成词书。请只使用你有权使用的文本。',
                style: TextStyle(color: theme.subtitle, fontSize: 13, height: 1.35),
              ),
              const SizedBox(height: 14),
              tile(
                icon: Icons.menu_book_rounded,
                title: '爱快词书 .aewb',
                subtitle: '专属格式，含释义、音标和作者信息',
                mode: AewbImportMode.aewb,
              ),
              tile(
                icon: Icons.table_rows_rounded,
                title: '词表 CSV / TXT / Excel',
                subtitle: '每行一词，或 word,释义',
                mode: AewbImportMode.list,
              ),
              tile(
                icon: Icons.subtitles_rounded,
                title: '台词或字幕',
                subtitle: '从 txt / srt 提取不重复的单词，可让云端补释义',
                mode: AewbImportMode.script,
              ),
            ],
          ),
        ),
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import 'word_book_library_theme.dart';

/// Confirm twin for 词书 shelf — coral AE shell (no oak light-only).
class WordbookConfirmPreview extends StatelessWidget {
  const WordbookConfirmPreview({super.key});

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Brightness.dark;
    final WordBookLibraryTheme t = WordBookLibraryTheme.dark;
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  'AE',
                  style: TextStyle(
                    color: t.accent,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '我的词书',
                  style: TextStyle(
                    color: t.title,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
                const Spacer(),
                Icon(Icons.cloud_download_outlined, color: t.accent),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: t.wood,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: t.accent,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Text(
                        '词书',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: t.onAccent,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '句型书',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: t.subtitle,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                for (final (String, String) book in <(String, String)>[
                  ('中考核心词汇', '1200 词'),
                  ('四级词书', '4500 词'),
                  ('情景收藏本', '86 词'),
                  ('应用语块', '320 块'),
                ])
                  SizedBox(
                    width: (MediaQuery.sizeOf(context).width - 44) / 2,
                    child: Container(
                      height: 150,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: t.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF343845)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            width: 36,
                            height: 48,
                            decoration: BoxDecoration(
                              color: WordBookLibraryTheme.coverColor(book.$1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            book.$1,
                            style: TextStyle(
                              color: t.title,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            book.$2,
                            style: TextStyle(
                              color: t.accent,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: t.accent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '开始背单词',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: t.onAccent,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

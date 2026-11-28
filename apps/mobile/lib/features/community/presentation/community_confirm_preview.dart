import 'package:flutter/material.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';

/// Confirm twin for 社区 under coral AE sidebar shell (含社区热门榜).
class CommunityConfirmPreview extends StatelessWidget {
  const CommunityConfirmPreview({super.key});

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Brightness.dark;
    final Color bg = AppDesignTokens.softWhite;
    final Color card = AppDesignTokens.appWhite;
    final Color accent = AppDesignTokens.navAccent;
    final Color text = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '学习社区',
                          style: TextStyle(
                            color: text,
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        ),
                        Text(
                          '素材可 fork · 输出可互评 · 拒绝打卡灌水',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.table_restaurant_outlined, color: accent),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: <Widget>[
                    for (final (String, bool) tab in <(String, bool)>[
                      ('考试', false),
                      ('素材', false),
                      ('热门', true),
                      ('反馈', false),
                      ('我的', false),
                    ])
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: tab.$2 ? accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            tab.$1,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tab.$2
                                  ? AppDesignTokens.onAccent
                                  : muted,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: <Widget>[
                  Text(
                    '社区热门榜',
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '看别人今天学过的视频与读过的书',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '今日视频',
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final (int, String, String) row in <(int, String, String)>[
                    (1, 'Friends S01E01', '128 人在学'),
                    (2, 'TED · Keep Learning', '96 人在学'),
                    (3, 'VOA Learning English', '74 人在学'),
                  ])
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppDesignTokens.borderGray),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: row.$1 == 1
                                  ? accent
                                  : AppDesignTokens.softGray,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${row.$1}',
                              style: TextStyle(
                                color: row.$1 == 1
                                    ? AppDesignTokens.onAccent
                                    : muted,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            width: 48,
                            height: 36,
                            decoration: BoxDecoration(
                              color: AppDesignTokens.navAccentSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              Icons.play_circle_fill_rounded,
                              color: accent,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  row.$2,
                                  style: TextStyle(
                                    color: text,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  row.$3,
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    '今日书籍',
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppDesignTokens.borderGray),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.menu_book_rounded, color: accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Magic Tree House 01',
                            style: TextStyle(
                              color: text,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '41 人在读',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

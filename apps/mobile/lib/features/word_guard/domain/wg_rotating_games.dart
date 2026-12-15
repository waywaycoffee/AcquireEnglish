/// 玩玩「今日轮动」旁线小游戏（对齐塔塔大冒险的轮动入口）。
///
/// 主线仍是森林守卫塔防；这里只轮换轻量玩法，用日历日取模，同一天内不变。
class WgRotatingGame {
  const WgRotatingGame({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.assetHtml,
    required this.tag,
  });

  final String id;
  final String title;
  final String subtitle;
  final String assetHtml;
  final String tag;
}

/// 当前可轮动的旁线池。酷跑 + 词跃（OpenGame platformer）按日历日取模轮换。
const List<WgRotatingGame> kWgRotatingGames = <WgRotatingGame>[
  WgRotatingGame(
    id: 'kupao_forest',
    title: '酷跑森林',
    subtitle: '四扇门迎面冲来，滑到正确英文再穿过去',
    assetHtml: 'assets/webview/kupao_forest/index.html',
    tag: '今日轮动',
  ),
  WgRotatingGame(
    id: 'ciyue_jungle',
    title: '词跃丛林',
    subtitle: '看清词义，踩对英文单词向上跳',
    assetHtml: 'assets/webview/ciyue_jungle/index.html',
    tag: '今日轮动',
  ),
];

/// Picks today's featured rotating game (stable for the local calendar day).
WgRotatingGame wgRotatingGameForDay([DateTime? now]) {
  final DateTime day = now ?? DateTime.now();
  // 用本地日期对应的 UTC 零点计天，跨月和夏令时也只前进一格。
  final int seed = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2026, 12, 14)).inDays;
  const List<WgRotatingGame> pool = kWgRotatingGames;
  if (pool.isEmpty) {
    throw StateError('kWgRotatingGames is empty');
  }
  return pool[seed % pool.length];
}

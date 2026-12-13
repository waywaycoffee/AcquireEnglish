import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../player/presentation/widgets/study_shell_tokens.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';

enum HomeInpageTab { study, recommend, settings }

/// 学习首页保留待办、推荐和配置，视频入口打开独立的浏览页。
class HomeInpageTabBar extends StatelessWidget {
  const HomeInpageTabBar({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final HomeInpageTab value;
  final ValueChanged<HomeInpageTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < HomeInpageTab.values.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              flex: HomeInpageTab.values[i] == HomeInpageTab.study ? 3 : 2,
              child: _TabButton(
                label: switch (HomeInpageTab.values[i]) {
                  HomeInpageTab.study => '今日待办',
                  HomeInpageTab.recommend => '推荐',
                  HomeInpageTab.settings => '配置',
                },
                selected: value == HomeInpageTab.values[i],
                colors: colors,
                onTap: () => onChanged(HomeInpageTab.values[i]),
              ),
            ),
          ],
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _TabButton(
              label: '视频',
              selected: false,
              colors: colors,
              onTap: () => context.go(AppNavDestination.library.route),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final StudyShellColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Material 的 elevation 变化是带动画的，切换时每帧都要重绘阴影，
    // 在 60fps 采样里表现为 20–40ms 的 raster 尖峰。这里改成静态 BoxShadow，
    // 切换瞬间直接换掉，不再逐帧插值。
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: selected
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? colors.accent : colors.card,
            borderRadius: BorderRadius.circular(14),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: selected
                      ? null
                      : Border.all(color: colors.border),
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: selected ? colors.accentOn : colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Confirm / design twin for the three home tabs (no Riverpod).
class HomeTabConfirmPreview extends StatelessWidget {
  const HomeTabConfirmPreview({required this.tab, super.key});

  final HomeInpageTab tab;

  @override
  Widget build(BuildContext context) {
    AppDesignTokens.brightness = Brightness.dark;
    final StudyShellColors colors = StudyShellColors.dark;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Row(
          children: <Widget>[
            const _ConfirmRail(),
            Expanded(
              child: Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Row(
                      children: <Widget>[
                        Text(
                          'AE',
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'AcquireEnglish',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.notifications_none_rounded,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 8),
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: colors.accentSoft,
                          child: Icon(
                            Icons.person,
                            size: 16,
                            color: colors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Good morning, Alex! 🌅',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Let's keep building your English edge.",
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  HomeInpageTabBar(value: tab, onChanged: (_) {}),
                  Expanded(
                    child: switch (tab) {
                      HomeInpageTab.study => const _StudyTabPreview(),
                      HomeInpageTab.recommend => const _RecommendTabPreview(),
                      HomeInpageTab.settings => const _SettingsTabPreview(),
                    },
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

class _ConfirmRail extends StatelessWidget {
  const _ConfirmRail();

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.dark;
    const List<IconData> icons = <IconData>[
      Icons.home_rounded,
      Icons.auto_awesome_outlined,
      Icons.tune_outlined,
      Icons.hub_outlined,
      Icons.ondemand_video_outlined,
      Icons.psychology_outlined,
      Icons.chrome_reader_mode_outlined,
    ];
    return Container(
      width: 52,
      color: colors.surface,
      child: Column(
        children: <Widget>[
          const SizedBox(height: 8),
          for (int i = 0; i < icons.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Icon(
                icons[i],
                size: 22,
                color: i == 0 ? colors.accent : colors.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

class _StudyTabPreview extends StatelessWidget {
  const _StudyTabPreview();

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.dark;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: <Widget>[
        _SectionHeader(
          colors: colors,
          title: '今日学习',
          action: null,
          chevron: true,
        ),
        const SizedBox(height: 8),
        _VideoStudyRow(colors: colors),
        const SizedBox(height: 8),
        Text(
          '单词 28    短语 9    句子 5',
          style: TextStyle(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 14),
        _SectionHeader(
          colors: colors,
          title: '今日阅读',
          action: null,
          chevron: true,
        ),
        const SizedBox(height: 8),
        _ReadingCoversCard(colors: colors),
        const SizedBox(height: 16),
        _TodayReviewConfirmCard(colors: colors),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Text(
              '今日学习日志',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.info_outline, size: 14, color: colors.accent),
            const Spacer(),
            Icon(Icons.calendar_today_outlined, size: 13, color: colors.accent),
            const SizedBox(width: 4),
            Text(
              '无学习记录',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: colors.accent),
          ],
        ),
      ],
    );
  }
}

class _RecommendTabPreview extends StatelessWidget {
  const _RecommendTabPreview();

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.dark;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: <Widget>[
        _SectionHeader(colors: colors, title: 'i+1 视频', action: '按水平'),
        const SizedBox(height: 8),
        _CoverGrid(
          colors: colors,
          titles: const <String>['Friends S01E01', 'TED Daily', 'VOA Slow'],
        ),
        const SizedBox(height: 16),
        _SectionHeader(colors: colors, title: 'i+1 书籍', action: '按水平'),
        const SizedBox(height: 8),
        _CoverGrid(
          colors: colors,
          titles: const <String>['Magic Tree House', 'Charlotte\'s Web', '时文精选'],
          books: true,
        ),
        const SizedBox(height: 16),
        _SectionHeader(colors: colors, title: '课程', action: null),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final String name in <String>[
              '国际音标',
              '美式音标',
              '自然拼读',
              '应用语块',
              '场景对话',
              '核心口语9000',
            ])
              SizedBox(
                width: (MediaQuery.sizeOf(context).width - 42) / 2,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.border),
                  ),
                  child: Text(
                    name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SettingsTabPreview extends StatelessWidget {
  const _SettingsTabPreview();

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.dark;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: <Widget>[
        _ConfigTile(
          colors: colors,
          icon: Icons.menu_book_rounded,
          title: '设置词书',
          subtitle: '选择单词 / 短语 / 句型词书',
          cta: '去配置',
        ),
        const SizedBox(height: 10),
        _ConfigTile(
          colors: colors,
          icon: Icons.flag_rounded,
          title: '学习目标',
          subtitle: '考试 / 阶段目标 · 不自动推定水平',
          cta: '去配置',
        ),
        const SizedBox(height: 10),
        _ConfigTile(
          colors: colors,
          icon: Icons.assignment_outlined,
          title: '水平测试',
          subtitle: '词汇量 · CEFR 估级',
          cta: '去配置',
        ),
        const SizedBox(height: 10),
        _ConfigTile(
          colors: colors,
          icon: Icons.smart_toy_outlined,
          title: '选定数字人',
          subtitle: '点下方头像即可切换伙伴',
          cta: '去配置',
        ),
        const SizedBox(height: 16),
        Text(
          '当前伙伴',
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (int i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: i == 0 ? colors.accent : colors.border,
                        width: i == 0 ? 2.5 : 1,
                      ),
                      color: colors.surfaceRaised,
                    ),
                    child: Icon(
                      Icons.person_rounded,
                      color: i == 0 ? colors.accent : colors.textMuted,
                    ),
                  ),
                ),
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.accent),
                ),
                child: Icon(Icons.add, color: colors.accent),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.colors,
    required this.title,
    required this.action,
    this.chevron = false,
  });

  final StudyShellColors colors;
  final String title;
  final String? action;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ),
        if (action != null)
          Text(
            action!,
            style: TextStyle(
              color: colors.accent,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          )
        else if (chevron)
          Icon(Icons.chevron_right, color: colors.accent, size: 20),
      ],
    );
  }
}

class _VideoStudyRow extends StatelessWidget {
  const _VideoStudyRow({required this.colors});
  final StudyShellColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 108,
      child: Row(
        children: <Widget>[
          Expanded(
            child: _FakeCover(
              colors: colors,
              badge: '精听18分',
              icon: Icons.mic_none_rounded,
              tint: const Color(0xFF3A2A28),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _FakeCover(
              colors: colors,
              badge: '换一部',
              icon: Icons.location_city_rounded,
              tint: const Color(0xFF243044),
            ),
          ),
        ],
      ),
    );
  }
}

class _FakeCover extends StatelessWidget {
  const _FakeCover({
    required this.colors,
    required this.badge,
    required this.icon,
    required this.tint,
  });

  final StudyShellColors colors;
  final String badge;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: tint,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Icon(icon, color: colors.accent.withValues(alpha: 0.85), size: 36),
            Positioned(
              left: 8,
              bottom: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xCC000000),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadingCoversCard extends StatelessWidget {
  const _ReadingCoversCard({required this.colors});
  final StudyShellColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 108,
      child: Row(
        children: <Widget>[
          for (final (String, String, Color) book in <(String, String, Color)>[
            ('精读学习', '生词 12', const Color(0xFF2E4634)),
            ('阅读精选', '生词 8', const Color(0xFF5E2430)),
          ]) ...<Widget>[
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: book.$3,
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        left: 8,
                        top: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              book.$2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Text(
                          book.$1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (book.$1 == '精读学习') const SizedBox(width: 10),
          ],
        ],
      ),
    );
  }
}

class _TodayReviewConfirmCard extends StatelessWidget {
  const _TodayReviewConfirmCard({required this.colors});
  final StudyShellColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.accent.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '今日复习',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: colors.accent, size: 22),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '到期 · 单词 36 · 短语 12 · 句子 4',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: <Widget>[
              _ConfirmChip(
                label: '剧句 7',
                background: colors.surfaceRaised,
                foreground: colors.textPrimary,
              ),
              _ConfirmChip(
                label: '错题 5',
                background: colors.accent,
                foreground: colors.accentOn,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            '场景掌握',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: colors.surfaceRaised,
              borderRadius: BorderRadius.circular(6),
            ),
            child: FractionallySizedBox(
              widthFactor: 0.42,
              alignment: Alignment.centerLeft,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '近14天 3/7 达标 · 42%',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.accentOn,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {},
              child: const Text(
                '开始复习',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              '有 1 项逾期',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: 12),
          Text(
            '近期看过',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            child: Row(
              children: <Widget>[
                for (final Color tint in <Color>[
                  const Color(0xFF3D3428),
                  const Color(0xFF243044),
                  const Color(0xFF2E4634),
                ])
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.image_outlined,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfirmChip extends StatelessWidget {
  const _ConfirmChip({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _CoverGrid extends StatelessWidget {
  const _CoverGrid({
    required this.colors,
    required this.titles,
    this.books = false,
  });

  final StudyShellColors colors;
  final List<String> titles;
  final bool books;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 110,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          for (final String title in titles)
            Container(
              width: 120,
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    books ? Icons.menu_book_rounded : Icons.ondemand_video_rounded,
                    color: colors.accent,
                  ),
                  const Spacer(),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ConfigTile extends StatelessWidget {
  const _ConfigTile({
    required this.colors,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.cta,
  });

  final StudyShellColors colors;
  final IconData icon;
  final String title;
  final String subtitle;
  final String? cta;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: colors.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (cta != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                cta!,
                style: TextStyle(
                  color: colors.accentOn,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

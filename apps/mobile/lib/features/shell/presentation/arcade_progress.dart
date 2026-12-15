import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../router/app_router.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../../grammar_level/data/grammar_level_api.dart';
import '../../grammar_level/data/grammar_level_models.dart';
import '../../growth/presentation/growth_provider.dart';
import '../../home/presentation/learning_dashboard_provider.dart';
import '../../word_guard/domain/word_guard_stages.dart';
import '../../word_guard/domain/wg_rotating_games.dart';
import '../../word_guard/presentation/wg_rotating_game_screen.dart';
import '../../word_guard/presentation/forest_journal.dart';
import '../../word_guard/presentation/wg_hall_screen.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../reading/presentation/reading_library_provider.dart';
import '../../word_guard/domain/word_guard_collectibles.dart';
import '../../word_guard/presentation/word_guard_collectibles_provider.dart';
import '../../writing/data/writing_draft_store.dart';
import 'arcade.dart';
import 'watch_feed_screen.dart'
    show resumeEpisode, watchCoursesFor, WatchLaneId;

void openPracticePlayer(BuildContext context, WidgetRef ref) {
  final LibraryCourseData? course = watchCoursesFor(
    all: ref.read(libraryCatalogProvider),
    lane: WatchLaneId.inProgress,
    fineId: 'all',
  ).firstOrNull;
  if (course == null) {
    context.push('/library?view=list');
    return;
  }
  final LibraryEpisodeItem episode =
      resumeEpisode(course) ?? course.episodes.first;
  context.pushNamed(
    SGRoute.player.name,
    pathParameters: <String, String>{'episodeId': episode.id},
    queryParameters: <String, String>{'courseId': course.id, 'autoplay': '1'},
  );
}

class StudyProgress extends ConsumerWidget {
  const StudyProgress({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserGrowth g = ref.watch(userGrowthProvider);
    final int percent = ref
        .watch(homeLearningActivityStatsProvider)
        .todayProgressPercent;
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    final ReviewDay day =
        review.days[reviewDayKey(DateTime.now())] ?? const ReviewDay();
    final int drafts = ref.watch(writingDraftsProvider).length;
    final AsyncValue<GrammarPath> path = ref.watch(grammarPathProvider);
    final List<GrammarPointNode> points =
        path.asData?.value.allPoints ?? const <GrammarPointNode>[];
    final int done = points.where((GrammarPointNode p) => p.mastered).length;
    final int due = review.records.values
        .where(
          (ReviewRecord r) => !r.isNew && !r.card.due.isAfter(DateTime.now()),
        )
        .length;
    final int total = day.reviews + due;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ArcadeHero(
          petMotion: DoorPetMotion.study,
          tag: '每日主线',
          title: '今日学习',
          subtitle: '已学 ${g.today.studyMinutes} 分钟 · ${g.streakDays} 天连续学习',
          action: '继续主线',
          image: 'word_guard/wg-pet-leafCat.png',
          onTap: () => context.push('/home'),
          extra: ref.watch(learningActivityProvider).today.checkedIn
              ? '已打卡'
              : '待打卡',
          caption: '今日目标',
          status: '$percent%',
          value: percent / 100,
          color: context.arcade.lilac,
        ),
        ArcadeTitle('技能树', hint: '${g.currentXP} / ${g.nextLevelXP} XP'),
        ArcadePanel(
          padding: 8,
          child: Column(
            children: <Widget>[
              for (final (
                    int index,
                    (
                      String label,
                      IconData icon,
                      String route,
                      String detail,
                      double? value,
                    ),
                  )
                  in <(String, IconData, String, String, double?)>[
                    (
                      '单词',
                      Icons.text_fields,
                      '/vocab',
                      '今日新学 ${day.newLearned} / ${review.dailyNewLimit} 词',
                      review.dailyNewLimit > 0
                          ? day.newLearned / review.dailyNewLimit
                          : null,
                    ),
                    (
                      '复习',
                      Icons.history,
                      '/review',
                      '今日已练 ${day.reviews} 次 · $due 待复习',
                      total > 0 ? day.reviews / total : null,
                    ),
                    (
                      '语法闯关',
                      Icons.route_outlined,
                      '/grammar',
                      points.isEmpty
                          ? (path.hasError ? '暂时无法加载，点此重试' : '查看语法关卡')
                          : '已掌握 $done / ${points.length} 个知识点',
                      points.isEmpty ? null : done / points.length,
                    ),
                    (
                      '写作训练',
                      Icons.edit_note,
                      '/writing',
                      '已保存 $drafts 篇草稿',
                      null,
                    ),
                  ].indexed)
                TextButton(
                  key: ValueKey<String>('skill-$route'),
                  onPressed: () {
                    if (route == '/grammar' &&
                        path.hasError &&
                        points.isEmpty) {
                      ref.invalidate(grammarPathProvider);
                      return;
                    }
                    context.push(route);
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: context.arcade.tile,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: context.arcade.spectrum[index],
                            width: 1.6,
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 18,
                          color: context.arcade.spectrum[index],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    label,
                                    style: context.arcade.text(14),
                                  ),
                                ),
                                if (value != null)
                                  Text(
                                    '${(value.clamp(0, 1) * 100).round()}%',
                                    style: context.arcade.text(
                                      11,
                                      context.arcade.spectrum[index],
                                    ),
                                  )
                                else
                                  Icon(
                                    Icons.chevron_right,
                                    size: 16,
                                    color: context.arcade.mist,
                                  ),
                              ],
                            ),
                            if (value != null) ...<Widget>[
                              const SizedBox(height: 5),
                              ArcadeMeter(
                                value,
                                color: context.arcade.spectrum[index],
                                height: 6,
                              ),
                            ],
                            const SizedBox(height: 4),
                            Text(
                              detail,
                              style: context.arcade.text(
                                11,
                                context.arcade.mist,
                                FontWeight.w500,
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
      ],
    );
  }
}

class ForestProgress extends ConsumerWidget {
  const ForestProgress({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final LearningActivityState activity = ref.watch(learningActivityProvider);
    final LearningDailyRecord today = activity.today;
    final List<String> completed = forestTasks(today);
    final bool claimed = state.journalDay == today.dayKey;
    const int limit = WordGuardCollectiblesState.dailyCandyCap;
    final int left =
        (limit -
                (state.earnDayKey == today.dayKey ? state.candyEarnedToday : 0))
            .clamp(0, limit);
    final int bonus = left.clamp(0, 3);
    final int stage = nextPlayableStageId(state.clearedStageCount);
    final int count = kWordGuardStages.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ArcadePanel(
          color: context.arcade.tile,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    Icons.local_fire_department_outlined,
                    color: context.arcade.coral,
                    size: 18,
                  ),
                  Expanded(
                    child: Text(
                      ' 连续 ${activity.streakDays} 天',
                      style: context.arcade.text(15),
                    ),
                  ),
                  ArcadeTag('糖果 ${state.candy}'),
                ],
              ),
              const SizedBox(height: 8),
              ArcadeMeter(
                (activity.streakDays % 7 == 0 && activity.streakDays > 0
                        ? 7
                        : activity.streakDays % 7) /
                    7,
                count: 7,
              ),
              const SizedBox(height: 8),
              Text(
                '今日学习 ${activity.todayStudyMinutes} 分钟 · ${today.checkedIn ? "已打卡" : "继续学习，完成打卡"}',
                style: context.arcade.text(11, context.arcade.mist),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ArcadeHero(
          petMotion: DoorPetMotion.play,
          tag: state.clearedStageCount >= count ? '全关通关' : '第 $stage 关',
          extra: '★ ${state.totalStars}',
          title: '森林守卫',
          subtitle: '听音辨词，和伙伴守护森林',
          action: state.clearedStageCount >= count ? '挑战满星' : '继续挑战',
          image: 'word_guard/wg-pet-leafCat.png',
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const WgHallScreen())),
          caption: '已通关',
          status: '${state.clearedStageCount} / $count',
          value: state.clearedStageCount / count,
        ),
        const SizedBox(height: 12),
        Material(
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(20),
          child: Ink.image(
            image: const AssetImage('assets/webview/kupao_forest/moon.webp'),
            fit: BoxFit.cover,
            alignment: const Alignment(0, -.45),
            child: Ink(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xEF082E29), Color(0x66052022)],
                ),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                title: const Text(
                  '酷跑森林',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 21,
                  ),
                ),
                subtitle: const Text(
                  '滑动穿词门 · 三座森林无限跑',
                  style: TextStyle(color: Color(0xFFFFECC2), fontSize: 13),
                ),
                trailing: const Icon(
                  Icons.play_circle_fill_rounded,
                  color: Color(0xFFAAFFD2),
                  size: 42,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WgRotatingGameScreen(
                      game: kWgRotatingGames.firstWhere(
                        (g) => g.id == 'kupao_forest',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ArcadeTitle('今日任务', hint: '${completed.length} / 5 完成'),
        ArcadePanel(
          padding: 6,
          child: Column(
            children: <Widget>[
              for (final (String name, IconData icon, String path, String hint)
                  in const <(String, IconData, String, String)>[
                    ('阅读', Icons.menu_book, '/reading', '读一篇或阅读 2 分钟'),
                    (
                      '视听',
                      Icons.movie_outlined,
                      '/library?view=list',
                      '看完一段或观看 2 分钟',
                    ),
                    ('跟读', Icons.mic_none, '/library?tab=dubbing', '完成 3 次跟读'),
                    ('复习', Icons.history, '/review', '学习词汇 2 分钟'),
                    ('收藏', Icons.bookmark_outline, '/reading', '收藏 3 个词、短语或句子'),
                  ])
                TextButton(
                  key: ValueKey<String>('daily-task-$name'),
                  onPressed: () {
                    if (name == '跟读' || name == '视听') {
                      openPracticePlayer(context, ref);
                      return;
                    }
                    if (name == '收藏' || name == '阅读') {
                      final String? id = ref
                          .read(readingLibraryProvider)
                          .continueDoc
                          ?.id;
                      if (name == '收藏') {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('点正文中的单词并收藏，累计收藏 3 个词、短语或句子'),
                          ),
                        );
                      }
                      context.push(
                        id == null
                            ? '/reading/novels'
                            : '/reading/${Uri.encodeComponent(id)}',
                      );
                      return;
                    }
                    context.push(path);
                  },
                  child: Row(
                    children: <Widget>[
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: completed.contains(name)
                            ? context.arcade.mint
                            : context.arcade.tile,
                        child: Icon(
                          completed.contains(name) ? Icons.check : icon,
                          color: completed.contains(name)
                              ? context.arcade.panel
                              : context.arcade.lilac,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(name, style: context.arcade.text(14)),
                            Text(
                              hint,
                              style: context.arcade.text(
                                11,
                                context.arcade.mist,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        completed.contains(name)
                            ? '已完成'
                            : switch (name) {
                                '跟读' => '${today.shadowingCount}/3 次',
                                '收藏' => '${today.favoriteSaveCount}/3 个',
                                '复习' =>
                                  '${today.vocabStudyMilliseconds ~/ 1000}/120 秒',
                                '视听' =>
                                  '${today.videoStudyMilliseconds ~/ 1000}/120 秒',
                                _ =>
                                  '${today.readingStudyMilliseconds ~/ 1000}/120 秒',
                              },
                        style: context.arcade.text(
                          12,
                          completed.contains(name)
                              ? context.arcade.mint
                              : context.arcade.gold,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: context.arcade.mist,
                      ),
                    ],
                  ),
                ),
              Divider(height: 1, color: context.arcade.edge),
              const SizedBox(height: 10),
              Text(
                '今日糖果还可获得 $left / $limit 颗',
                style: context.arcade.text(12, context.arcade.mist),
              ),
              TextButton.icon(
                key: const ValueKey<String>('daily-claim'),
                onPressed: claimed || completed.length < 2
                    ? null
                    : () async {
                        final String result = await ref
                            .read(wordGuardCollectiblesProvider.notifier)
                            .claimJournal();
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(result)));
                        }
                      },
                icon: Icon(
                  Icons.card_giftcard,
                  color: context.arcade.gold,
                  size: 18,
                ),
                label: Text(
                  claimed
                      ? '今日默契已领取'
                      : completed.length >= 2
                      ? '领取默契 +1 · 糖果 +$bonus'
                      : '再完成 ${2 - completed.length} 项 · 默契 +1 · 糖果 +$bonus',
                  style: context.arcade.text(
                    12,
                    claimed ? context.arcade.mint : context.arcade.gold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ProfileProgress extends ConsumerWidget {
  const ProfileProgress({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserGrowth g = ref.watch(userGrowthProvider);
    final String name = ref.watch(authSessionProvider).displayName.trim();
    final int levels = ref
        .watch(wordGuardCollectiblesProvider)
        .clearedStageCount;
    final int peak = g.weekDays.fold<int>(
      1,
      (int peak, GrowthDayMinutes d) => d.minutes > peak ? d.minutes : peak,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ArcadeHero(
          petMotion: DoorPetMotion.profile,
          tag: g.title,
          title: name.isEmpty ? '英语学习者' : name,
          subtitle: '累计 ${g.totalStudyMinutes} 分钟 · 掌握 ${g.activeVocabCount} 词',
          extra: '连续 ${g.streakDays} 天',
          action: '成长报告',
          image: 'growth-level-${g.level.clamp(1, 10)}.webp',
          onTap: () => context.push('/growth?tab=viz'),
          caption: '学习成长',
          status: '${g.currentXP} XP',
          value: g.currentXP / g.nextLevelXP,
          color: context.arcade.gold,
          note:
              '森林守卫已通 $levels 关 · 解锁 ${g.badges.where((GrowthBadge b) => b.unlocked).length} 枚徽章',
        ),
        ArcadeTitle('近七天学习', hint: '共 ${g.weekTotalMinutes} 分钟'),
        ArcadePanel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (final (int i, GrowthDayMinutes day) in g.weekDays.indexed)
                Expanded(
                  child: Tooltip(
                    message: '${day.dayKey} · ${day.minutes} 分钟',
                    child: Column(
                      children: <Widget>[
                        FittedBox(
                          child: Text(
                            '${day.minutes}',
                            style: context.arcade.text(
                              11,
                              day.minutes == peak
                                  ? context.arcade.coral
                                  : context.arcade.mist,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: 4 + 60 * day.minutes / peak,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: day.minutes == 0
                                ? context.arcade.edge
                                : day.minutes == peak
                                ? context.arcade.coral
                                : i < 5
                                ? const Color(0xff548e7a)
                                : context.arcade.lilac,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '周${"一二三四五六日"[DateTime.parse(day.dayKey).weekday - 1]}',
                          style: context.arcade.text(10, context.arcade.mist),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

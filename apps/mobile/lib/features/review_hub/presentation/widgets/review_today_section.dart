import '../../../shared/presentation/learning_palette.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../router/app_router.dart';
import '../../../authentication/presentation/account_storage.dart';
import '../../../daily_path/domain/scene_mastery.dart';
import '../../../daily_path/domain/today_review_summary.dart';
import '../../../daily_path/presentation/course_plan_provider.dart';
import '../../../daily_review/data/memory_item_store.dart';
import '../../../daily_review/data/review_session_draft.dart';
import '../../../daily_review/domain/daily_review.dart';
import '../../../daily_review/presentation/daily_review_provider.dart';
import '../../../exam/data/exam_error_book_store.dart';
import '../../../exam/presentation/exam_profile_provider.dart';
import '../../../home/presentation/widgets/home_membership_section.dart';
import '../../../library/presentation/library_catalog_provider.dart';
import '../../../library/presentation/library_mock_data.dart';
import '../../../library/presentation/widgets/ensuring_course_poster.dart';
import '../../../player/domain/episode_clip_due.dart';
import '../../../player/presentation/learning_resume_provider.dart';
import '../../../reading/data/reading_gloss.dart';
import '../../../reading/domain/reading_doc.dart';
import '../../../reading/presentation/reading_library_provider.dart';
import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/domain/word_review_settings.dart';
import '../../../words/presentation/learner_level_provider.dart';
import '../../../words/presentation/syllabus_books_provider.dart';
import '../../../words/presentation/word_review_settings_provider.dart';

/// Full「今日复习」page body (weiwei 2026-11-29).
class ReviewTodaySection extends ConsumerWidget {
  const ReviewTodaySection({super.key});

  static String _dueDraftScope() => jsonEncode(<Object?>[
        false,
        null,
        false,
        false,
        false,
        null,
        false,
        null,
        null,
        false,
        null,
        false,
        true,
      ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DailyReviewState review = ref.watch(dailyReviewProvider);
    if (review.storageError case final String message) return Text(message);
    final List<ReviewSource> sources = ref
        .watch(reviewSourcesProvider)
        .where((ReviewSource source) => isGeneralReviewSource(source, review))
        .toList(growable: false);
    final DateTime now = ref.watch(reviewClockProvider)();
    final int newQuota = ref.watch(
      wordReviewSettingsProvider.select(
        (WordReviewSettings s) => s.dailyNewLimit,
      ),
    );
    final ReviewPlan plan = reviewPlanForLearnerLevel(
      state: review.withLimit(newQuota.clamp(0, 100)),
      sources: sources,
      now: now,
      threshold: ref.watch(adaptiveReadingFreqThresholdProvider),
      lexicon: ref.watch(readingFrequencyLexiconProvider).asData?.value,
      activeSyllabusBookId: ref.watch(syllabusBooksProvider).activeBookId,
    );
    final TodayReviewDueCounts dueCounts = countDueByKind(
      due: plan.due,
      sources: sources,
    );
    final int clipDue = countDueClips(
      memoryItems: ref.watch(memoryItemStoreProvider),
      records: review.records,
      now: now,
    );
    final int clips = clipDue > 0 ? clipDue : dueCounts.clips;
    final String? familyId = ref.watch(examProfileProvider).familyId;
    final int examErrors = () {
      final List<ExamErrorItem> all = ref.watch(examErrorBookProvider);
      if (familyId == null || familyId.isEmpty) return all.length;
      return all
          .where(
            (ExamErrorItem e) =>
                e.familyId == familyId || e.familyId.isEmpty,
          )
          .length;
    }();
    final List<SceneMasteryRow> scenes = listSceneMasteryRows(
      plans: ref.watch(coursePlanProvider).plans,
      memoryItems: ref.watch(memoryItemStoreProvider),
      records: review.records,
      now: now,
    );
    final List<LibraryCourseData> courses = ref.watch(libraryCatalogProvider);
    final ContinueLearningTarget? video = ref.watch(
      continueLearningTargetProvider,
    );
    final List<LibraryCourseData> recent = () {
      final List<LibraryCourseData> studied = ref
          .watch(recentLearningCoursesProvider)
          .where(
            (LibraryCourseData course) =>
                course.lastStudiedAtMs != null || course.progressPercent > 0,
          )
          .take(6)
          .toList(growable: true);
      if (video != null &&
          !studied.any((LibraryCourseData c) => c.id == video.course.id)) {
        studied.insert(0, video.course);
      }
      return studied;
    }();
    final ReadingDoc? continueDoc =
        ref.watch(readingLibraryProvider).continueDoc;

    final List<ReviewRecord> learned = <ReviewRecord>[
      for (final ReviewSource source in sources)
        if (review.records[source.key] case final ReviewRecord record
            when !record.isNew)
          record,
    ]..sort((ReviewRecord a, ReviewRecord b) =>
        (b.card.lastReview ?? b.firstLearnedAt ?? b.addedAt)
            .compareTo(a.card.lastReview ?? a.firstLearnedAt ?? a.addedAt));
    final bool hasDraft = ReviewSessionDraftStore(
          account: ref.watch(studyAccountProvider),
          scope: _dueDraftScope(),
        ).load(now) !=
        null;
    final int dueTotal = plan.due.length;
    final int minutes =
        dueTotal == 0 ? 0 : ((dueTotal * 20) / 60).ceil().clamp(1, 99);
    final bool canLearn = plan.newAvailable > 0;
    final bool canPractice = learned.isNotEmpty;
    final List<String> preview = _previewTitles(
      dueTotal > 0
          ? plan.due
          : canPractice
              ? learned
              : plan.waiting.take(plan.newAvailable),
      sources,
    );

    final String headline = dueTotal > 0
        ? '把学过的，真正记住'
        : '今天暂时没有待复习内容';
    final String subtitle = dueTotal > 0
        ? '今天优先巩固到期内容'
        : plan.nextDue != null
            ? '下次待复习：${_formatNextDue(plan.nextDue!, now)}。'
            : canPractice
                ? '已学内容可以随时再练。'
                : canLearn
                    ? '先练习已加入计划的内容，系统会安排复习。'
                    : '去词书架选词，或收藏想复习的单词和表达。';
    final String ctaLabel = dueTotal > 0
        ? hasDraft
            ? '继续复习 →'
            : '开始今日复习 →'
        : canPractice
            ? '自由练习已学内容'
            : canLearn
                ? '开始练习新卡片'
                : '去词书架背新词';
    final String sessionRoute = SGRoute.reviewSession.route;
    void onCta() {
      context.push(
        dueTotal > 0
            ? '$sessionRoute?due=1'
            : canPractice
                ? '$sessionRoute?practice=1'
                : canLearn
                    ? '$sessionRoute?learn=1'
                    : '/words/syllabus',
      );
    }

    int? trialDays;
    final Map<String, dynamic>? trial =
        ref.watch(homeTrialProvider).asData?.value;
    if (trial?['in_trial'] == true) {
      final DateTime? ends =
          DateTime.tryParse('${trial?['trial_ends_at'] ?? ''}');
      if (ends != null) {
        final Duration diff = ends.toUtc().difference(DateTime.now().toUtc());
        trialDays = diff.isNegative ? 0 : diff.inDays + 1;
      }
    }

    final Color ink = LearningPalette.ink;
    final Color muted = LearningPalette.muted;
    final Color accent = LearningPalette.accent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: double.infinity,
          decoration:BoxDecoration(color:LearningPalette.soft,borderRadius:BorderRadius.circular(22)),
          padding:const EdgeInsets.all(18),
          child: Row(children:[
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(
          headline,
          style: TextStyle(
            fontSize: 28,
            height: 1.25,
            fontWeight: FontWeight.w900,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(fontSize: 14, height: 1.45, color: muted),
        ),
        if (dueTotal > 0) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            '$dueTotal 条到期 · 约 $minutes 分钟',
            style: TextStyle(
              color: accent,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
            ])),
            const SizedBox(width:10),
            Image.asset('assets/img/ae_medal_4.webp',width:78,height:78,cacheWidth:192,excludeFromSemantics:true),
          ]),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onCta,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: LearningPalette.onAction,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              ctaLabel,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '先回忆，再核对；评分立即保存',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              _CountPill(label: '单词 ${dueCounts.words}', onTap: onCta),
              _CountPill(label: '短语 ${dueCounts.phrases}', onTap: onCta),
              _CountPill(label: '句子 ${dueCounts.sentences}', onTap: onCta),
              _CountPill(
                label: '剧句 $clips',
                onTap: clips > 0
                    ? () => context.push(
                          '${SGRoute.reviewSession.route}?due=1&kind=clip',
                        )
                    : onCta,
              ),
              _CountPill(
                label: '错题 $examErrors',
                onTap: examErrors > 0
                    ? () => context.push('/exam/errorbook')
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(
          '场景掌握 近14天',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 10),
        if (scenes.isEmpty)
          Text(
            '近14天还没有场景记录',
            style: TextStyle(fontSize: 12, color: muted),
          )
        else
          for (final SceneMasteryRow row in scenes) ...<Widget>[
            _SceneRow(
              row: row,
              course: _courseById(courses, row.courseId),
              onTap: row.courseId == null || row.unitId == null
                  ? null
                  : () => context.push(
                        '/daily-path/unit?courseId=${Uri.encodeComponent(row.courseId!)}&unitId=${Uri.encodeComponent(row.unitId!)}&mode=review',
                      ),
            ),
            const SizedBox(height: 12),
          ],
        const SizedBox(height: 8),
        InkWell(
          onTap: () => context.push('/library'),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '近期看过',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: accent),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (recent.isEmpty && continueDoc == null)
          Text('暂无近期内容', style: TextStyle(fontSize: 12, color: muted))
        else
          SizedBox(
            height: 78,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: <Widget>[
                if (continueDoc != null)
                  _Thumb(
                    onTap: () => context.push(
                      '/reading/${Uri.encodeComponent(continueDoc.id)}',
                    ),
                    child: ColoredBox(
                      color: AppDesignTokens.softGray,
                      child: Icon(Icons.menu_book_rounded, color: accent),
                    ),
                  ),
                for (final LibraryCourseData course in recent.take(6))
                  _Thumb(
                    onTap: () => context.push(
                      Uri(
                        path: '/library',
                        queryParameters: <String, String>{
                          'courseId': course.id,
                        },
                      ).toString(),
                    ),
                    child: EnsuringCoursePoster(
                      course: course,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
              ],
            ),
          ),
        if (preview.isNotEmpty) ...<Widget>[
          const SizedBox(height: 22),
          Text(
            dueTotal > 0 ? '即将复习' : canPractice ? '最近学过' : '待学习',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < preview.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${i + 1}. ${preview[i]}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
        ],
        const SizedBox(height: 18),
        Text(
          '坚持的痕迹',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 12),
        _WeekTrace(days: review.days, now: now, accent: accent),
        if (trialDays != null) ...<Widget>[
          const SizedBox(height: 22),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: LearningPalette.panel,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: LearningPalette.line),
              ),
              child: Text(
                'Pro 试用剩余 $trialDays 天',
                style: TextStyle(
                  color: muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  static LibraryCourseData? _courseById(
    List<LibraryCourseData> courses,
    String? id,
  ) {
    if (id == null || id.isEmpty) return null;
    for (final LibraryCourseData course in courses) {
      if (course.id == id) return course;
    }
    return null;
  }

  static List<String> _previewTitles(
    Iterable<ReviewRecord> records,
    List<ReviewSource> sources,
  ) {
    final Map<String, ReviewSource> byKey = <String, ReviewSource>{
      for (final ReviewSource source in sources) source.key: source,
    };
    final List<String> out = <String>[];
    for (final ReviewRecord record in records) {
      final ReviewSource? source = byKey[record.key];
      if (source == null) continue;
      final String title = source.question.trim();
      if (title.isEmpty) continue;
      out.add(title);
      if (out.length >= 3) break;
    }
    return out;
  }

  static String _formatNextDue(DateTime due, DateTime now) {
    final DateTime local = due.toLocal();
    final String hm =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    if (reviewDayKey(due) == reviewDayKey(now)) return '今天 $hm';
    return '${local.month}月${local.day}日 $hm';
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: LearningPalette.line),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: LearningPalette.ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({required this.row, required this.course, this.onTap});

  final SceneMasteryRow row;
  final LibraryCourseData? course;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = LearningPalette.accent;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 72,
              height: 48,
              child: course == null
                  ? ColoredBox(
                      color: LearningPalette.soft,
                      child: Icon(Icons.movie_outlined, color: accent, size: 20),
                    )
                  : EnsuringCoursePoster(
                      course: course!,
                      borderRadius: BorderRadius.circular(8),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  row.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: LearningPalette.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: row.ratio.clamp(0, 1),
                    minHeight: 6,
                    color: accent,
                    backgroundColor: AppDesignTokens.softGray,
                  ),
                ),
              ],
            ),
          ),
          if (row.needsReview) ...<Widget>[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '待复习',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(width: 120, height: 78, child: child),
        ),
      ),
    );
  }
}

class _WeekTrace extends StatelessWidget {
  const _WeekTrace({
    required this.days,
    required this.now,
    required this.accent,
  });

  final Map<String, ReviewDay> days;
  final DateTime now;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        for (int day = 0; day < 7; day++)
          Builder(
            builder: (BuildContext context) {
              final DateTime date = DateTime(
                now.year,
                now.month,
                now.day - now.weekday + 1 + day,
              );
              final bool studied =
                  (days[reviewDayKey(date)]?.reviews ?? 0) > 0;
              return Column(
                children: <Widget>[
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: studied ? accent : Colors.transparent,
                      border: Border.all(
                        color: studied ? accent : LearningPalette.line,
                        width: 2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    const <String>[
                      'Mon',
                      'Tue',
                      'Wed',
                      'Thu',
                      'Fri',
                      'Sat',
                      'Sun',
                    ][day],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: LearningPalette.muted,
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

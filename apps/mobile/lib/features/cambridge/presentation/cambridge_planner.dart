part of 'cambridge_papers_screen.dart';

GuidedPlanStore _planStore(
  SharedPreferences prefs,
  CambridgeLevel level,
  String account,
) => GuidedPlanStore(prefs, account: account, track: level.familyId);

Future<({List<ExamSet> sets, bool offline})> _loadPapers(
  SharedPreferences prefs,
  CambridgeLevel level,
  String base,
) async {
  final String id = level.familyId;
  final String key = 'cambridge.papers.index.$id';
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );
  try {
    final Response<String> res = await dio.get<String>(
      '$base$id.json',
      options: Options(responseType: ResponseType.plain),
    );
    final List<ExamSet> sets = parseExams(res.data!, level);
    await prefs.setString(key, res.data!);
    return (sets: sets, offline: false);
  } catch (_) {
    return (sets: parseExams(prefs.getString(key) ?? '', level), offline: true);
  } finally {
    dio.close(force: true);
  }
}

class CambridgePlannerEntry extends ConsumerWidget {
  const CambridgePlannerEntry({required this.level, super.key});
  final CambridgeLevel level;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ExamProfile profile = ref.watch(examProfileProvider);
    final AcquireApiClient api = ref.read(acquireApiClientProvider);
    final String base = api.absoluteReadingMediaUrl(
      '/api/content/media/oss/exam/cambridge/papers/v1/',
    );
    final String wordBase = api.absoluteReadingMediaUrl(
      '/api/content/media/oss/exam/cambridge/v1',
    );
    return StudyPlannerEntry(
      track: level.familyId,
      label: level.code,
      goals: const <String>['通过', '卓越'],
      date: profile.familyId == level.familyId ? profile.targetDateIso : null,
      goal: profile.familyId == level.familyId ? profile.targetScore : null,
      menu: (SharedPreferences prefs) async {
        final List<StudyUnit> units = <StudyUnit>[];
        final List<List<String>> tips = lessonsFor(level.id);
        bool offline = false;
        String note = '保留最后两套考前卷。专项练习不改动模考分数。';
        try {
          final ({bool offline, List<ExamSet> sets}) papers = await _loadPapers(
            prefs,
            level,
            base,
          );
          offline = papers.offline;
          if (papers.offline) note = '使用缓存目录，原卷图片与音频需要联网。可选择短练习。';
          for (final PlanPart part in trainingParts(papers.sets)) {
            final PracticePaper paper = part.paper;
            final PaperResult? result = PaperResult.read(
              prefs.getString(paper.storageKey),
              paper,
            );
            if (result != null && !result.done) continue;
            units.add(
              StudyUnit(
                part.id,
                part.topic,
                '${part.section.title} · ${part.setName}',
                '${part.section.tip}\n${tips[part.index][part.part]}',
                (BuildContext context, GuidedPlanStore store) async {
                  PartScore? result;
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _Attempt(
                        paper: paper,
                        base: base,
                        prefs: prefs,
                        store: store,
                        drill: part.part,
                        onChecked: (PartScore s) => result = s,
                      ),
                    ),
                  );
                  return result;
                },
              ),
            );
          }
        } catch (_) {
          note = '原卷暂不可用，先做本地短练习。联网后重新进入可加载题库。';
        }
        final List<StudyUnit> local = <StudyUnit>[
          for (final (int i, MockPaper mock) in mockPapers[level.id]!.indexed)
            StudyUnit(
              'quick.$i',
              'quick.$i',
              mock.lesson.split(' · ').first,
              mock.lesson,
              (BuildContext context, _) => Navigator.push<PartScore>(
                context,
                MaterialPageRoute(builder: (_) => CambridgeShortLesson(mock)),
              ),
            ),
        ];
        if (units.isEmpty || offline) {
          units.insertAll(0, local);
        } else {
          units.addAll(local);
        }
        final List<CourseStep> steps = firstUnit(level.id);
        Future<PartScore?> course(
          BuildContext context,
          GuidedPlanStore store,
        ) async {
          final VideoSeriesCache series = VideoSeriesCache(store.key);
          await Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
              builder: (_) => CambridgeUnitScreen(
                level: level.id,
                store: store,
                openVideo:
                    (
                      BuildContext ctx,
                      CourseStep s,
                      ValueChanged<List<int>> missed,
                    ) => Navigator.push<PartScore>(
                      ctx,
                      MaterialPageRoute<PartScore>(
                        builder: (_) => _VideoLesson(
                          s,
                          '${store.key}.video.${s.id}',
                          missed,
                          series,
                        ),
                      ),
                    ),
              ),
            ),
          );
          return null;
        }

        return StudyMenu(
          units,
          StudyUnit('spelling', 'words', '分级词卡与拼写', '', (
            BuildContext context,
            GuidedPlanStore store,
          ) async {
            final GuidedPlan plan = store.read();
            final Set<String> seen = <String>{...plan.words};
            final Map<String, bool> answers = <String, bool>{};
            final int remaining = plan.wordGoal - seen.length;
            if (remaining <= 0) return null;
            await Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => CambridgeWordsScreen(
                  level: level.familyId,
                  base: wordBase,
                  limit: remaining,
                  progressKey: '${store.key}.due',
                  excluded: seen,
                  onSpelling: (String word, bool correct) {
                    if (plan.day != planDay(DateTime.now()) ||
                        plan.words.length >= plan.wordGoal) {
                      return;
                    }
                    if (plan.words.contains(word)) return;
                    answers.putIfAbsent(word, () => correct);
                    plan.words.add(word);
                    final PartScore? prev = plan.taskResults['words'];
                    if (prev == null || prev.tried < plan.words.length) {
                      final PartScore score = PartScore(
                        (prev?.right ?? 0) + (correct ? 1 : 0),
                        plan.words.length,
                        plan.wordGoal,
                      );
                      plan.taskResults['words'] = score;
                      plan.record('spelling', score);
                      if (score.tried == score.total) {
                        plan.completed.add('words');
                      }
                    }
                    unawaited(store.save(plan));
                  },
                ),
              ),
            );
            if (answers.isEmpty) return null;
            return plan.taskResults['words'];
          }),
          extraActivities: CambridgeReadingEntry(level: level),
          course: <StudyUnit>[
            for (final CourseStep s in steps)
              StudyUnit(
                s.id,
                s.id,
                s.title,
                s.tip,
                course,
                isDue: (GuidedPlanStore store) => UnitProgress.read(
                  store.prefs.getString(UnitProgress.key(store.key, s.id)),
                ).isDue(DateTime.now()),
              ),
          ],
          note: note,
        );
      },
    );
  }
}

class CambridgeReadingEntry extends ConsumerStatefulWidget {
  const CambridgeReadingEntry({super.key, required this.level});
  final CambridgeLevel level;
  @override
  ConsumerState<CambridgeReadingEntry> createState() => _ReadingCardState();
}

class _ReadingCardState extends ConsumerState<CambridgeReadingEntry> {
  final Future<SharedPreferences> prefs = SharedPreferences.getInstance();
  @override
  Widget build(BuildContext context) {
    final String account = ref.watch(studyAccountProvider);
    final CambridgeLevel level = widget.level;
    return FutureBuilder<SharedPreferences>(
      future: prefs,
      builder:
          (BuildContext context, AsyncSnapshot<SharedPreferences> snapshot) {
            final SharedPreferences? local = snapshot.data;
            if (local == null) return const SizedBox.shrink();
            final String scope = _planStore(local, level, account).key;
            final String media = ref
                .read(acquireApiClientProvider)
                .absoluteReadingMediaUrl(
                  '/api/content/media/oss/exam/cambridge/skills/v1/',
                );
            return ReadingEntry(
              ReadingStore(local, scope, level.id),
              (String prompt) async {
                if (!mounted || ref.read(studyAccountProvider) != account) {
                  throw StateError('请重新进入本级阅读');
                }
                final Map<String, dynamic> response = await LearnLoopClient(
                  apiBaseUrl: ref
                      .read(learningSettingsProvider)
                      .resolvedCloudApiBaseUrl,
                  authToken: ref.read(authSessionProvider).accessToken,
                ).askTutor(message: prompt, withTts: false);
                return '${response["reply"] ?? ""}';
              },
              mediaBase: media,
              key: ValueKey<String>(scope),
            );
          },
    );
  }
}

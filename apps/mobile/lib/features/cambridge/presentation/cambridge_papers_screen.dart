import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../daily_path/data/guided_plan_store.dart';
import '../../daily_path/domain/guided_plan.dart';
import '../../daily_path/presentation/guided_study_screen.dart';
import '../../daily_path/presentation/study_planner_entry.dart';
import '../../exam/domain/exam_profile.dart';
import '../../exam/presentation/exam_profile_provider.dart';
import '../../import_course/data/netdisk_local_download.dart';
import '../../import_course/presentation/netdisk_import_sheet.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../library/presentation/library_catalog_provider.dart';
import '../../library/presentation/library_mock_data.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../sync/data/acquire_api_client.dart';
import '../domain/cambridge_catalog.dart';
import '../domain/cambridge_lessons.dart';
import '../domain/cambridge_mock.dart';
import '../domain/cambridge_paper.dart';
import '../domain/cambridge_plan.dart';
import '../domain/cambridge_session.dart';
import '../domain/cambridge_unit.dart';
import '../domain/cambridge_video_lesson.dart';
import '../domain/reading_store.dart';
import '../domain/unit_progress.dart';
import '../domain/video_session.dart';

import 'cambridge_short_lesson.dart';
import 'cambridge_unit_screen.dart';
import 'cambridge_words_screen.dart';
import 'reading_path.dart';

part 'cambridge_planner.dart';
part 'cambridge_video.dart';
part 'cambridge_attempt.dart';
part 'cambridge_full_exam.dart';
part 'cambridge_feedback.dart';

class CambridgePapersScreen extends ConsumerStatefulWidget {
  const CambridgePapersScreen(this.level, {super.key});
  final CambridgeLevel level;
  @override
  ConsumerState<CambridgePapersScreen> createState() => _PapersState();
}

class _PapersState extends ConsumerState<CambridgePapersScreen> {
  late final base = ref
      .read(acquireApiClientProvider)
      .absoluteReadingMediaUrl(
        '/api/content/media/oss/exam/cambridge/papers/v1/',
      );
  late final SharedPreferences prefs;
  List<ExamSet> sets = [];
  bool busy = true, offline = false;
  String get id => widget.level.id.name;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      prefs = await SharedPreferences.getInstance();
      final loaded = await _loadPapers(prefs, widget.level, base);
      sets = loaded.sets;
      offline = loaded.offline;
    } catch (_) {
      offline = true;
    }
    if (mounted) setState(() => busy = false);
  }

  PaperResult? result(PracticePaper paper) =>
      PaperResult.read(prefs.getString(paper.storageKey), paper);
  Future<void> open(
    PracticePaper paper, {
    int? drill,
    bool restart = false,
  }) async {
    final prior = result(paper);
    if (drill == null && (prior == null || restart)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${paper.title} · ${paper.minutes} 分钟'),
          content: Text(
            '开始后退出仍计时，答案自动保存在本机。请确保网络可用。${restart ? "重新开始会替换本卷记录。" : ""}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('开始计时'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final store = _planStore(
      prefs,
      widget.level,
      ref.read(studyAccountProvider),
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _Attempt(
          paper: paper,
          base: base,
          prefs: prefs,
          store: store,
          previous: restart || drill != null ? null : prior,
          drill: drill,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void refreshMocks() {
    if (mounted) setState(() {});
  }

  Widget report() {
    int correct = 0, total = 0, submitted = 0, blank = 0, completed = 0;
    final weak = <(PracticePaper, int, int)>[];
    PracticePaper? next;
    for (final set in sets) {
      var finished = true;
      for (final p in set.papers) {
        final r = result(p);
        if (r == null || !r.done) {
          finished = false;
          next ??= p;
          continue;
        }
        submitted++;
        final errors = p.errors(r.answers);
        total += p.objectiveCount;
        correct += p.objectiveCount - errors.length;
        if (r.answers.any((a) => a.trim().isEmpty)) {
          finished = false;
          blank++;
        }
        for (final (i, s) in p.sections.indexed) {
          final count = errors
              .where((q) => q >= s.start && q < s.start + s.keys.length)
              .length;
          if (count > 0) weak.add((p, i, count));
        }
      }
      if (finished) completed++;
    }
    weak.sort((a, b) => b.$3.compareTo(a.$3));
    final pending = next;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '分卷练习 · 完整作答 $completed / ${sets.length} 套',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text('已交 $submitted 份分卷 · 客观题 $correct / $total · $blank 份有空题'),
            Text(
              total == 0
                  ? '用第一套摸底，按题型补弱。留最后两套做考前计时检验。'
                  : weak.isEmpty
                  ? '继续检验写作和口语的完整性、连贯性和表达准确度。'
                  : '先复盘失分最多的部分，再换一套未做过的试卷。',
            ),
            if (weak.isNotEmpty)
              ExpansionTile(
                title: Text('错题重练 · ${weak.length} 个专项'),
                subtitle: Text(
                  '优先练 ${weak.first.$1.sections[weak.first.$2].title}',
                ),
                children: [
                  for (final (paper, part, count) in weak)
                    ListTile(
                      title: Text(paper.sections[part].title),
                      subtitle: Text(
                        '${sets.firstWhere((s) => s.papers.contains(paper)).name} · 错 $count / ${paper.sections[part].keys.length}',
                      ),
                      trailing: const Icon(Icons.replay),
                      onTap: () => open(paper, drill: part),
                    ),
                ],
              ),
            if (pending != null)
              FilledButton(
                onPressed: () => open(pending),
                child: Text(
                  '下一步 · ${sets.firstWhere((s) => s.papers.contains(pending)).name} · ${pending.title}',
                ),
              ),
            const Text('按题计数，不换算官方成绩。主观题另看反馈。'),
          ],
        ),
      ),
    );
  }

  Widget setCard(ExamSet set, int index) {
    return Card(
      child: ExpansionTile(
        key: PageStorageKey(set.name),
        initiallyExpanded: index == 0,
        title: Text(set.name),
        subtitle: Text(
          '${index == 0
              ? "摸底"
              : index >= sets.length - 2
              ? "考前检验"
              : "分项巩固"} · ${set.papers.fold<int>(0, (v, p) => v + p.objectiveCount)} 道客观题',
        ),
        children: [
          mockButton(set),
          for (final p in set.papers)
            Builder(
              builder: (context) {
                final r = result(p);
                final done = r?.done ?? false;
                return ListTile(
                  title: Text(p.title),
                  subtitle: Text(
                    done
                        ? '复盘 · ${p.objectiveCount > 0 ? "答对 ${p.objectiveCount - p.errors(r!.answers).length}/${p.objectiveCount}" : "已提交"} · 未答 ${r!.answers.where((a) => a.trim().isEmpty).length}'
                        : '${p.minutes} 分钟 · ${r == null ? "开始" : "继续 / 到时交卷"}',
                  ),
                  trailing: done
                      ? IconButton(
                          tooltip: '重考',
                          onPressed: () => open(p, restart: true),
                          icon: const Icon(Icons.restart_alt),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: () => open(p),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget lessons() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('专项不限时，不改变模考成绩。先读例子，再选一套练习。听力整段录音可拖动定位。'),
        for (final (i, p) in sets.first.papers.indexed) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(p.title, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final (j, s) in p.sections.indexed)
            Card(
              child: ExpansionTile(
                title: Text(s.title),
                subtitle: Text(s.tip),
                childrenPadding: const EdgeInsets.all(12),
                children: [
                  Text(lessonsFor(widget.level.id)[i][j]),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (n, set) in sets.indexed)
                        ActionChip(
                          label: Text('第 ${n + 1} 套'),
                          onPressed: () => open(set.papers[i], drill: j),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text('${widget.level.code} · 备考中心'),
        bottom: const TabBar(
          tabs: [
            Tab(text: '套卷与报告'),
            Tab(text: '题型课与专项'),
          ],
        ),
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : sets.isEmpty
          ? Center(
              child: FilledButton(
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => CambridgePapersScreen(widget.level),
                  ),
                ),
                child: const Text('试卷暂不可用，点击重试'),
              ),
            )
          : TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (offline) const Text('使用本机目录，试卷图片和录音仍需联网。'),
                    trainingCard(ref.watch(studyAccountProvider)),
                    report(),
                    CambridgePlannerEntry(level: widget.level),
                    for (final (i, set) in sets.indexed) setCard(set, i),
                    const Text(
                      '来源为 Cambridge English 历年样卷与校园版资料，含改编口语练习。部分旧卷题型和时长与现行考试有差异。计时覆盖配套录音。',
                    ),
                  ],
                ),
                lessons(),
              ],
            ),
    ),
  );
}

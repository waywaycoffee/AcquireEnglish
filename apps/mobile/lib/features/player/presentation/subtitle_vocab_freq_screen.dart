import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../reading/data/reading_gloss.dart';
import '../../words/data/offline_word_dictionary.dart';
import '../../words/presentation/learner_level_provider.dart';
import '../domain/subtitle_vocab_freq.dart';
import 'player_mock_state.dart';
import 'subtitle_vocab_loader.dart';
import 'widgets/study_shell_tokens.dart';

/// Router payload for [SubtitleVocabFreqScreen.route].
class SubtitleVocabFreqArgs {
  const SubtitleVocabFreqArgs({
    this.title = '',
    this.lines = const <PlayerSubtitleLine>[],
  });

  final String title;
  final List<PlayerSubtitleLine> lines;
}

/// Frame 05 — 字幕词汇：词频 · 考级 · 按水平置顶生词.
class SubtitleVocabFreqScreen extends ConsumerStatefulWidget {
  const SubtitleVocabFreqScreen({
    super.key,
    this.title = '',
    this.lines = const <PlayerSubtitleLine>[],
  });

  static const String route = '/subtitle-vocab';

  final String title;
  final List<PlayerSubtitleLine> lines;

  @override
  ConsumerState<SubtitleVocabFreqScreen> createState() =>
      _SubtitleVocabFreqScreenState();
}

class _SubtitleVocabFreqScreenState
    extends ConsumerState<SubtitleVocabFreqScreen> {
  static const Color _exportGreen = Color(0xFF2E9B4F);

  SubtitleVocabFilter _filter = SubtitleVocabFilter.all;
  List<SubtitleVocabEntry>? _entries;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final ReadingFrequencyLexicon lexicon = await ref.read(
      readingFrequencyLexiconProvider.future,
    );
    if (!mounted) return;
    final int threshold = ref.read(adaptiveReadingFreqThresholdProvider);
    final List<SubtitleVocabEntry> entries = await buildSubtitleVocabAsync(
      lexicon: lexicon,
      dictionary: ref.read(offlineWordDictionaryProvider),
      threshold: threshold,
      englishLines: widget.lines.map((PlayerSubtitleLine l) => l.english),
    );
    if (!mounted) return;
    setState(() => _entries = entries);
  }

  Future<void> _export(List<SubtitleVocabEntry> shown) async {
    if (_exporting || shown.isEmpty) return;
    setState(() => _exporting = true);
    try {
      final String csv = exportSubtitleVocabCsv(shown, title: widget.title);
      final Directory dir = await getTemporaryDirectory();
      final File file = File(
        '${dir.path}/ae_subtitle_vocab_${DateTime.now().millisecondsSinceEpoch}.csv',
      );
      await file.writeAsString(csv, flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'text/csv')],
          text: '爱快英语 · 字幕词汇${widget.title.isEmpty ? '' : ' · ${widget.title}'}',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导出失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _showDetail(SubtitleVocabEntry e) async {
    final StudyShellColors colors = StudyShellColors.of(context);
    final OfflineWordDefinition? def = ref
        .read(offlineWordDictionaryProvider)
        .lookupSync(e.word);
    final List<int> hits = <int>[
      for (int i = 0; i < widget.lines.length; i++)
        if (countSubtitleWords(<String>[widget.lines[i].english]).containsKey(e.word)) i,
    ];
    final int? selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.card,
      showDragHandle: true,
      builder: (BuildContext ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                e.word,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if ((def?.phonetic ?? '').isNotEmpty)
                Text(
                  '/${def!.phonetic}/',
                  style: TextStyle(color: colors.textSecondary),
                ),
              const SizedBox(height: 8),
              Text(
                '出现 ${e.count} 次'
                '${e.rank == null ? '' : ' · 词频第 ${e.rank} 位'}'
                '${e.examTag.isEmpty ? '' : ' · ${e.examTag}（估）'}',
                style: TextStyle(
                  color: colors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                (def?.translation ?? e.gloss).replaceAll(r'\n', '\n'),
                style: TextStyle(
                  color: colors.textPrimary,
                  height: 1.4,
                ),
              ),
              if (hits.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text('本集原句 · ${hits.length} 句'),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: hits.length,
                    itemBuilder: (_, int index) {
                      final int hit = hits[index];
                      final PlayerSubtitleLine line = widget.lines[hit];
                      return ListTile(
                        leading: Text(line.startTime),
                        title: Text(line.english),
                        onTap: () => Navigator.pop(ctx, hit),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
          ),
        ),
      ),
    );
    if (mounted && selected != null) Navigator.pop(context, selected);
  }

  @override
  Widget build(BuildContext context) {
    final StudyShellColors colors = StudyShellColors.of(context);
    final List<SubtitleVocabEntry>? all = _entries;
    final List<SubtitleVocabEntry> shown = all == null
        ? const <SubtitleVocabEntry>[]
        : filterSubtitleVocab(all, _filter);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: <Widget>[
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '字幕词汇',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '词频 · 考级 · 按水平置顶生词',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: <Widget>[
                  for (final SubtitleVocabFilter f
                      in SubtitleVocabFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey<String>('vocab-chip-${f.name}'),
                        label: Text(f.label),
                        selected: _filter == f,
                        showCheckmark: false,
                        selectedColor: colors.accent,
                        backgroundColor: colors.chipIdle,
                        side: BorderSide(
                          color: _filter == f ? colors.accent : colors.border,
                        ),
                        labelStyle: TextStyle(
                          color: _filter == f
                              ? colors.accentOn
                              : colors.textSecondary,
                          fontWeight: FontWeight.w800,
                        ),
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                all == null ? '统计中…' : '${shown.length} 个单词',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Divider(height: 1, color: colors.border),
            Expanded(
              child: all == null
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                  ? Center(
                      child: Text(
                        widget.lines.isEmpty ? '当前没有字幕可统计' : '这一类暂无单词',
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: shown.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: colors.border),
                      itemBuilder: (BuildContext context, int i) =>
                          SubtitleVocabRow(
                            entry: shown[i],
                            colors: colors,
                            onTap: () => _showDetail(shown[i]),
                          ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                key: const ValueKey<String>('vocab-export'),
                style: FilledButton.styleFrom(
                  backgroundColor: _exportGreen,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: shown.isEmpty || _exporting
                    ? null
                    : () => _export(shown),
                child: Text(
                  _exporting ? '导出中…' : '导出词汇',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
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

/// One row: word · 出现 N 次 · exam tag, then gloss.
class SubtitleVocabRow extends StatelessWidget {
  const SubtitleVocabRow({
    required this.entry,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final SubtitleVocabEntry entry;
  final StudyShellColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  entry.word,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '出现${entry.count}次',
                  style: const TextStyle(
                    color: Color(0xFFFFA726),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (entry.isNew)
                  _Tag(label: '生词', color: colors.accent),
                if (entry.examTag.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 6),
                  _Tag(label: entry.examTag, color: colors.textSecondary),
                ],
              ],
            ),
            if (entry.gloss.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                entry.gloss,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.3,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Push frame 05 from anywhere with a [Navigator] (script book, player).
Future<void> openSubtitleVocabFreqScreen(
  BuildContext context, {
  String title = '',
  List<PlayerSubtitleLine> lines = const <PlayerSubtitleLine>[],
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => SubtitleVocabFreqScreen(title: title, lines: lines),
    ),
  );
}

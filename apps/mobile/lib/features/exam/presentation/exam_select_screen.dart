import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/exam_registry.dart';
import 'exam_profile_provider.dart';

/// Goal picker v2: track segment + list rows (no dense grade chip grids).
class ExamSelectScreen extends ConsumerStatefulWidget {
  const ExamSelectScreen({
    super.key,
    this.initialTrack,
    this.initialFamilyId,
  });

  final ExamTrack? initialTrack;
  final String? initialFamilyId;

  @override
  ConsumerState<ExamSelectScreen> createState() => _ExamSelectScreenState();
}

class _ExamSelectScreenState extends ConsumerState<ExamSelectScreen> {
  late ExamTrack _track = widget.initialTrack ?? ExamTrack.k12;
  late String? _familyId = widget.initialFamilyId;
  String? _ieltsBand;
  bool _gradeExpanded = false;

  static const List<ExamTrack> _primaryTracks = <ExamTrack>[
    ExamTrack.k12,
    ExamTrack.cet,
    ExamTrack.postgraduate,
  ];

  @override
  Widget build(BuildContext context) {
    final List<ExamFamily> families = examFamiliesForTrack(_track);

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        title: const Text('选择考试目标'),
        backgroundColor: AppDesignTokens.softWhite,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                _TrackSegment(
                  selected: _track,
                  tracks: _primaryTracks,
                  onSelect: (ExamTrack track) => setState(() {
                    _track = track;
                    _familyId = null;
                    _ieltsBand = null;
                    _gradeExpanded = false;
                  }),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      final ExamTrack? more = await showModalBottomSheet<ExamTrack>(
                        context: context,
                        backgroundColor: AppDesignTokens.appWhite,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(18),
                          ),
                        ),
                        builder: (BuildContext ctx) {
                          return SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                for (final ExamTrack t in ExamTrack.values)
                                  if (!_primaryTracks.contains(t))
                                    ListTile(
                                      title: Text(examTrackLabel(t)),
                                      onTap: () => Navigator.pop(ctx, t),
                                    ),
                              ],
                            ),
                          );
                        },
                      );
                      if (more != null) {
                        setState(() {
                          _track = more;
                          _familyId = null;
                          _ieltsBand = null;
                        });
                      }
                    },
                    child: Text(
                      '更多轨 · ${examTrackLabel(_track)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
                ),
                if (_track == ExamTrack.k12) ...<Widget>[
                  _FamilyRow(
                    title: '高考',
                    subtitle: '估分与真题专项',
                    selected: _familyId == 'gaokao',
                    onTap: () => setState(() => _familyId = 'gaokao'),
                  ),
                  const SizedBox(height: 10),
                  _FamilyRow(
                    title: '中考',
                    subtitle: '地区卷备考',
                    selected: _familyId == 'zhongkao',
                    onTap: () => setState(() => _familyId = 'zhongkao'),
                  ),
                  const SizedBox(height: 14),
                  _GradeGroup(
                    expanded: _gradeExpanded,
                    onToggle: () =>
                        setState(() => _gradeExpanded = !_gradeExpanded),
                    selectedId: _familyId,
                    onSelect: (String id) => setState(() => _familyId = id),
                  ),
                ] else ...<Widget>[
                  for (final ExamFamily f in families) ...<Widget>[
                    _FamilyRow(
                      title: f.label,
                      subtitle: f.targetHint.isEmpty ? '按考纲练习' : f.targetHint,
                      selected: _familyId == f.id,
                      onTap: () => setState(() => _familyId = f.id),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                if (_familyId == 'ielts_ac' || _familyId == 'ielts_gt') ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '目标分数',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppDesignTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final String band in kIeltsTargetBands)
                        ChoiceChip(
                          label: Text(band),
                          selected: _ieltsBand == band,
                          selectedColor: AppDesignTokens.selectedSurface,
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _ieltsBand == band
                                ? AppDesignTokens.brandGreen
                                : AppDesignTokens.textPrimary,
                          ),
                          onSelected: (_) => setState(() => _ieltsBand = band),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppDesignTokens.brandGreen,
                        foregroundColor: AppDesignTokens.onAccent,
                        disabledBackgroundColor: AppDesignTokens.softGray,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: _familyId == null
                          ? null
                          : () async {
                              await ref
                                  .read(examProfileProvider.notifier)
                                  .setFamily(
                                    _familyId!,
                                    targetScore: _ieltsBand,
                                  );
                              if (context.mounted) {
                                context.go('/exam');
                              }
                            },
                      child: const Text(
                        '保存目标',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await ref
                          .read(examProfileProvider.notifier)
                          .clearExamTarget();
                      if (context.mounted) {
                        context.go('/home');
                      }
                    },
                    child: Text(
                      '清除考试目标',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackSegment extends StatelessWidget {
  const _TrackSegment({
    required this.selected,
    required this.tracks,
    required this.onSelect,
  });

  final ExamTrack selected;
  final List<ExamTrack> tracks;
  final ValueChanged<ExamTrack> onSelect;

  String _shortLabel(ExamTrack track) => switch (track) {
        ExamTrack.k12 => '中高考',
        ExamTrack.cet => '四六级',
        ExamTrack.postgraduate => '考研',
        _ => examTrackLabel(track),
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          for (final ExamTrack track in tracks)
            Expanded(
              child: Material(
                color: selected == track
                    ? AppDesignTokens.brandGreen
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelect(track),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _shortLabel(track),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: selected == track
                            ? AppDesignTokens.onAccent
                            : AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FamilyRow extends StatelessWidget {
  const _FamilyRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.brandGreen.withValues(alpha: 0.55)
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: Row(
              children: <Widget>[
                if (selected)
                  Container(
                    width: 4,
                    height: 40,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.brandGreen,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  )
                else
                  const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppDesignTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: selected
                      ? AppDesignTokens.brandGreen
                      : AppDesignTokens.borderGray,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GradeGroup extends StatelessWidget {
  const _GradeGroup({
    required this.expanded,
    required this.onToggle,
    required this.selectedId,
    required this.onSelect,
  });

  final bool expanded;
  final VoidCallback onToggle;
  final String? selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final List<ExamFamily> senior = k12FamiliesSenior()
        .where((ExamFamily f) => f.id != 'gaokao')
        .toList(growable: false);
    final List<ExamFamily> junior = k12FamiliesJunior()
        .where((ExamFamily f) => f.id != 'zhongkao')
        .toList(growable: false);
    final List<ExamFamily> primary = k12FamiliesPrimary();

    return Container(
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        children: <Widget>[
          ListTile(
            title: Text(
              '年级备考',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppDesignTokens.textPrimary,
              ),
            ),
            trailing: Icon(
              expanded
                  ? Icons.expand_less_rounded
                  : Icons.chevron_right_rounded,
              color: AppDesignTokens.textSecondary,
            ),
            onTap: onToggle,
          ),
          if (expanded) ...<Widget>[
            for (final ExamFamily f in <ExamFamily>[
              ...senior,
              ...junior,
              ...primary,
            ])
              ListTile(
                dense: true,
                title: Text(
                  f.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selectedId == f.id
                        ? AppDesignTokens.brandGreen
                        : AppDesignTokens.textPrimary,
                  ),
                ),
                trailing: selectedId == f.id
                    ? Icon(
                        Icons.check_rounded,
                        color: AppDesignTokens.brandGreen,
                      )
                    : null,
                onTap: () => onSelect(f.id),
              ),
          ],
        ],
      ),
    );
  }
}

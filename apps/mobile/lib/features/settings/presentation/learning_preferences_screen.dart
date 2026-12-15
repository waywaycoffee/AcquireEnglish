import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../discovery/presentation/english_level_screen.dart';
import '../../onboarding/domain/learning_tracks.dart';
import '../../onboarding/domain/onboarding_profile.dart';
import '../../onboarding/presentation/onboarding_provider.dart';
import '../../player/presentation/widgets/study_shell_tokens.dart';
import '../../sync/data/acquire_api_client.dart';
import '../../sync/presentation/daily_feed_provider.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

class LearningPreferencesScreen extends ConsumerStatefulWidget {
  const LearningPreferencesScreen({super.key});

  @override
  ConsumerState<LearningPreferencesScreen> createState() =>
      _LearningPreferencesScreenState();
}

class _LearningPreferencesScreenState
    extends ConsumerState<LearningPreferencesScreen> {
  static const List<({String id, String label})> _allTags =
      <({String id, String label})>[
        (id: 'slow', label: '慢速英语'),
        (id: 'daily', label: '日常对话'),
        (id: 'news', label: '英语新闻'),
        (id: 'ted', label: 'TED 演讲'),
        (id: 'travel', label: '旅游'),
        (id: 'business', label: '商务英语'),
        (id: 'games', label: '游戏'),
        (id: 'food', label: '美食'),
        (id: 'digital', label: '数码'),
        (id: 'vlog', label: 'Vlog'),
        (id: 'tech', label: '科技'),
        (id: 'science', label: '科普'),
        (id: 'drama', label: '美剧'),
        (id: 'sports', label: '体育'),
      ];

  late AcquirePreferencesDto _draft;
  String? _focusId;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(learningPreferencesProvider);
    final OnboardingProfile profile = ref.read(onboardingProvider);
    _focusId = profile.focusId ?? focusIdFromTags(_draft.tags);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StudyShellTokens.background,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: StudyShellTokens.background,
        foregroundColor: StudyShellTokens.textPrimary,
        title: const Text('学习偏好'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          const Text(
            '每日学习路径（可多选）',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '勾选后生成今日路径：从头点到尾。复习走统一 FSRS（收藏优先，词书补新）；'
            '新学按 i+1 推荐。',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kLearningTracks.map((
              ({String id, String label, String hint}) track,
            ) {
              final Set<String> selected = selectedLearningTracks(_draft.tags);
              final bool on = selected.contains(track.id);
              return FilterChip(
                label: Text(track.label),
                selected: on,
                onSelected: (bool next) {
                  final Set<String> updated = Set<String>.from(selected);
                  if (next) {
                    updated.add(track.id);
                  } else {
                    updated.remove(track.id);
                  }
                  if (updated.isEmpty) {
                    // Keep at least one track.
                    updated.add(track.id);
                  }
                  setState(() {
                    _draft = _draft.copyWith(
                      tags: prefsTagsWithTracks(
                        keepTags: _draft.tags,
                        tracks: updated,
                      ),
                    );
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          const Text(
            '首页优先推荐',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '决定首页「今日优先」推哪一类；与上方每日路径可不同。',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kLearningFocuses.map((LearningFocus focus) {
              final bool selected = _focusId == focus.id;
              return ChoiceChip(
                label: Text(focus.label),
                selected: selected,
                onSelected: (_) => setState(() {
                  _focusId = focus.id;
                  _draft = _draft.copyWith(
                    tags: prefsTagsForProfile(
                      interestIds: _draft.tags
                          .where(
                            (String t) => kOnboardingInterests.any(
                              (OnboardingInterest i) => i.id == t,
                            ),
                          )
                          .toList(growable: false),
                      ageBandId: ref.read(onboardingProvider).ageBandId,
                      focusId: focus.id,
                      keepTags: _draft.tags,
                    ),
                  );
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          const Text(
            '级别',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: englishLevels.map((String level) {
              final bool selected = _draft.level == level;
              return ChoiceChip(
                label: Text(level),
                selected: selected,
                onSelected: (_) => setState(() {
                  _draft = _draft.copyWith(level: level);
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          const Text(
            '兴趣主题（用于每日 B站推荐）',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '用于首页每日推荐与社区找相似的人；点开视频后才会导入和下载。',
            style: TextStyle(
              color: StudyShellTokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: _allTags.map((({String id, String label}) tag) {
              final bool selected = _draft.tags.contains(tag.id);
              return FilterChip(
                label: Text(tag.label),
                selected: selected,
                onSelected: (bool value) {
                  final List<String> next = List<String>.from(_draft.tags);
                  if (value) {
                    next.add(tag.id);
                  } else {
                    next.remove(tag.id);
                  }
                  setState(() => _draft = _draft.copyWith(tags: next));
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          Text(
            '每日推荐 ${_draft.dailyQuota} 条',
            style: const TextStyle(
              color: StudyShellTokens.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          Slider(
            value: _draft.dailyQuota.toDouble(),
            min: 1,
            max: 10,
            divisions: 9,
            label: '${_draft.dailyQuota}',
            onChanged: (double value) {
              setState(
                () => _draft = _draft.copyWith(dailyQuota: value.round()),
              );
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              '推荐更新提醒',
              style: TextStyle(color: StudyShellTokens.textPrimary),
            ),
            value: _draft.notifyDailyFeed,
            onChanged: (bool value) {
              setState(() => _draft = _draft.copyWith(notifyDailyFeed: value));
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              final String? focusId = _focusId;
              if (focusId != null) {
                await ref
                    .read(onboardingProvider.notifier)
                    .update(
                      (OnboardingProfile p) => p.copyWith(focusId: focusId),
                    );
              }
              await ref.read(learningPreferencesProvider.notifier).save(_draft);
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('偏好已保存，每日推荐已刷新')));
                Navigator.of(context).pop();
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: StudyShellTokens.accent,
            ),
            child: const Text('保存并刷新每日推荐'),
          ),
        ],
      ),
    );
  }
}

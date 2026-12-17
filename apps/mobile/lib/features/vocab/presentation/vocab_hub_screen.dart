import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/vocab_goal_store.dart';
import 'vocab_graph_tab.dart';
import 'vocab_list_tab.dart';
import 'vocab_theme.dart';
import 'vocab_today_tab.dart';

export 'vocab_scene_helpers.dart';

/// 背单词：今日 / 图谱 / 列表. [embedded] 时挂在学学页签里，不再套一层壳.
class VocabHubScreen extends ConsumerStatefulWidget {
  const VocabHubScreen({
    super.key,
    this.initialTab = 0,
    this.initialListFilter,
    this.embedded = false,
  });

  final int initialTab;
  final VocabListFilter? initialListFilter;
  final bool embedded;

  @override
  ConsumerState<VocabHubScreen> createState() => _VocabHubScreenState();
}

class _VocabHubScreenState extends ConsumerState<VocabHubScreen> {
  late int _tab;
  VocabStudyMethod _method = VocabStudyMethod.sequential;
  VocabListFilter? _listFilter;
  /// Lazy-mount tabs — IndexedStack used to build the 图谱 for the whole
  /// active book (e.g. 高考核心 4k+) on first open and SIGKILL the process.
  final Set<int> _mountedTabs = <int>{0};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _listFilter = widget.initialListFilter;
    _mountedTabs.add(_tab);
    Future<void>.microtask(() async {
      final VocabGoalNotifier goals = ref.read(vocabGoalProvider.notifier);
      await goals.ensureGoalBookDownloaded();
      // Install companion 情景插画词书 for card art (OSS-backed media).
      await goals.ensureIllustratedAtlasBookDownloaded();
      if (mounted) setState(() {});
    });
  }

  void _selectTab(int i) {
    setState(() {
      _tab = i;
      _mountedTabs.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget? railBack = widget.embedded
        ? null
        : padSidebarRevealLeading(ref);
    final Widget body = Column(
      children: <Widget>[
        if (railBack != null)
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: railBack,
              ),
            ),
          ),
        Expanded(
          child: IndexedStack(
              index: _tab,
              children: <Widget>[
                _mountedTabs.contains(0)
                    ? VocabTodayTab(
                        selectedMethod: _method,
                        onSelectMethod: (VocabStudyMethod m) {
                          setState(() => _method = m);
                        },
                        onOpenGraph: () => _selectTab(1),
                        onOpenList: (String kind) {
                          setState(() {
                            _listFilter = switch (kind) {
                              'scene' => VocabListFilter.scenes,
                              'chunk' => VocabListFilter.chunks,
                              _ => VocabListFilter.roots,
                            };
                          });
                          _selectTab(2);
                        },
                      )
                    : const SizedBox.shrink(),
                // Keep graph mounted after first visit (SIGKILL history on
                // remount of large books), but pause galaxy when tab ≠ 图谱.
                _mountedTabs.contains(1)
                    ? TickerMode(
                        enabled: _tab == 1,
                        child: VocabGraphTab(visible: _tab == 1),
                      )
                    : const SizedBox.shrink(),
                _mountedTabs.contains(2)
                    ? VocabListTab(
                        key: ValueKey<VocabListFilter?>(_listFilter),
                        initialFilter: _listFilter,
                      )
                    : const SizedBox.shrink(),
              ],
            ),
          ),
          _VocabBottomTabs(
            index: _tab,
            onChanged: _selectTab,
          ),
        ],
      );
    if (widget.embedded) return body;
    return PadScaffold(
      currentDestination: AppNavDestination.words,
      showContinueLearning: false,
      backgroundColor: VocabTheme.bg,
      body: body,
    );
  }
}

class _VocabBottomTabs extends StatelessWidget {
  const _VocabBottomTabs({
    required this.index,
    required this.onChanged,
  });

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + bottom.clamp(0, 18)),
      decoration: BoxDecoration(
        color: VocabTheme.card,
        border: Border(top: BorderSide(color: VocabTheme.border)),
      ),
      child: Row(
        children: <Widget>[
          _TabItem(
            icon: Icons.calendar_today_rounded,
            label: '今日',
            selected: index == 0,
            onTap: () => onChanged(0),
          ),
          _TabItem(
            icon: Icons.hub_outlined,
            label: '图谱',
            selected: index == 1,
            onTap: () => onChanged(1),
          ),
          _TabItem(
            icon: Icons.view_list_rounded,
            label: '列表',
            selected: index == 2,
            onTap: () => onChanged(2),
          ),
        ],
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected ? VocabTheme.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  icon,
                  size: 22,
                  color: selected ? VocabTheme.accent : VocabTheme.textMuted,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? VocabTheme.accent : VocabTheme.textMuted,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

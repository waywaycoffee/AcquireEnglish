import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/season_api.dart';
import '../domain/season_models.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';

/// 赛季榜页面骨架：我的名次 + 三档范围 + 周榜/赛季榜切换。
///
/// 后端口径：名次 = 学习分 + min(游戏分, 300)；学习日上限 100、游戏日上限 30。
class SeasonScreen extends ConsumerStatefulWidget {
  const SeasonScreen({super.key});

  static const String route = '/season';

  @override
  ConsumerState<SeasonScreen> createState() => _SeasonScreenState();
}

class _SeasonScreenState extends ConsumerState<SeasonScreen> {
  static const List<({String key, String label})> _scopes = <({String key, String label})>[
    (key: 'global', label: '全服'),
    (key: 'friends', label: '好友'),
    (key: 'group', label: '小组'),
  ];

  String _scope = 'global';
  String _range = 'week';
  int? _groupId;

  Future<void> _refresh() async {
    ref.invalidate(seasonStatusProvider);
    ref.invalidate(seasonBoardProvider((scope: _scope, range: _range)));
    await ref.read(seasonStatusProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<SeasonStatus> status = ref.watch(seasonStatusProvider);
    final AsyncValue<SeasonBoard> board = ref.watch(
      seasonBoardProvider((scope: _scope, range: _range)),
    );

    return Scaffold(
      backgroundColor: AppDesignTokens.softWhite,
      appBar: AppBar(
        leading: secondaryBackLeading(context),
        backgroundColor: AppDesignTokens.softWhite,
        title: const Text('赛季榜', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: <Widget>[
            status.when(
              data: (SeasonStatus data) => _MyRankCard(status: data, range: _range),
              loading: () => const _SkeletonCard(height: 132),
              error: (Object error, StackTrace _) => _ErrorCard(
                text: '赛季数据没拉到：$error',
                onRetry: _refresh,
              ),
            ),
            const SizedBox(height: 16),
            _SegmentedRow(
              labels: _scopes.map((({String key, String label}) e) => e.label).toList(),
              selected: _scopes.indexWhere((({String key, String label}) e) => e.key == _scope),
              onSelect: (int index) {
                setState(() => _scope = _scopes[index].key);
              },
            ),
            const SizedBox(height: 10),
            _SegmentedRow(
              labels: const <String>['本周', '赛季'],
              selected: _range == 'week' ? 0 : 1,
              dense: true,
              onSelect: (int index) {
                setState(() => _range = index == 0 ? 'week' : 'season');
              },
            ),
            const SizedBox(height: 16),
            if (_scope == 'group' && _groupId == null)
              const _ErrorCard(text: '小组榜需要先绑定学习小组，绑定后这里显示组内排名。')
            else
              board.when(
                data: (SeasonBoard data) => _BoardBody(board: data, range: _range),
                loading: () => const _SkeletonCard(height: 320),
                error: (Object error, StackTrace _) => _ErrorCard(
                  text: '榜单没拉到：$error',
                  onRetry: _refresh,
                ),
              ),
            const SizedBox(height: 20),
            const _RulesNote(),
          ],
        ),
      ),
    );
  }
}

class _MyRankCard extends StatelessWidget {
  const _MyRankCard({required this.status, required this.range});

  final SeasonStatus status;
  final String range;

  @override
  Widget build(BuildContext context) {
    final SeasonScore score = range == 'week' ? status.week : status.seasonTotal;
    final String rankText = score.rank == null ? '未上榜' : '第 ${score.rank} 名';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                range == 'week' ? '本周我的名次' : '本赛季我的名次',
                style: TextStyle(
                  color: AppDesignTokens.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (score.suspect)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.softGray,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '数据待核验',
                    style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 11),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                rankText,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${score.total} 分',
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              _ScoreChip(label: '学习分', value: '${score.learnPoints}'),
              const SizedBox(width: 8),
              _ScoreChip(label: '游戏分', value: '${score.gamePoints}'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${status.meta.headline} · ${status.meta.seasonStart} ~ ${status.meta.seasonEnd}',
            style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ScoreChip extends StatelessWidget {
  const _ScoreChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppDesignTokens.softGray,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(
          color: AppDesignTokens.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _BoardBody extends StatelessWidget {
  const _BoardBody({required this.board, required this.range});

  final SeasonBoard board;
  final String range;

  @override
  Widget build(BuildContext context) {
    if (board.items.isEmpty) {
      return const _SkeletonCard(height: 120, label: '这个榜单还没有分数');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '共 ${board.totalPlayers} 人参与 · 我 ${board.meTotal} 分',
          style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppDesignTokens.appWhite,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Column(
            children: <Widget>[
              for (final LeaderRow row in board.items) _LeaderTile(row: row),
            ],
          ),
        ),
        if (board.nearby.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          Text(
            '我附近的人',
            style: TextStyle(
              color: AppDesignTokens.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: AppDesignTokens.appWhite,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppDesignTokens.borderGray),
            ),
            child: Column(
              children: <Widget>[
                for (final LeaderRow row in board.nearby) _LeaderTile(row: row, compact: true),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _LeaderTile extends StatelessWidget {
  const _LeaderTile({required this.row, this.compact = false});

  final LeaderRow row;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color accent = row.isMe ? AppDesignTokens.brandGreen : AppDesignTokens.textPrimary;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 8 : 12),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 30,
            child: Text(
              '${row.rank}',
              style: TextStyle(
                color: row.rank <= 3 ? AppDesignTokens.orange : AppDesignTokens.textSecondary,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
          CircleAvatar(
            radius: 14,
            backgroundColor: AppDesignTokens.softGray,
            child: Text(
              row.displayName.isEmpty ? '学' : row.displayName.characters.first,
              style: TextStyle(color: AppDesignTokens.textPrimary, fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              row.isMe ? '${row.displayName}（我）' : row.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontWeight: row.isMe ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          if (!compact)
            Text(
              '学${row.learnPoints} · 游${row.gamePoints}',
              style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 11),
            ),
          const SizedBox(width: 10),
          Text(
            '${row.total}',
            style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

class _SegmentedRow extends StatelessWidget {
  const _SegmentedRow({
    required this.labels,
    required this.selected,
    required this.onSelect,
    this.dense = false,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < labels.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () => onSelect(i),
              child: Container(
                height: dense ? 32 : 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == selected
                      ? AppDesignTokens.selectedSurface
                      : AppDesignTokens.softGray,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: i == selected ? AppDesignTokens.brandGreen : Colors.transparent,
                  ),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    color: AppDesignTokens.textPrimary,
                    fontSize: dense ? 12 : 14,
                    fontWeight: i == selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RulesNote extends StatelessWidget {
  const _RulesNote();

  @override
  Widget build(BuildContext context) {
    return Text(
      '计分规则：复习卡 +1（每日上限 60）、新语块 +3（上限 15 个）、语法关卡按星级 +8/+6/+4（每日 3 次）、'
      '连续学习 +5、精听每 15 分钟 +4。塔防首通 +8、三星 +4，宠物 T2/T3 +10/+20；游戏分每日 30、赛季封顶 300。'
      '名次以学习分为主，游戏分只做加成。',
      style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 12, height: 1.6),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.height, this.label});

  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: label == null
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label!, style: TextStyle(color: AppDesignTokens.textSecondary)),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.text, this.onRetry});

  final String text;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(text, style: TextStyle(color: AppDesignTokens.textSecondary, fontSize: 13)),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: () => onRetry!(),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }
}

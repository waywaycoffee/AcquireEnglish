import '../../shared/presentation/reward_presentations.dart';
import '../../shared/presentation/prize_burst.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../daily_review/domain/daily_review.dart';
import '../../daily_review/presentation/daily_review_provider.dart';
import '../domain/study_run.dart';
import '../domain/wg_rotating_games.dart';
import 'wg_rotating_game_screen.dart';

Future<void> offerStudyRun(
  BuildContext context,
  WidgetRef ref,
  String source,
  Iterable<String> ids,
) async {
  if (!StudyRuns.available || !context.mounted) return;
  try {
    final account = ref.read(studyAccountProvider);
    final store = StudyRuns(account);
    final keys = source == 'review'
        ? ref
              .read(reviewSourcesProvider)
              .where((s) => s.kind == ReviewKind.word && ids.contains(s.key))
              .map((s) => s.key)
        : ids;
    if (!await store.grant(source, keys, DateTime.now())) return;
    if (!context.mounted || account != ref.read(studyAccountProvider)) return;
    final words = runWords(
      ref.read(reviewSourcesProvider),
      ref.read(dailyReviewProvider).records,
      DateTime.now(),
    );
    final play = await ref.read(rewardPresentationsProvider).present<bool>(
      () async {
        if (!context.mounted ||
            account != ref.read(studyAccountProvider) ||
            ModalRoute.of(context)?.isCurrent != true)
          return false;
        return showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            icon: const Center(
              child: PrizeBurst(
                style: PrizeStyle.ticket,
                child: _ForestTicket(),
              ),
            ),
            title: const Text('获得 1 次酷跑森林挑战！'),
            content: Text(
              words.isEmpty
                  ? '机会已保存。今天先背几个单词，再去「玩玩」开跑。'
                  : '用今天学过的 ${words.length} 个单词闯词门。还有 ${store.remaining} 次机会，开跑时才扣除。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('稍后再玩'),
              ),
              if (words.isNotEmpty)
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('去跑酷'),
                ),
            ],
          ),
        );
      },
    );
    if (play == true &&
        context.mounted &&
        ref.read(studyAccountProvider) == account) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WgRotatingGameScreen(
            game: kWgRotatingGames.firstWhere((g) => g.id == 'kupao_forest'),
          ),
        ),
      );
    }
  } catch (_) {
    if (context.mounted)
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('跑酷奖励暂时不可用，学习记录已保留')));
  }
}

class _ForestTicket extends StatelessWidget {
  const _ForestTicket();
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xff075344), Color(0xff006658)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffffd978), width: 2),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Icon(Icons.directions_run_rounded, color: Colors.white, size: 36),
            Text(
              '酷跑森林',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '+1',
              style: TextStyle(
                color: Color(0xffffda76),
                fontSize: 26,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

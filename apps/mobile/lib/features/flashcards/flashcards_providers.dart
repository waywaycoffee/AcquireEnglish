import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../authentication/presentation/auth_session.dart';
import '../settings/presentation/settings_provider.dart';
import 'data/flashcards_client.dart';
import 'domain/flashcard_models.dart';

/// 闪卡客户端：跟随云端 API 地址与登录 token 重建。
final Provider<FlashcardsClient> flashcardsClientProvider =
    Provider<FlashcardsClient>((Ref ref) {
      final String base = ref.watch(
        learningSettingsProvider.select(
          (LearningSettingsState settings) => settings.resolvedCloudApiBaseUrl,
        ),
      );
      final String token = ref.watch(
        authSessionProvider.select(
          (AuthSessionState session) => session.accessToken,
        ),
      );
      final FlashcardsClient client = FlashcardsClient(
        apiBaseUrl: base,
        accessToken: token,
      );
      ref.onDispose(client.close);
      return client;
    });

class FlashcardPoolState {
  const FlashcardPoolState({
    this.words = const <PoolWord>[],
    this.loading = false,
    this.error = '',
  });

  final List<PoolWord> words;
  final bool loading;
  final String error;

  int get count => words.length;
}

/// 词袋：各模块「收进词袋」后统一刷新，背单词模块里抽卡。
class FlashcardPool extends Notifier<FlashcardPoolState> {
  @override
  FlashcardPoolState build() {
    // The study home can stay mounted while accounts change.
    if (!ref.watch(
      authSessionProvider.select(
        (AuthSessionState session) => session.isLoggedIn,
      ),
    )) {
      return const FlashcardPoolState();
    }
    final FlashcardsClient client = ref.watch(flashcardsClientProvider);
    Future<void>.microtask(() {
      if (ref.mounted && client == ref.read(flashcardsClientProvider)) {
        return refresh();
      }
    });
    return const FlashcardPoolState(loading: true);
  }

  Future<void> refresh() async {
    final FlashcardsClient client = ref.read(flashcardsClientProvider);
    state = FlashcardPoolState(words: state.words, loading: true);
    try {
      final List<PoolWord> words = await client.listPool();
      if (!ref.mounted || client != ref.read(flashcardsClientProvider)) return;
      state = FlashcardPoolState(words: words);
    } catch (error) {
      if (!ref.mounted || client != ref.read(flashcardsClientProvider)) return;
      state = FlashcardPoolState(
        words: state.words,
        error: flashcardErrorMessage(error),
      );
    }
  }

  /// 收藏；返回 true 表示已进池（含当天重复收藏）。
  Future<bool> collect({
    required String lemma,
    String pos = '',
    String ipa = '',
    String gloss = '',
    String module = 'vocab',
    String refId = '',
  }) async {
    final FlashcardsClient client = ref.read(flashcardsClientProvider);
    try {
      final PoolWord? word = await client.collect(
        lemma: lemma,
        pos: pos,
        ipa: ipa,
        gloss: gloss,
        module: module,
        refId: refId,
      );
      if (word == null) return false;
      await refresh();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> remove(int id) async {
    final FlashcardsClient client = ref.read(flashcardsClientProvider);
    state = FlashcardPoolState(
      words: <PoolWord>[
        for (final PoolWord w in state.words)
          if (w.id != id) w,
      ],
    );
    try {
      await client.removeFromPool(id);
    } catch (_) {
      await refresh();
    }
  }
}

final NotifierProvider<FlashcardPool, FlashcardPoolState>
flashcardPoolProvider = NotifierProvider<FlashcardPool, FlashcardPoolState>(
  FlashcardPool.new,
);

/// 额度：免费 3 张 / 包月 30 张。
final FutureProvider<FlashcardQuota> flashcardQuotaProvider =
    FutureProvider<FlashcardQuota>((Ref ref) async {
      final FlashcardsClient client = ref.watch(flashcardsClientProvider);
      return client.quota();
    });

/// 按 created_at 倒序的闪卡列表（分页的首页，够用先不做无限滚动）。
final FutureProvider<List<FlashcardCard>> flashcardLibraryProvider =
    FutureProvider<List<FlashcardCard>>((Ref ref) async {
      final FlashcardsClient client = ref.watch(flashcardsClientProvider);
      return client.listCards(limit: 30);
    });

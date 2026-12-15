import 'package:common_learn_english/features/membership/domain/content_access.dart';
import 'package:common_learn_english/features/membership/domain/free_trial_seeds.dart';
import 'package:common_learn_english/features/membership/presentation/premium_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('temporary access applies to video and reading without changing the catalog', () {
    expect(videoResourceIsFree(courseId: 'netdisk-my-show'), kFreeAccessMode);
    expect(videoResourceIsFree(courseId: 'bilibili-BV1fV4y1p7Ex', pageHint: 2), kFreeAccessMode);
    expect(readingResourceIsFree(docId: 'starter-first-morning', sourceType: 'import'), kFreeAccessMode);
    expect(readingResourceTier(docId: 'catalog-other'),
        kFreeAccessMode ? ResourceAccessTier.free : ResourceAccessTier.member);
    expect(videoResourceIsFree(courseId: 'american_ipa_20'), isTrue);
    expect(readingResourceIsFree(docId: 'starter-library-corner'), isTrue);
  });

  test('seed video page 1 is free and another page is member', () {
    expect(
      videoOnFreeList(
        courseId: 'bilibili-BV1fV4y1p7Ex',
        episodeId: 'bilibili-BV1fV4y1p7Ex-01',
        urls: const <String>[
          'https://www.bilibili.com/video/BV1fV4y1p7Ex?p=1',
        ],
        pageHint: 1,
      ),
      isTrue,
    );
    expect(
      videoOnFreeList(
        courseId: 'bilibili-BV1fV4y1p7Ex',
        episodeId: 'bilibili-BV1fV4y1p7Ex-02',
        urls: const <String>[
          'https://www.bilibili.com/video/BV1fV4y1p7Ex?p=2',
        ],
        pageHint: 2,
      ),
      isFalse,
    );
    expect(isFreeTrialBilibiliBvid('BV1phynYEEBx', page: 1), isTrue);
    expect(isFreeTrialBilibiliBvid('BV1phynYEEBx', page: 3), isFalse);
  });

  test('imports do not bypass the free reading list', () {
    expect(
      readingOnFreeList(
        docId: 'starter-first-morning',
        sourceType: 'import',
      ),
      isFalse,
    );
    expect(
      readingOnFreeList(docId: 'starter-library-corner'),
      isTrue,
    );
    expect(
      readingOnFreeList(docId: 'catalog-other'),
      isFalse,
    );
  });

  test('foundation courses stay free and random videos do not', () {
    expect(videoOnFreeList(courseId: 'american_ipa_20'), isTrue);
    expect(videoOnFreeList(courseId: 'phonics_nessy-03'), isTrue);
    expect(videoOnFreeList(courseId: 'netdisk-my-show'), isFalse);
  });

  test('gate copy names 高级会员 and not a module year card', () {
    expect(premiumGateMessage(PremiumGateKind.video), contains('高级会员'));
    expect(premiumGateMessage(PremiumGateKind.video), isNot(contains('年卡')));
    expect(
      premiumGateMessage(PremiumGateKind.readingAudio),
      contains('没有声音'),
    );
    expect(premiumGateMessage(PremiumGateKind.videoFeature), contains('LS100'));
    expect(
      premiumGateMessage(PremiumGateKind.sceneMemory),
      contains('情景记忆'),
    );
  });
}

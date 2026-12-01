import 'package:common_learn_english/features/words/presentation/widgets/atlas/atlas_media_index.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('resolveAtlasImageUrl falls back to ECS public art without books', () {
    final String url = resolveAtlasImageUrl(lemma: 'apple');
    expect(
      url,
      'https://acquireenglish.curlhairai.com/media/misc/word_atlas/img/apple.webp',
    );
  });

  test('atlasIllustrationCandidates always includes ECS lemma art', () {
    final List<String> urls = atlasIllustrationCandidates(
      lemma: 'library',
      fallback: 'https://example.com/broken.webp',
    );
    expect(urls, isNotEmpty);
    expect(
      urls.any(
        (String u) =>
            u.contains('/media/misc/word_atlas/img/library.webp'),
      ),
      isTrue,
    );
  });

  test('atlasPublicImageUrlForLemma normalizes apostrophe lemmas', () {
    expect(
      atlasPublicImageUrlForLemma("don't"),
      'https://acquireenglish.curlhairai.com/media/misc/word_atlas/img/dont.webp',
    );
  });
}

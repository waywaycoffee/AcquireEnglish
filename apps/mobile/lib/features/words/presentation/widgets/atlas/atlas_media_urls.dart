/// Candidate URLs for Word Atlas illustrations / audio.
///
/// Syllabus JSON may still point at the upstream CDN (`0xlei.tech`). Some
/// networks block or throttle it, so we always offer the GitHub raw mirror and
/// our own `/media/misc/word_atlas/...` host when the path matches.
///
/// Order: our ECS media first (stable in CN), then GitHub raw, then upstream.
List<String> atlasMediaUrlCandidates(String raw) {
  final String url = raw.trim();
  if (url.isEmpty) return const <String>[];

  final List<String> out = <String>[];
  void add(String value) {
    if (value.isNotEmpty && !out.contains(value)) out.add(value);
  }

  String? relative;
  final RegExpMatch? lei = RegExp(
    r'https?://0xlei\.tech/words/atlas/(.+)$',
  ).firstMatch(url);
  if (lei != null) {
    relative = lei.group(1);
  }
  final RegExpMatch? gh = RegExp(
    r'https?://raw\.githubusercontent\.com/designfuchen/word-atlas/main/public/atlas/(.+)$',
  ).firstMatch(url);
  if (gh != null) {
    relative = gh.group(1);
  }
  final RegExpMatch? ours = RegExp(
    r'https?://[^/]+/media/misc/word_atlas/(.+)$',
  ).firstMatch(url);
  if (ours != null) {
    relative = ours.group(1);
  }
  // Bare filename / lemma.webp from resolveAtlasImageUrl fallback.
  if (relative == null) {
    final RegExpMatch? fileOnly = RegExp(
      r'^(img/)?([a-z0-9][a-z0-9\-]*\.webp)$',
      caseSensitive: false,
    ).firstMatch(url);
    if (fileOnly != null) {
      relative = 'img/${fileOnly.group(2)}';
    }
  }

  if (relative != null && relative.isNotEmpty) {
    add(
      'https://acquireenglish.curlhairai.com/media/misc/word_atlas/$relative',
    );
    add(
      'https://raw.githubusercontent.com/designfuchen/word-atlas/main/public/atlas/$relative',
    );
    add('https://0xlei.tech/words/atlas/$relative');
  }
  add(url);

  return List<String>.unmodifiable(out);
}

/// Headers that some CDNs expect (empty UA is occasionally rejected).
const Map<String, String> kAtlasImageHeaders = <String, String>{
  'User-Agent': 'AcquireEnglish/1.0 (Flutter; WordAtlas)',
  'Accept': 'image/webp,image/*,*/*;q=0.8',
};

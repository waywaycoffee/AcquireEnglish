/// PRC copyright filter for Standard Ebooks membership library.
///
/// China protects natural-person literary works for the author's life + 50 years
/// (expires Dec 31 of year death+50). As of 2026-11-29, authors who died in
/// 1976 or later are still protected — US public domain does not equal China PD.
library;

/// Standard Ebooks author path prefixes still under PRC copyright in 2026.
const Set<String> kChinaCopyrightBlockedAuthorSlugs = <String>{
  'agatha-christie', // d. 1976 → protected through 2026-12-31
};

/// Conservative name fragments for Atom/HTML titles when path is incomplete.
const Set<String> kChinaCopyrightBlockedAuthorNames = <String>{
  'agatha christie',
};

/// Returns true when the Standard Ebooks path/author is safe for the China
/// membership library (treats unknown classic authors as allowed).
bool isChinaPublicDomainStandardEbook({
  required String path,
  String author = '',
  String title = '',
}) {
  final String slug = path.trim().toLowerCase().split('/').first;
  if (slug.isNotEmpty && kChinaCopyrightBlockedAuthorSlugs.contains(slug)) {
    return false;
  }
  final String hay = '$author $title'.toLowerCase();
  for (final String name in kChinaCopyrightBlockedAuthorNames) {
    if (hay.contains(name)) return false;
  }
  return true;
}

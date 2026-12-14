import 'free_trial_seeds.dart';

/// 阶段性全免费：内容一律视为免费，不显示会员锁标、不按来源拦截。
const bool kFreeAccessMode = true;

/// Whether a catalog row is on the permanent free list or needs 高级会员.
enum ResourceAccessTier { free, member }

/// sha1(`se:l-frank-baum/the-wonderful-wizard-of-oz`).substring(0, 16)
/// — keep in sync with ReadingCatalogEntry.stableDocId for that classic.
const String kFreeWizardOfOzStableDocId = 'catalog_00e44c299d02edf8';

/// Public starter / default-seed readings stay available before membership.
bool isFreeReadingPreviewDocId(String docId) {
  final String id = docId.trim();
  if (id.isEmpty) return false;
  if (id.startsWith('starter-')) return true;
  // Grade textbook shelf placeholders (metadata / import guide only).
  if (id.startsWith('k12-textbook:')) return true;
  if (id == kFreeWizardOfOzStableDocId ||
      id == 'se:l-frank-baum/the-wonderful-wizard-of-oz') {
    return true;
  }
  if (isFreeTrialCourseSeedId(id) || isFreeTrialSeedId(id)) return true;
  return false;
}

/// 零基础课 stays free (its own 磨耳朵 demo is not the player 磨耳朵).
const Set<String> kFoundationCourseIds = <String>{
  'oral_core_9000',
  'american_ipa_20',
  'british_ipa_bbc',
  'phonics_nessy',
};

final RegExp _bvidPattern = RegExp('BV[0-9A-Za-z]+', caseSensitive: false);
final RegExp _bilibiliPagePattern = RegExp(
  r'[?&#]p=(\d+)',
  caseSensitive: false,
);

bool isFoundationCourseId(String id) {
  final String value = id.trim();
  if (value.isEmpty) return false;
  if (kFoundationCourseIds.contains(value)) return true;
  for (final String prefix in kFoundationCourseIds) {
    if (value.startsWith('$prefix-')) return true;
  }
  return false;
}

int? bilibiliPageOf(String raw) {
  final RegExpMatch? match = _bilibiliPagePattern.firstMatch(raw);
  if (match == null) return null;
  return int.tryParse(match.group(1) ?? '');
}

/// Permanent free video: foundation courses, or a free-tier seed BV.
///
/// When [pageHint] or a `p=` query is present, only the seeded page is free.
/// User imports do not get a separate bypass — a file plays only if it is one
/// of these seeds (or the viewer has 高级会员).
bool videoResourceIsFree({
  String courseId = '',
  String episodeId = '',
  Iterable<String> urls = const <String>[],
  int? pageHint,
}) {
  return kFreeAccessMode || videoOnFreeList(
    courseId: courseId,
    episodeId: episodeId,
    urls: urls,
    pageHint: pageHint,
  );
}

/// Permanent catalog eligibility independent of temporary free access.
bool videoOnFreeList({
  String courseId = '',
  String episodeId = '',
  Iterable<String> urls = const <String>[],
  int? pageHint,
}) {
  if (isFoundationCourseId(courseId) || isFoundationCourseId(episodeId)) {
    return true;
  }
  if (isFreeTrialSeedId(courseId) ||
      (episodeId.isNotEmpty && isFreeTrialSeedId(episodeId))) {
    return true;
  }
  final List<String> blobs = <String>[
    courseId,
    episodeId,
    for (final String url in urls) url,
  ];
  for (final String raw in blobs) {
    final String text = raw.trim();
    if (text.isEmpty) continue;
    final RegExpMatch? bv = _bvidPattern.firstMatch(text);
    if (bv == null) continue;
    final int? page = bilibiliPageOf(text) ?? pageHint;
    if (isFreeTrialBilibiliBvid(bv.group(0)!, page: page)) return true;
  }
  return false;
}

int? _pageHintFromNumber(String numberStr) {
  final String digits = numberStr.trim();
  if (digits.isEmpty) return null;
  return int.tryParse(digits);
}

/// True when every episode on the course is free (or the course is 零基础).
bool videoCourseIsFree({
  required String courseId,
  required List<({String episodeId, String numberStr, List<String> urls})>
      episodes,
}) {
  if (isFoundationCourseId(courseId)) return true;
  if (episodes.isEmpty) {
    return videoResourceIsFree(courseId: courseId);
  }
  for (final ({String episodeId, String numberStr, List<String> urls}) ep
      in episodes) {
    if (!videoResourceIsFree(
      courseId: courseId,
      episodeId: ep.episodeId,
      urls: ep.urls,
      pageHint: _pageHintFromNumber(ep.numberStr),
    )) {
      return false;
    }
  }
  return true;
}

ResourceAccessTier videoCourseTier({
  required String courseId,
  required List<({String episodeId, String numberStr, List<String> urls})>
      episodes,
}) {
  return videoCourseIsFree(courseId: courseId, episodes: episodes)
      ? ResourceAccessTier.free
      : ResourceAccessTier.member;
}

ResourceAccessTier videoEpisodeTier({
  required String courseId,
  required String episodeId,
  String numberStr = '',
  Iterable<String> urls = const <String>[],
}) {
  return videoResourceIsFree(
        courseId: courseId,
        episodeId: episodeId,
        urls: urls,
        pageHint: _pageHintFromNumber(numberStr),
      )
      ? ResourceAccessTier.free
      : ResourceAccessTier.member;
}

/// Free reading is the starter list only. Imports and video-made docs do not
/// bypass, even when an id happens to look like a starter.
bool readingResourceIsFree({
  required String docId,
  String sourceType = '',
  String sourceLabel = '',
}) {
  return kFreeAccessMode || readingOnFreeList(
    docId: docId,
    sourceType: sourceType,
    sourceLabel: sourceLabel,
  );
}

/// Permanent catalog eligibility independent of temporary free access.
bool readingOnFreeList({
  required String docId,
  String sourceType = '',
  String sourceLabel = '',
}) {
  final String kind = sourceType.trim().toLowerCase();
  if (kind == 'import' || kind == 'video') return false;
  final String label = sourceLabel.trim();
  if (label.contains('网盘') || label.contains('本地导入')) return false;
  if (isFreeReadingPreviewDocId(docId)) return true;
  if (label.contains('免费体验') ||
      label.contains('入门推荐') ||
      label.contains('入门短文')) {
    return true;
  }
  return false;
}

ResourceAccessTier readingResourceTier({
  required String docId,
  String sourceType = '',
  String sourceLabel = '',
}) {
  return readingResourceIsFree(
        docId: docId,
        sourceType: sourceType,
        sourceLabel: sourceLabel,
      )
      ? ResourceAccessTier.free
      : ResourceAccessTier.member;
}

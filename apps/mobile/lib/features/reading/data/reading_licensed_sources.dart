/// Extra licensed reading sources (user-authorized for in-app use).
/// Parsers extract plain text only — no media bundled into the APK.
library;

import 'dart:convert';

import 'reading_open_sources.dart';
class LicensedSection {
  const LicensedSection({
    required this.id,
    required this.title,
    required this.level,
    required this.path,
    this.subtitle = '',
  });

  final String id;
  final String title;
  final String level;
  final String path;
  final String subtitle;
}

const String kLit2GoBooksUrl = 'https://etc.usf.edu/lit2go/books/';
const String kFreeKidsWpPostsUrl =
    'https://freekidsbooks.org/wp-json/wp/v2/posts?per_page=20&_fields=id,link,title,excerpt,content';
const String kNewsInLevelsFeedUrl = 'https://www.newsinlevels.com/feed/';
const String kOpenStaxBooksApiUrl =
    'https://openstax.org/apps/cms/api/v2/pages/?type=books.Book&limit=40';

const List<LicensedSection> kNewsInLevelsSections = <LicensedSection>[
  LicensedSection(
    id: 'l1',
    title: 'Level 1',
    level: 'A1',
    path: 'level-1',
    subtitle: '最简词汇 · News in Levels',
  ),
  LicensedSection(
    id: 'l2',
    title: 'Level 2',
    level: 'A2',
    path: 'level-2',
    subtitle: '进阶新闻 · News in Levels',
  ),
  LicensedSection(
    id: 'l3',
    title: 'Level 3',
    level: 'B1',
    path: 'level-3',
    subtitle: '原速新闻 · News in Levels',
  ),
];

const List<LicensedSection> kBbcLearningSections = <LicensedSection>[
  LicensedSection(
    id: '6min',
    title: '6 Minute English',
    level: 'B1',
    path: 'https://www.bbc.co.uk/learningenglish/english/features/6-minute-english',
    subtitle: 'BBC Learning English',
  ),
  LicensedSection(
    id: 'ews',
    title: 'The English We Speak',
    level: 'B1',
    path:
        'https://www.bbc.co.uk/learningenglish/english/features/the-english-we-speak',
    subtitle: 'BBC Learning English',
  ),
  LicensedSection(
    id: 'news',
    title: 'News Review',
    level: 'B2',
    path: 'https://www.bbc.co.uk/learningenglish/english/features/news-review',
    subtitle: 'BBC Learning English',
  ),
];

const List<LicensedSection> kLibreTextsSections = <LicensedSection>[
  LicensedSection(
    id: 'human',
    title: 'Humanities',
    level: 'B2',
    path: 'https://human.libretexts.org/',
    subtitle: 'LibreTexts · 人文',
  ),
  LicensedSection(
    id: 'social',
    title: 'Social Sciences',
    level: 'B2',
    path: 'https://socialsci.libretexts.org/',
    subtitle: 'LibreTexts · 社科',
  ),
  LicensedSection(
    id: 'biz',
    title: 'Business',
    level: 'B2',
    path: 'https://biz.libretexts.org/',
    subtitle: 'LibreTexts · 商科',
  ),
  LicensedSection(
    id: 'k12',
    title: 'K12',
    level: 'A2',
    path: 'https://k12.libretexts.org/',
    subtitle: 'LibreTexts · K12',
  ),
];

const List<LicensedSection> kIcdlSections = <LicensedSection>[
  LicensedSection(
    id: 'en',
    title: 'English books',
    level: 'A1',
    path: 'https://www.childrenslibrary.org/',
    subtitle: 'ICDL · 国际儿童数字图书馆',
  ),
];

const List<LicensedSection> kEslReadingSections = <LicensedSection>[
  LicensedSection(
    id: 'easy',
    title: 'Easy Conversations',
    level: 'A1',
    path: 'https://www.eslfast.com/robot/english_dialogues.htm',
    subtitle: 'ESL graded dialogues',
  ),
  LicensedSection(
    id: 'stories',
    title: 'Easy Stories',
    level: 'A2',
    path: 'https://www.eslfast.com/easystories/',
    subtitle: 'ESL graded stories',
  ),
  LicensedSection(
    id: 'org',
    title: 'ESLReading.org',
    level: 'A2',
    path: 'https://www.eslreading.org/',
    subtitle: '授权站点入口',
  ),
];

const List<LicensedSection> kCommonLitSections = <LicensedSection>[
  LicensedSection(
    id: 'library',
    title: 'Text Library',
    level: 'B1',
    path: 'https://www.commonlit.org/en/texts',
    subtitle: 'CommonLit · 课堂文本库',
  ),
];

const List<LicensedSection> kContemporarySections = <LicensedSection>[
  LicensedSection(
    id: 'news',
    title: '分级新闻',
    level: 'A2',
    path: 'newsinlevels',
    subtitle: 'News in Levels / VOA / BBC',
  ),
  LicensedSection(
    id: 'econ',
    title: '经济与社会读物',
    level: 'B2',
    path: 'openstax',
    subtitle: 'OpenStax / LibreTexts 社科商科',
  ),
  LicensedSection(
    id: 'novels',
    title: '当代小说',
    level: 'B2',
    path: 'novels',
    subtitle: '哈利波特等已授权当代长篇',
  ),
];

class Lit2GoBookRef {
  const Lit2GoBookRef({
    required this.id,
    required this.title,
    required this.url,
  });

  final String id;
  final String title;
  final String url;
}

List<Lit2GoBookRef> parseLit2GoBooksPage(String html) {
  final RegExp re = RegExp(
    r'href="(https://etc\.usf\.edu/lit2go/(\d+)/([^"/]+)/)"[^>]*>([^<]{2,120})</a>',
    caseSensitive: false,
  );
  final Map<String, Lit2GoBookRef> byId = <String, Lit2GoBookRef>{};
  for (final RegExpMatch m in re.allMatches(html)) {
    final String id = m.group(2) ?? '';
    final String url = m.group(1) ?? '';
    final String title = decodeHtmlEntities(
      (m.group(4) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
    if (id.isEmpty || url.isEmpty || title.isEmpty) continue;
    if (title.toLowerCase().contains('index')) continue;
    byId.putIfAbsent(
      id,
      () => Lit2GoBookRef(id: id, title: title, url: url),
    );
  }
  final List<Lit2GoBookRef> out = byId.values.toList()
    ..sort((Lit2GoBookRef a, Lit2GoBookRef b) => a.title.compareTo(b.title));
  return out;
}

List<String> parseLit2GoChapterUrls(String html) {
  final RegExp re = RegExp(
    r'href="(https://etc\.usf\.edu/lit2go/\d+/[^"]+/\d+/[^"]+/)"',
    caseSensitive: false,
  );
  return List<String>.from(re.allMatches(html).map((RegExpMatch m) => m.group(1)!))
      .toSet()
      .toList(growable: false);
}

String parseLit2GoChapterText(String html) {
  final Match? passage = RegExp(
    r'class="[^"]*passage[^"]*"[^>]*>([\s\S]*?)</div>',
    caseSensitive: false,
  ).firstMatch(html);
  final String slice = passage?.group(1) ?? html;
  final List<String> parts = <String>[];
  for (final Match m in RegExp(
    r'<p[^>]*>([\s\S]*?)</p>',
    caseSensitive: false,
  ).allMatches(slice)) {
    final String text = _stripTags(m.group(1) ?? '');
    if (text.length < 20) continue;
    if (text.toLowerCase().startsWith('carroll,')) continue;
    if (text.toLowerCase().contains('retrieved ')) continue;
    parts.add(text);
  }
  return parts.join('\n\n').trim();
}

class FreeKidsPost {
  const FreeKidsPost({
    required this.id,
    required this.title,
    required this.url,
    required this.text,
  });

  final String id;
  final String title;
  final String url;
  final String text;
}

List<FreeKidsPost> parseFreeKidsWpPostsJson(String jsonBody) {
  try {
    final Object? decoded = jsonDecode(jsonBody);
    if (decoded is! List) return const <FreeKidsPost>[];
    return parseFreeKidsWpPostsDecoded(decoded);
  } catch (_) {
    return const <FreeKidsPost>[];
  }
}

List<FreeKidsPost> parseFreeKidsWpPostsDecoded(List<Object?> items) {
  final List<FreeKidsPost> out = <FreeKidsPost>[];
  for (final Object? item in items) {
    if (item is! Map) continue;
    final String id = '${item['id'] ?? ''}'.trim();
    final Object? titleObj = item['title'];
    final String title = titleObj is Map
        ? decodeHtmlEntities('${titleObj['rendered'] ?? ''}'.trim())
        : decodeHtmlEntities('${item['title'] ?? ''}'.trim());
    final String link = '${item['link'] ?? ''}'.trim();
    final Object? contentObj = item['content'];
    final Object? excerptObj = item['excerpt'];
    final String contentHtml = contentObj is Map
        ? '${contentObj['rendered'] ?? ''}'
        : '';
    final String excerptHtml = excerptObj is Map
        ? '${excerptObj['rendered'] ?? ''}'
        : '';
    final String text = freeKidsPostPlainText(
      contentHtml.isNotEmpty ? contentHtml : excerptHtml,
    );
    if (id.isEmpty || title.isEmpty || link.isEmpty) continue;
    out.add(FreeKidsPost(id: id, title: title, url: link, text: text));
  }
  return out;
}

List<OpenStaxBookRef> parseOpenStaxBooksJson(String jsonBody) {
  try {
    final Object? decoded = jsonDecode(jsonBody);
    if (decoded is! Map) return const <OpenStaxBookRef>[];
    final Object? items = decoded['items'];
    if (items is! List) return const <OpenStaxBookRef>[];
    return parseOpenStaxBooksDecoded(items);
  } catch (_) {
    return const <OpenStaxBookRef>[];
  }
}

List<OpenStaxBookRef> parseOpenStaxBooksDecoded(List<Object?> items) {
  final List<OpenStaxBookRef> out = <OpenStaxBookRef>[];
  for (final Object? item in items) {
    if (item is! Map) continue;
    final String id = '${item['id'] ?? item['slug'] ?? ''}'.trim();
    final String title = decodeHtmlEntities(
      '${item['title'] ?? item['book_title'] ?? ''}'.trim(),
    );
    final String slug = '${item['slug'] ?? ''}'.trim();
    final String metaDesc = item['meta'] is Map
        ? '${(item['meta'] as Map)['search_description'] ?? ''}'.trim()
        : '';
    final String url = slug.isNotEmpty
        ? 'https://openstax.org/details/books/$slug'
        : '${item['book_url'] ?? item['webview_link'] ?? ''}'.trim();
    if (id.isEmpty || title.isEmpty || url.isEmpty) continue;
    out.add(
      OpenStaxBookRef(
        id: id,
        title: title,
        url: url,
        subtitle: metaDesc.isEmpty ? 'OpenStax · CC BY' : metaDesc,
      ),
    );
  }
  return out;
}

String freeKidsPostPlainText(String html) {
  final String noScript = html
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ');
  final List<String> parts = <String>[];
  for (final Match m in RegExp(
    r'<p[^>]*>([\s\S]*?)</p>',
    caseSensitive: false,
  ).allMatches(noScript)) {
    final String text = _stripTags(m.group(1) ?? '');
    if (text.length < 40) continue;
    if (text.contains('votes')) continue;
    parts.add(text);
  }
  return parts.join('\n\n').trim();
}

class NewsInLevelsItem {
  const NewsInLevelsItem({
    required this.id,
    required this.title,
    required this.url,
    required this.level,
  });

  final String id;
  final String title;
  final String url;
  final String level;
}

List<NewsInLevelsItem> parseNewsInLevelsRss(String xml, {String? levelFilter}) {
  final List<NewsInLevelsItem> out = <NewsInLevelsItem>[];
  final RegExp itemRe = RegExp(r'<item>([\s\S]*?)</item>');
  for (final RegExpMatch m in itemRe.allMatches(xml)) {
    final String body = m.group(1) ?? '';
    final String title = _rssTag(body, 'title');
    final String link = _rssTag(body, 'link');
    if (title.isEmpty || link.isEmpty) continue;
    final String lower = title.toLowerCase();
    String level = '';
    if (lower.contains('level 1')) level = 'level-1';
    if (lower.contains('level 2')) level = 'level-2';
    if (lower.contains('level 3')) level = 'level-3';
    if (levelFilter != null && level != levelFilter) continue;
    final String id =
        RegExp(r'/products/([^/]+)/?').firstMatch(link)?.group(1) ??
        link.hashCode.toString();
    out.add(
      NewsInLevelsItem(
        id: id,
        title: title.replaceAll(RegExp(r'\s*[–-]\s*level\s*\d+\s*$', caseSensitive: false), '').trim(),
        url: link.split('?').first,
        level: level,
      ),
    );
  }
  return out;
}

String parseNewsInLevelsArticle(String html) {
  final List<String> parts = <String>[];
  for (final Match m in RegExp(
    r'<p[^>]*>([\s\S]*?)</p>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String text = _stripTags(m.group(1) ?? '');
    if (text.length < 40) continue;
    if (text.toLowerCase().contains('subscribe')) continue;
    if (text.toLowerCase().contains('cookie')) continue;
    parts.add(text);
  }
  return parts.join('\n\n').trim();
}

class OpenStaxBookRef {
  const OpenStaxBookRef({
    required this.id,
    required this.title,
    required this.url,
    this.subtitle = '',
  });

  final String id;
  final String title;
  final String url;
  final String subtitle;
}

String _rssTag(String body, String name) {
  final Match? m = RegExp('<$name[^>]*>([\\s\\S]*?)</$name>').firstMatch(body);
  if (m == null) return '';
  return decodeHtmlEntities(
    (m.group(1) ?? '')
        .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim(),
  );
}

String _stripTags(String html) {
  return decodeHtmlEntities(
    html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim(),
  );
}

List<String> parseBbcFeatureLinks(String html) {
  final RegExp re = RegExp(
    r'href="(https://www\.bbc\.co\.uk/learningenglish/english/features/[^"]+/\d+)"',
    caseSensitive: false,
  );
  return re.allMatches(html).map((RegExpMatch m) => m.group(1)!).toSet().toList();
}

String parseBbcLessonText(String html) {
  final Match? transcript = RegExp(
    r'(?:Transcript|transcript)[\s\S]{0,80}((?:<p[^>]*>[\s\S]*?</p>\s*){2,})',
    caseSensitive: false,
  ).firstMatch(html);
  final String slice = transcript?.group(1) ?? html;
  final List<String> parts = <String>[];
  for (final Match m in RegExp(
    r'<p[^>]*>([\s\S]*?)</p>',
    caseSensitive: false,
  ).allMatches(slice)) {
    final String text = _stripTags(m.group(1) ?? '');
    if (text.length < 30) continue;
    parts.add(text);
  }
  return parts.join('\n\n').trim();
}

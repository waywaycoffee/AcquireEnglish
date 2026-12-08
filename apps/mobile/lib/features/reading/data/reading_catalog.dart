import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:hive_ce/hive.dart';

import '../../../constants/endpoints.dart';
import '../domain/reading_doc.dart';
import '../domain/reading_lexile.dart';
import '../domain/reading_title_zh.dart';
import 'reading_cover_cache.dart';
import 'reading_ingest.dart';
import 'reading_china_copyright.dart';
import 'reading_licensed_sources.dart';
import 'reading_open_sources.dart';

enum ReadingCatalogKind {
  onestop,
  cefr,
  magic,
  standardebooks,
  bookdash,
  voa,
  lit2go,
  freekids,
  newsinlevels,
  bbc,
  openstax,
  libretexts,
  icdl,
  eslreading,
  commonlit,
  contemporary,
  readseasy,
  clickbook,
}

class ReadingCatalogSource {
  const ReadingCatalogSource({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.licenseNote,
    this.externalUrl,
    this.downloadable = true,
    this.listedInMemberCatalog = true,
  });

  final ReadingCatalogKind kind;
  final String title;
  final String subtitle;
  final String licenseNote;
  final String? externalUrl;

  /// When false, App only opens [externalUrl] — never scrape/ingest.
  final bool downloadable;

  /// When false, hidden from the member 「在线书库」list (kept for code paths).
  final bool listedInMemberCatalog;
}

/// Sources shown in the member catalog UI (excludes informal / NC-only dumps).
List<ReadingCatalogSource> get kMemberReadingCatalogSources =>
    kReadingCatalogSources
        .where((ReadingCatalogSource s) => s.listedInMemberCatalog)
        .toList(growable: false);

const List<ReadingCatalogSource>
kReadingCatalogSources = <ReadingCatalogSource>[
  ReadingCatalogSource(
    kind: ReadingCatalogKind.standardebooks,
    title: 'Standard Ebooks',
    subtitle: '名著主库 · 已按中国著作权过滤',
    licenseNote:
        '文本按美国公版，排版 CC0 · standardebooks.org · 会员库已过滤中国仍在保护期作品',
    externalUrl: 'https://standardebooks.org/ebooks',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.onestop,
    title: 'OneStopEnglish',
    subtitle: '分级新闻静态库 · 初/中/高三档',
    licenseNote:
        'CC BY-SA 4.0 · 改编须同样开源并署名 · github.com/nishkalavallabhi/OneStopEnglishCorpus',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.cefr,
    title: 'CEFR Levelled Texts',
    subtitle: '非正式语料 · 暂不进入会员库',
    licenseNote: '数据集自称 CC0，正文来源杂；先不要当正式语料。',
    externalUrl:
        'https://www.kaggle.com/datasets/amontgomerie/cefr-levelled-english-texts',
    downloadable: false,
    listedInMemberCatalog: false,
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.magic,
    title: 'Magic English Buddy',
    subtitle: 'CC BY-NC-SA · 已从可下载目录移除',
    licenseNote: 'CC BY-NC-SA 4.0 · 非商用；不进入会员可下载书库。',
    externalUrl: 'https://github.com/xckevin/magic-english-buddy',
    downloadable: false,
    listedInMemberCatalog: false,
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.bookdash,
    title: 'Book Dash',
    subtitle: '低幼英文绘本文本 · 约 50 本已整理正文',
    licenseNote: 'CC BY 4.0 · 署名作者、绘者、设计、编辑与 bookdash.org · 插图不入库',
    externalUrl: 'https://bookdash.org/books/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.voa,
    title: 'VOA Learning English',
    subtitle: '慢速分级短文 · 词汇、健康、科普、故事',
    licenseNote: 'VOA 自有稿 · 署名 learningenglish.voanews.com',
    externalUrl: 'https://learningenglish.voanews.com/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.lit2go,
    title: 'Lit2Go',
    subtitle: '美国公版听读名著 · 章节文本',
    licenseNote: '已获授权入库 · etc.usf.edu/lit2go',
    externalUrl: 'https://etc.usf.edu/lit2go/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.freekids,
    title: 'Free Kids Books',
    subtitle: '儿童免费读物与绘本说明文本',
    licenseNote: '已获授权入库 · freekidsbooks.org',
    externalUrl: 'https://freekidsbooks.org/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.newsinlevels,
    title: 'News in Levels',
    subtitle: '三级分级新闻 · Level 1–3',
    licenseNote: '已获授权入库 · newsinlevels.com',
    externalUrl: 'https://www.newsinlevels.com/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.bbc,
    title: 'BBC Learning English',
    subtitle: '6 Minute English · News Review 等栏目',
    licenseNote: '已获授权入库 · bbc.co.uk/learningenglish',
    externalUrl: 'https://www.bbc.co.uk/learningenglish/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.openstax,
    title: 'OpenStax',
    subtitle: '大学公开教材书目',
    licenseNote: '已获授权入库 · openstax.org · CC BY',
    externalUrl: 'https://openstax.org/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.libretexts,
    title: 'LibreTexts',
    subtitle: '人文 / 社科 / 商科 / K12 开放课本入口',
    licenseNote: '已获授权入库 · libretexts.org',
    externalUrl: 'https://libretexts.org/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.icdl,
    title: 'ICDL',
    subtitle: '国际儿童数字图书馆',
    licenseNote: '已获授权入库 · childrenslibrary.org',
    externalUrl: 'https://www.childrenslibrary.org/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.eslreading,
    title: 'ESL Reading',
    subtitle: '分级对话与故事 · ESLReading / ESLFast',
    licenseNote: '已获授权入库 · eslreading.org / eslfast.com',
    externalUrl: 'https://www.eslreading.org/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.commonlit,
    title: 'CommonLit',
    subtitle: '课堂英语文本库',
    licenseNote: '已获授权入库 · commonlit.org',
    externalUrl: 'https://www.commonlit.org/',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.contemporary,
    title: '当代读物',
    subtitle: '原版新闻 · 经济刊 · 当代小说',
    licenseNote: '已获授权入库 · 汇总新闻/教材/当代长篇',
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.readseasy,
    title: 'Readseasy',
    subtitle: '外链浏览 · 不抓进库',
    licenseNote: '仅外链打开；不抓取入库。可自行下载后用「导入」加入书架。',
    externalUrl: 'https://readseasy.com/library/english',
    downloadable: false,
  ),
  ReadingCatalogSource(
    kind: ReadingCatalogKind.clickbook,
    title: 'ClickBook',
    subtitle: '外链浏览 · 不抓进库',
    licenseNote: '仅外链打开；不抓取入库。可自行浏览后用「导入」加入书架。',
    externalUrl: 'https://clickbook-ai.com/library/english.html',
    downloadable: false,
  ),
];

enum ReadingCatalogEntryKind { folder, article, ebook, external }

class ReadingCatalogEntry {
  const ReadingCatalogEntry({
    required this.id,
    required this.title,
    required this.kind,
    this.titleZh = '',
    this.subtitle = '',
    this.level = '',
    this.path = '',
    this.downloadUrl,
    this.externalUrl,
    this.sizeBytes = 0,
  });

  final String id;
  final String title;
  final String titleZh;
  final ReadingCatalogEntryKind kind;
  final String subtitle;
  final String level;
  final String path;
  final String? downloadUrl;
  final String? externalUrl;
  final int sizeBytes;

  String get displayTitle => readingDisplayTitle(title, titleZh: titleZh);

  /// CEFR 等级换算出的蓝思区间，等级缺失时为空。
  String get lexileLabel => readingLexileFromLevel(level);

  String get stableDocId {
    final Digest digest = sha1.convert(utf8.encode(id));
    return 'catalog_${digest.toString().substring(0, 16)}';
  }
}

/// Featured Standard Ebooks classics (direct EPUB, no OPDS auth).
const List<({String path, String title, String titleZh, String author})>
kStandardEbooksFeatured =
    <({String path, String title, String titleZh, String author})>[
      (
        path: 'l-frank-baum/the-wonderful-wizard-of-oz',
        title: 'The Wonderful Wizard of Oz',
        titleZh: '绿野仙踪',
        author: 'L. Frank Baum',
      ),
      (
        path: 'jane-austen/pride-and-prejudice',
        title: 'Pride and Prejudice',
        titleZh: '傲慢与偏见',
        author: 'Jane Austen',
      ),
      (
        path: 'mary-shelley/frankenstein',
        title: 'Frankenstein',
        titleZh: '弗兰肯斯坦',
        author: 'Mary Shelley',
      ),
      (
        path: 'bram-stoker/dracula',
        title: 'Dracula',
        titleZh: '德古拉',
        author: 'Bram Stoker',
      ),
      (
        path: 'lewis-carroll/alices-adventures-in-wonderland',
        title: 'Alice’s Adventures in Wonderland',
        titleZh: '爱丽丝漫游奇境',
        author: 'Lewis Carroll',
      ),
      (
        path: 'arthur-conan-doyle/the-adventures-of-sherlock-holmes',
        title: 'The Adventures of Sherlock Holmes',
        titleZh: '福尔摩斯探案集',
        author: 'Arthur Conan Doyle',
      ),
      (
        path: 'charles-dickens/a-christmas-carol',
        title: 'A Christmas Carol',
        titleZh: '圣诞颂歌',
        author: 'Charles Dickens',
      ),
      (
        path: 'robert-louis-stevenson/treasure-island',
        title: 'Treasure Island',
        titleZh: '金银岛',
        author: 'Robert Louis Stevenson',
      ),
      (
        path: 'jonathan-swift/gullivers-travels',
        title: 'Gulliver’s Travels',
        titleZh: '格列佛游记',
        author: 'Jonathan Swift',
      ),
      (
        path: 'mark-twain/the-adventures-of-huckleberry-finn',
        title: 'Adventures of Huckleberry Finn',
        titleZh: '哈克贝利·费恩历险记',
        author: 'Mark Twain',
      ),
      (
        path: 'herman-melville/moby-dick',
        title: 'Moby Dick',
        titleZh: '白鲸',
        author: 'Herman Melville',
      ),
      // Standard Ebooks has no public GitHub source repo for Twenty Thousand
      // Leagues (its slug redirects to a translator edition that was never
      // published); Journey keeps a working Jules Verne in the shelf.
      (
        path: 'jules-verne/journey-to-the-center-of-the-earth/f-a-malleson',
        title: 'Journey to the Center of the Earth',
        titleZh: '地心游记',
        author: 'Jules Verne',
      ),
      (
        path: 'jack-london/the-call-of-the-wild',
        title: 'The Call of the Wild',
        titleZh: '野性的呼唤',
        author: 'Jack London',
      ),
      (
        path: 'louisa-may-alcott/little-women',
        title: 'Little Women',
        titleZh: '小妇人',
        author: 'Louisa May Alcott',
      ),
      (
        path: 'charlotte-bronte/jane-eyre',
        title: 'Jane Eyre',
        titleZh: '简·爱',
        author: 'Charlotte Brontë',
      ),
      (
        path: 'oscar-wilde/the-picture-of-dorian-gray',
        title: 'The Picture of Dorian Gray',
        titleZh: '道林·格雷的画像',
        author: 'Oscar Wilde',
      ),
      (
        path: 'h-g-wells/the-war-of-the-worlds',
        title: 'The War of the Worlds',
        titleZh: '世界大战',
        author: 'H. G. Wells',
      ),
    ];

const ReadingCatalogEntry kDefaultWizardOfOzEntry = ReadingCatalogEntry(
  id: 'se:l-frank-baum/the-wonderful-wizard-of-oz',
  title: 'The Wonderful Wizard of Oz',
  titleZh: '绿野仙踪',
  kind: ReadingCatalogEntryKind.ebook,
  subtitle: 'L. Frank Baum · 公版奇幻长篇',
  level: 'B1',
  path: 'l-frank-baum/the-wonderful-wizard-of-oz',
  externalUrl:
      'https://standardebooks.org/ebooks/l-frank-baum/the-wonderful-wizard-of-oz',
);

/// Authorized contemporary novels available via ECS `/api/reading/ebooks`.
const List<ReadingCatalogEntry> kContemporaryNovelEntries =
    <ReadingCatalogEntry>[
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-01',
        title: "Harry Potter and the Sorcerer's Stone",
        titleZh: '哈利·波特与魔法石',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'B1',
        path: 'harry-potter/01',
      ),
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-02',
        title: 'Harry Potter and the Chamber of Secrets',
        titleZh: '哈利·波特与密室',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'B1',
        path: 'harry-potter/02',
      ),
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-03',
        title: 'Harry Potter and the Prisoner of Azkaban',
        titleZh: '哈利·波特与阿兹卡班的囚徒',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'B2',
        path: 'harry-potter/03',
      ),
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-04',
        title: 'Harry Potter and the Goblet of Fire',
        titleZh: '哈利·波特与火焰杯',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'B2',
        path: 'harry-potter/04',
      ),
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-05',
        title: 'Harry Potter and the Order of the Phoenix',
        titleZh: '哈利·波特与凤凰社',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'B2',
        path: 'harry-potter/05',
      ),
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-06',
        title: 'Harry Potter and the Half-Blood Prince',
        titleZh: '哈利·波特与混血王子',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'C1',
        path: 'harry-potter/06',
      ),
      ReadingCatalogEntry(
        id: 'ebook-harry-potter-07',
        title: 'Harry Potter and the Deathly Hallows',
        titleZh: '哈利·波特与死亡圣器',
        kind: ReadingCatalogEntryKind.ebook,
        subtitle: 'J. K. Rowling · 当代长篇',
        level: 'C1',
        path: 'harry-potter/07',
      ),
    ];

class ReadingCatalogClient {
  ReadingCatalogClient({Dio? dio, String apiBaseUrl = Endpoints.baseUrl})
    : _apiBaseUrl = Endpoints.normalizeBaseUrl(apiBaseUrl),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 90),
              headers: const <String, String>{
                'User-Agent': 'AcquireEnglish-ReadingCatalog',
                'Accept': '*/*',
              },
            ),
          ) {
    if (dio == null) {
      _dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
            final Uri source = options.uri;
            if (_shouldProxyReadingSource(source.host)) {
              options
                ..baseUrl = _apiBaseUrl
                ..path = 'api/reading/source'
                ..queryParameters = <String, dynamic>{'url': source.toString()};
            }
            handler.next(options);
          },
        ),
      );
    }
  }

  final String _apiBaseUrl;

  static const String _cefrCacheKey = 'reading_cefr_catalog_v1';
  static const String _onestopApi =
      'https://api.github.com/repos/nishkalavallabhi/OneStopEnglishCorpus/contents';
  static const String _magicApi =
      'https://api.github.com/repos/xckevin/magic-english-buddy/contents';
  static const String _seAtom =
      'https://standardebooks.org/feeds/atom/new-releases';

  final Dio _dio;
  final Map<String, List<ReadingCatalogEntry>> _cache =
      <String, List<ReadingCatalogEntry>>{};

  Future<List<ReadingCatalogEntry>> listRoot(ReadingCatalogKind kind) async {
    switch (kind) {
      case ReadingCatalogKind.onestop:
        return _listOnestopLevels();
      case ReadingCatalogKind.cefr:
        return _listCefrLevels();
      case ReadingCatalogKind.magic:
        return _listMagicLevels();
      case ReadingCatalogKind.standardebooks:
        return _listStandardEbooksRoot();
      case ReadingCatalogKind.bookdash:
        return _listBookDash();
      case ReadingCatalogKind.voa:
        return _listVoaSections();
      case ReadingCatalogKind.lit2go:
        return _listLit2GoBooks();
      case ReadingCatalogKind.freekids:
        return _listFreeKidsPosts();
      case ReadingCatalogKind.newsinlevels:
        return _listLicensedSections(kNewsInLevelsSections, 'nil');
      case ReadingCatalogKind.bbc:
        return _listLicensedSections(kBbcLearningSections, 'bbc');
      case ReadingCatalogKind.openstax:
        return _listOpenStaxBooks();
      case ReadingCatalogKind.libretexts:
        return _listLicensedSections(kLibreTextsSections, 'libre');
      case ReadingCatalogKind.icdl:
        return _listLicensedSections(kIcdlSections, 'icdl');
      case ReadingCatalogKind.eslreading:
        return _listLicensedSections(kEslReadingSections, 'esl');
      case ReadingCatalogKind.commonlit:
        return _listLicensedSections(kCommonLitSections, 'commonlit');
      case ReadingCatalogKind.contemporary:
        return _listLicensedSections(kContemporarySections, 'contemp');
      case ReadingCatalogKind.readseasy:
      case ReadingCatalogKind.clickbook:
        return const <ReadingCatalogEntry>[];
    }
  }

  Future<List<ReadingCatalogEntry>> listPath({
    required ReadingCatalogKind kind,
    required String path,
  }) async {
    final String key = '${kind.name}::$path';
    final List<ReadingCatalogEntry>? hit = _cache[key];
    if (hit != null) return hit;

    late final List<ReadingCatalogEntry> entries;
    switch (kind) {
      case ReadingCatalogKind.onestop:
        entries = await _listGithubTxtDir(
          apiBase: _onestopApi,
          path: path,
          idPrefix: 'onestop',
          levelFromPath: _onestopLevel,
        );
      case ReadingCatalogKind.magic:
        entries = await _listMagicStories(path);
      case ReadingCatalogKind.cefr:
        entries = await _listCefrByLevel(path);
      case ReadingCatalogKind.standardebooks:
        if (path == 'new') {
          entries = await _listStandardEbooksNew();
        } else if (path == 'featured') {
          entries = _listStandardEbooksFeatured();
        } else if (path.startsWith('browse:')) {
          entries = await _listStandardEbooksBrowse(path);
        } else {
          entries = const <ReadingCatalogEntry>[];
        }
      case ReadingCatalogKind.bookdash:
        entries = await _listBookDash();
      case ReadingCatalogKind.voa:
        entries = await _listVoaFeed(path);
      case ReadingCatalogKind.lit2go:
        entries = const <ReadingCatalogEntry>[];
      case ReadingCatalogKind.freekids:
        entries = await _listFreeKidsPosts();
      case ReadingCatalogKind.newsinlevels:
        entries = await _listNewsInLevelsFeed(path);
      case ReadingCatalogKind.bbc:
        entries = await _listBbcFeature(path);
      case ReadingCatalogKind.openstax:
        entries = await _listOpenStaxBooks();
      case ReadingCatalogKind.libretexts:
      case ReadingCatalogKind.icdl:
      case ReadingCatalogKind.eslreading:
      case ReadingCatalogKind.commonlit:
        entries = path.startsWith('https://')
            ? await _listHtmlFeatureLinks(
                path,
                idPrefix: kind.name,
                level: '',
              )
            : const <ReadingCatalogEntry>[];
      case ReadingCatalogKind.contemporary:
        if (path == 'newsinlevels') {
          entries = await _listNewsInLevelsFeed('level-1');
        } else if (path == 'openstax') {
          entries = await _listOpenStaxBooks();
        } else if (path == 'novels') {
          entries = kContemporaryNovelEntries;
        } else {
          entries = const <ReadingCatalogEntry>[];
        }
      case ReadingCatalogKind.readseasy:
      case ReadingCatalogKind.clickbook:
        entries = const <ReadingCatalogEntry>[];
    }
    _cache[key] = List<ReadingCatalogEntry>.unmodifiable(entries);
    return _cache[key]!;
  }

  Future<ReadingDoc> downloadEntry({
    required ReadingCatalogKind kind,
    required ReadingCatalogEntry entry,
  }) async {
    switch (kind) {
      case ReadingCatalogKind.onestop:
        return _downloadPlainText(
          entry: entry,
          sourceLabel: 'OneStopEnglish',
          disclaimer:
              'OneStopEnglishCorpus · CC BY-SA 4.0 · 改编须同样开源并署名。',
        );
      case ReadingCatalogKind.magic:
        throw StateError('Magic English Buddy 为非商用许可，已从会员可下载目录移除');
      case ReadingCatalogKind.cefr:
        throw StateError('CEFR 数据集暂不作为正式语料入库');
      case ReadingCatalogKind.standardebooks:
        if (!isChinaPublicDomainStandardEbook(
          path: entry.path,
          author: entry.subtitle,
          title: entry.title,
        )) {
          throw StateError('该书在中国仍可能受著作权保护，未加入会员库');
        }
        return _downloadStandardEbook(entry);
      case ReadingCatalogKind.bookdash:
        return _downloadBookDash(entry);
      case ReadingCatalogKind.voa:
        return _downloadVoa(entry);
      case ReadingCatalogKind.lit2go:
        return _downloadLit2Go(entry);
      case ReadingCatalogKind.freekids:
        return _downloadFreeKids(entry);
      case ReadingCatalogKind.newsinlevels:
        return _downloadNewsInLevels(entry);
      case ReadingCatalogKind.bbc:
        return _downloadBbcLesson(entry);
      case ReadingCatalogKind.openstax:
        return _downloadOpenStaxBlurb(entry);
      case ReadingCatalogKind.libretexts:
      case ReadingCatalogKind.icdl:
      case ReadingCatalogKind.eslreading:
      case ReadingCatalogKind.commonlit:
        return _downloadLicensedHtmlPage(
          entry: entry,
          sourceLabel: switch (kind) {
            ReadingCatalogKind.libretexts => 'LibreTexts',
            ReadingCatalogKind.icdl => 'ICDL',
            ReadingCatalogKind.eslreading => 'ESL Reading',
            _ => 'CommonLit',
          },
        );
      case ReadingCatalogKind.contemporary:
        if (entry.id.startsWith('ebook-')) {
          throw StateError('请从首页当代小说栏目下载云端电子书');
        }
        if ((entry.downloadUrl ?? '').contains('newsinlevels')) {
          return _downloadNewsInLevels(entry);
        }
        if ((entry.downloadUrl ?? '').contains('openstax') ||
            (entry.externalUrl ?? '').contains('openstax')) {
          return _downloadOpenStaxBlurb(entry);
        }
        return _downloadLicensedHtmlPage(
          entry: entry,
          sourceLabel: '当代读物',
        );
      case ReadingCatalogKind.readseasy:
      case ReadingCatalogKind.clickbook:
        throw StateError('请在浏览器打开站点后，用「导入」加入 EPUB/TXT');
    }
  }

  Future<int> importCefrCsv(Uint8List bytes) async {
    if (!Hive.isBoxOpen('prefs')) {
      throw StateError('本地存储未就绪');
    }
    final List<({String text, String label})> rows = _parseCefrRows(
      utf8.decode(bytes, allowMalformed: true),
    );
    if (rows.isEmpty) {
      throw StateError('CSV 中未识别到 text/label 列');
    }
    final List<Map<String, Object?>> items = <Map<String, Object?>>[
      for (int i = 0; i < rows.length; i++)
        <String, Object?>{
          'id': 'cefr_${rows[i].label.toLowerCase()}_${i + 1}',
          'title': _cefrTitle(rows[i].text, rows[i].label, i + 1),
          'level': rows[i].label.toUpperCase(),
          'text': rows[i].text,
        },
    ];
    final Map<String, Object?> payload = <String, Object?>{
      'importedAt': DateTime.now().toIso8601String(),
      'items': items,
    };
    await Hive.box<String>('prefs').put(_cefrCacheKey, jsonEncode(payload));
    _cache.removeWhere((String k, _) => k.startsWith('cefr::'));
    return items.length;
  }

  int cachedCefrCount() {
    if (!Hive.isBoxOpen('prefs')) return 0;
    final String? raw = Hive.box<String>('prefs').get(_cefrCacheKey);
    if (raw == null || raw.isEmpty) return 0;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return 0;
      final Object? items = decoded['items'];
      return items is List ? items.length : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<List<ReadingCatalogEntry>> _listOnestopLevels() async {
    return const <ReadingCatalogEntry>[
      ReadingCatalogEntry(
        id: 'onestop:Ele-Txt',
        title: 'Elementary（初级）',
        kind: ReadingCatalogEntryKind.folder,
        level: 'Ele',
        path: 'Texts-SeparatedByReadingLevel/Ele-Txt',
        subtitle: '约 189 篇',
      ),
      ReadingCatalogEntry(
        id: 'onestop:Int-Txt',
        title: 'Intermediate（中级）',
        kind: ReadingCatalogEntryKind.folder,
        level: 'Int',
        path: 'Texts-SeparatedByReadingLevel/Int-Txt',
        subtitle: '约 189 篇',
      ),
      ReadingCatalogEntry(
        id: 'onestop:Adv-Txt',
        title: 'Advanced（高级）',
        kind: ReadingCatalogEntryKind.folder,
        level: 'Adv',
        path: 'Texts-SeparatedByReadingLevel/Adv-Txt',
        subtitle: '约 189 篇',
      ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listMagicLevels() async {
    return <ReadingCatalogEntry>[
      for (int i = 1; i <= 7; i++)
        ReadingCatalogEntry(
          id: 'magic:l$i',
          title: 'L$i',
          kind: ReadingCatalogEntryKind.folder,
          level: 'L$i',
          path: 'src/data/stories/l$i',
          subtitle: 'Magic English Buddy',
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listCefrLevels() async {
    final int n = cachedCefrCount();
    final String note = n == 0 ? '尚未导入 CSV' : '已缓存 $n 篇';
    return <ReadingCatalogEntry>[
      for (final String level in <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2'])
        ReadingCatalogEntry(
          id: 'cefr:$level',
          title: level,
          kind: ReadingCatalogEntryKind.folder,
          level: level,
          path: level,
          subtitle: note,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listStandardEbooksRoot() async {
    return const <ReadingCatalogEntry>[
      ReadingCatalogEntry(
        id: 'se:featured',
        title: '经典精选',
        kind: ReadingCatalogEntryKind.folder,
        path: 'featured',
        subtitle: '可直接下载 EPUB',
      ),
      ReadingCatalogEntry(
        id: 'se:new',
        title: '最新上架',
        kind: ReadingCatalogEntryKind.folder,
        path: 'new',
        subtitle: '来自 Atom new-releases',
      ),
      ReadingCatalogEntry(
        id: 'se:browse',
        title: '全部书目',
        kind: ReadingCatalogEntryKind.folder,
        path: 'browse:1',
        subtitle: '公开目录，每页 48 本',
      ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listGithubTxtDir({
    required String apiBase,
    required String path,
    required String idPrefix,
    required String Function(String path) levelFromPath,
  }) async {
    final String url =
        '$apiBase/${path.split('/').map(Uri.encodeComponent).join('/')}';
    final Response<dynamic> response = await _dio.get<dynamic>(
      url,
      options: Options(
        headers: const <String, String>{
          'Accept': 'application/vnd.github+json',
        },
      ),
    );
    final Object? data = response.data;
    if (data is! List) return const <ReadingCatalogEntry>[];
    final List<ReadingCatalogEntry> out = <ReadingCatalogEntry>[];
    final String level = levelFromPath(path);
    for (final Object? item in data) {
      if (item is! Map) continue;
      final Map<String, dynamic> map = Map<String, dynamic>.from(item);
      final String name = '${map['name'] ?? ''}';
      final String itemPath = '${map['path'] ?? ''}';
      final String type = '${map['type'] ?? ''}';
      if (type != 'file' || !name.toLowerCase().endsWith('.txt')) continue;
      final String title = name.replaceAll(
        RegExp(r'\.txt$', caseSensitive: false),
        '',
      );
      out.add(
        ReadingCatalogEntry(
          id: '$idPrefix:$itemPath',
          title: title,
          kind: ReadingCatalogEntryKind.article,
          level: level,
          path: itemPath,
          downloadUrl: '${map['download_url'] ?? ''}'.isEmpty
              ? null
              : '${map['download_url']}',
          sizeBytes: (map['size'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    out.sort(
      (ReadingCatalogEntry a, ReadingCatalogEntry b) =>
          a.title.compareTo(b.title),
    );
    return out;
  }

  Future<List<ReadingCatalogEntry>> _listMagicStories(String path) async {
    final String url =
        '$_magicApi/${path.split('/').map(Uri.encodeComponent).join('/')}';
    final Response<dynamic> response = await _dio.get<dynamic>(
      url,
      options: Options(
        headers: const <String, String>{
          'Accept': 'application/vnd.github+json',
        },
      ),
    );
    final Object? data = response.data;
    if (data is! List) return const <ReadingCatalogEntry>[];
    final List<ReadingCatalogEntry> out = <ReadingCatalogEntry>[];
    for (final Object? item in data) {
      if (item is! Map) continue;
      final Map<String, dynamic> map = Map<String, dynamic>.from(item);
      final String name = '${map['name'] ?? ''}';
      final String itemPath = '${map['path'] ?? ''}';
      if ('${map['type']}' != 'file') continue;
      // Text story index only — never pull Magicaudio / video into the app.
      final String lower = name.toLowerCase();
      if (lower.endsWith('.mp3') ||
          lower.endsWith('.mp4') ||
          lower.endsWith('.m4a') ||
          lower.endsWith('.wav') ||
          lower.endsWith('.webm') ||
          lower.endsWith('.ogg')) {
        continue;
      }
      if (!name.endsWith('.ts') && !name.endsWith('.json')) continue;
      if (name == 'index.ts') {
        final String dl = '${map['download_url'] ?? ''}'.trim();
        if (dl.isEmpty) continue;
        final String raw = await _getString(dl);
        out.addAll(parseMagicStoriesIndex(raw, path: itemPath));
      }
    }
    return out;
  }

  Future<List<ReadingCatalogEntry>> _listCefrByLevel(String level) async {
    final List<Map<String, String>> items = _loadCefrCache();
    final String want = level.toUpperCase();
    return <ReadingCatalogEntry>[
      for (final Map<String, String> item in items)
        if ((item['level'] ?? '').toUpperCase() == want)
          ReadingCatalogEntry(
            id: item['id'] ?? '',
            title: item['title'] ?? '',
            kind: ReadingCatalogEntryKind.article,
            level: want,
            path: item['id'] ?? '',
            subtitle: _preview(item['text'] ?? ''),
          ),
    ];
  }

  Future<List<ReadingCatalogEntry>> listStarterEntries() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      '${_apiBaseUrl}api/reading/starter',
    );
    final Object? data = response.data;
    if (data is! Map) return const <ReadingCatalogEntry>[];
    final Object? docs = data['documents'];
    if (docs is! List) return const <ReadingCatalogEntry>[];
    return <ReadingCatalogEntry>[
      for (final Object? item in docs)
        if (item is Map)
          ReadingCatalogEntry(
            id: '${item['id'] ?? ''}',
            title: '${item['title'] ?? ''}',
            kind: ReadingCatalogEntryKind.article,
            level: '${item['level'] ?? 'A1'}',
            path: '${item['id'] ?? ''}',
            subtitle: '${item['sourceLabel'] ?? '入门短文'}',
          ),
    ].where((ReadingCatalogEntry e) => e.id.isNotEmpty).toList(growable: false);
  }

  Future<ReadingDoc> downloadStarter(String docId) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      '${_apiBaseUrl}api/reading/starter',
    );
    final Object? data = response.data;
    if (data is! Map) throw StateError('入门短文接口无效');
    final Object? docs = data['documents'];
    if (docs is! List) throw StateError('入门短文列表为空');
    for (final Object? item in docs) {
      if (item is! Map) continue;
      if ('${item['id']}' != docId) continue;
      return ReadingDoc.fromJson(Map<String, dynamic>.from(item));
    }
    throw StateError('未找到入门短文 $docId');
  }

  List<ReadingCatalogEntry> _listStandardEbooksFeatured() {
    return <ReadingCatalogEntry>[
      for (final ({String path, String title, String titleZh, String author})
          book
          in kStandardEbooksFeatured)
        if (isChinaPublicDomainStandardEbook(
          path: book.path,
          author: book.author,
          title: book.title,
        ))
          ReadingCatalogEntry(
            id: 'se:${book.path}',
            title: book.title,
            titleZh: book.titleZh,
            kind: ReadingCatalogEntryKind.ebook,
            subtitle: book.author,
            path: book.path,
            level: 'B1',
            downloadUrl: _standardEbooksEpubUrl(book.path),
            externalUrl: 'https://standardebooks.org/ebooks/${book.path}',
          ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listStandardEbooksNew() async {
    final String xml = await _getString(_seAtom);
    final List<ReadingCatalogEntry> out = <ReadingCatalogEntry>[];
    final RegExp entryRe = RegExp(r'<entry>(.*?)</entry>', dotAll: true);
    for (final RegExpMatch m in entryRe.allMatches(xml)) {
      final String body = m.group(1) ?? '';
      final String title =
          RegExp(r'<title[^>]*>([^<]+)</title>').firstMatch(body)?.group(1) ??
          '';
      final String? epub = RegExp(
        r'href="(https://standardebooks\.org/ebooks/[^"]+\.epub[^"]*)"',
      ).firstMatch(body)?.group(1);
      if (title.isEmpty || epub == null) continue;
      if (epub.contains('_advanced') || epub.contains('kepub')) continue;
      final String path = _pathFromSeEpub(epub);
      if (!isChinaPublicDomainStandardEbook(path: path, title: title)) {
        continue;
      }
      out.add(
        ReadingCatalogEntry(
          id: 'se-new:$path',
          title: title,
          titleZh: readingTitleZhFor(title) ?? '',
          kind: ReadingCatalogEntryKind.ebook,
          path: path,
          downloadUrl: epub.split('?').first,
          externalUrl: path.isEmpty
              ? null
              : 'https://standardebooks.org/ebooks/$path',
          subtitle: 'New release',
        ),
      );
    }
    return out;
  }

  Future<List<ReadingCatalogEntry>> _listStandardEbooksBrowse(
    String path,
  ) async {
    final int page = int.tryParse(path.split(':').last) ?? 1;
    final String html = await _getString(standardEbooksBrowseUrl(page));
    final StandardEbooksBrowse parsed = parseStandardEbooksBrowsePage(html);
    final List<ReadingCatalogEntry> out = <ReadingCatalogEntry>[];
    if (page > 1) {
      out.add(
        ReadingCatalogEntry(
          id: 'se:browse:${page - 1}',
          title: '上一页',
          kind: ReadingCatalogEntryKind.folder,
          path: 'browse:${page - 1}',
          subtitle: '第 ${page - 1} / ${parsed.lastPage} 页',
        ),
      );
    }
    for (final StandardEbookRef book in parsed.books) {
      if (!isChinaPublicDomainStandardEbook(
        path: book.path,
        author: book.author,
        title: book.title,
      )) {
        continue;
      }
      out.add(
        ReadingCatalogEntry(
          id: 'se:${book.path}',
          title: book.title,
          titleZh: readingTitleZhFor(book.title) ?? '',
          kind: ReadingCatalogEntryKind.ebook,
          subtitle: book.author,
          path: book.path,
          downloadUrl: _standardEbooksEpubUrl(book.path),
          externalUrl: 'https://standardebooks.org/ebooks/${book.path}',
        ),
      );
    }
    if (page < parsed.lastPage) {
      out.add(
        ReadingCatalogEntry(
          id: 'se:browse:${page + 1}',
          title: '下一页',
          kind: ReadingCatalogEntryKind.folder,
          path: 'browse:${page + 1}',
          subtitle: '第 ${page + 1} / ${parsed.lastPage} 页',
        ),
      );
    }
    return out;
  }

  Future<List<ReadingCatalogEntry>> _listBookDash() async {
    final String raw = await _getString(kBookDashTreeUrl);
    return <ReadingCatalogEntry>[
      for (final BookDashRef book in parseBookDashTree(raw))
        ReadingCatalogEntry(
          id: 'bd:${book.slug}',
          title: book.title,
          kind: ReadingCatalogEntryKind.article,
          level: 'A1',
          path: book.slug,
          subtitle: 'Book Dash · CC BY 4.0',
          externalUrl: bookDashPageUrl(book.slug),
          downloadUrl: bookDashRawUrl(book.slug),
        ),
    ];
  }

  List<ReadingCatalogEntry> _listVoaSections() {
    return <ReadingCatalogEntry>[
      for (final VoaSection section in kVoaLearningSections)
        ReadingCatalogEntry(
          id: 'voa:${section.id}',
          title: section.title,
          kind: ReadingCatalogEntryKind.folder,
          level: section.level,
          path: section.feedPath,
          subtitle: section.level,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listVoaFeed(String feedPath) async {
    final int index = kVoaLearningSections.indexWhere(
      (VoaSection section) => section.feedPath == feedPath,
    );
    if (index < 0) throw StateError('未知的 VOA 栏目');
    final VoaSection section = kVoaLearningSections[index];
    final String xml = await _getString(
      'https://learningenglish.voanews.com$feedPath',
    );
    return <ReadingCatalogEntry>[
      for (final VoaFeedItem item in parseVoaRss(xml))
        ReadingCatalogEntry(
          id: 'voa:${section.id}:${item.id}',
          title: item.title,
          kind: ReadingCatalogEntryKind.article,
          level: section.level,
          path: Uri.parse(item.url).path,
          subtitle: item.summary.isEmpty ? section.title : item.summary,
          downloadUrl: item.url,
          externalUrl: item.url,
        ),
    ];
  }

  Future<ReadingDoc> _downloadBookDash(ReadingCatalogEntry entry) async {
    final String slug = entry.path.trim();
    if (!RegExp(r'^[a-z0-9-]+$').hasMatch(slug)) {
      throw StateError('无效的 Book Dash 书目');
    }
    final BookDashText story = parseBookDashMarkdown(
      await _getString(bookDashRawUrl(slug)),
    );
    if (story.body.trim().length < 40) {
      throw StateError('这本还没有可阅读的英文正文');
    }
    Map<String, String> credits = const <String, String>{};
    try {
      credits = parseBookDashCredits(await _getString(bookDashPageUrl(slug)));
    } catch (_) {
      credits = const <String, String>{};
    }
    final String credit = bookDashAttribution(slug: slug, credits: credits);
    final String title = story.title.isEmpty ? entry.title : story.title;
    final String zh = readingTitleZhFor(title, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: 'A1',
      plainText: '${story.body.trim()}\n\n$credit',
      sourceLabel: 'Book Dash',
      courseTitle: 'Book Dash · CC BY 4.0',
      episodeTitle: credits.values.join(' · '),
      createdAt: DateTime.now(),
    );
  }

  Future<ReadingDoc> _downloadVoa(ReadingCatalogEntry entry) async {
    final String url = (entry.downloadUrl ?? '').trim();
    final Uri? uri = Uri.tryParse(url);
    if (uri == null ||
        uri.host != 'learningenglish.voanews.com' ||
        !RegExp(r'^/a/(?:[a-z0-9-]+/)?\d+\.html$').hasMatch(uri.path)) {
      throw StateError('无效的 VOA 文章地址');
    }
    final VoaArticle article = parseVoaArticle(await _getString(url));
    if (article.wireService) {
      throw StateError('这篇不是 VOA 自有稿');
    }
    if (article.text.trim().length < 80) {
      throw StateError('没能从页面提取正文');
    }
    final String title = article.title.isEmpty ? entry.title : article.title;
    final String zh = readingTitleZhFor(title, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: entry.level,
      plainText: '${article.text.trim()}\n\n$kVoaCredit',
      sourceLabel: 'VOA Learning English',
      courseTitle: 'VOA Learning English · learningenglish.voanews.com',
      episodeTitle: entry.subtitle,
      createdAt: DateTime.now(),
    );
  }

  Future<ReadingDoc> _downloadPlainText({
    required ReadingCatalogEntry entry,
    required String sourceLabel,
    required String disclaimer,
  }) async {
    final String url =
        entry.downloadUrl ??
        'https://raw.githubusercontent.com/nishkalavallabhi/OneStopEnglishCorpus/master/${entry.path.split('/').map(Uri.encodeComponent).join('/')}';
    final String text = (await _getString(url)).trim();
    if (text.isEmpty) throw StateError('正文为空');
    final String zh =
        readingTitleZhFor(entry.title, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(entry.title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: entry.level,
      plainText: text,
      sourceLabel: sourceLabel,
      courseTitle: disclaimer,
      createdAt: DateTime.now(),
    );
  }

  Future<ReadingDoc> _downloadMagicStory(ReadingCatalogEntry entry) async {
    String text = entry.subtitle.trim();
    if (text.length < 20) {
      final String rawPath = entry.path.split('#').first;
      final String url =
          'https://raw.githubusercontent.com/xckevin/magic-english-buddy/main/${rawPath.split('/').map(Uri.encodeComponent).join('/')}';
      final List<ReadingCatalogEntry> stories = parseMagicStoriesIndex(
        await _getString(url),
        path: rawPath,
      );
      text = stories
          .firstWhere(
            (ReadingCatalogEntry e) => e.id == entry.id,
            orElse: () => entry,
          )
          .subtitle
          .trim();
    }
    if (text.isEmpty) throw StateError('故事正文为空');
    final String zh =
        readingTitleZhFor(entry.title, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(entry.title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: entry.level,
      plainText: text,
      sourceLabel: 'Magic English Buddy',
      courseTitle: 'CC BY-NC-SA 4.0 · 非商用个人学习',
      createdAt: DateTime.now(),
    );
  }

  Future<ReadingDoc> _downloadCefrCached(ReadingCatalogEntry entry) async {
    final List<Map<String, String>> items = _loadCefrCache();
    final Map<String, String>? hit = items
        .cast<Map<String, String>?>()
        .firstWhere(
          (Map<String, String>? m) => m?['id'] == entry.id,
          orElse: () => null,
        );
    if (hit == null || (hit['text'] ?? '').trim().isEmpty) {
      throw StateError('请先导入 cefr_leveled_texts.csv');
    }
    final String rawTitle = hit['title'] ?? entry.title;
    final String zh = readingTitleZhFor(rawTitle, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(rawTitle, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: hit['level'] ?? entry.level,
      plainText: hit['text']!.trim(),
      sourceLabel: 'CEFR Levelled Texts',
      courseTitle: '来自 Kaggle CEFR Levelled English Texts · 个人学习',
      createdAt: DateTime.now(),
    );
  }

  Future<ReadingDoc> _downloadEpub({
    required ReadingCatalogEntry entry,
    required String sourceLabel,
    required String disclaimer,
  }) async {
    final String url = entry.downloadUrl ?? '';
    if (url.isEmpty) throw StateError('缺少 EPUB 下载地址');
    final Response<List<int>> response = await _dio.get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    final List<int>? data = response.data;
    if (data == null || data.isEmpty) throw StateError('EPUB 下载失败');
    final String text = parseEpubImport(Uint8List.fromList(data));
    if (text.trim().isEmpty) throw StateError('未能从 EPUB 提取正文');
    final String zh =
        readingTitleZhFor(entry.title, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(entry.title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: entry.level,
      plainText: text,
      sourceLabel: sourceLabel,
      courseTitle: disclaimer,
      episodeTitle: entry.subtitle,
      createdAt: DateTime.now(),
    );
  }

  /// Standard Ebooks site serves an HTML interstitial instead of the EPUB bytes
  /// to non-browser clients. Pull the public GitHub source zip and extract text.
  Future<ReadingDoc> _downloadStandardEbook(ReadingCatalogEntry entry) async {
    final List<String> slugs = _standardEbooksGithubSlugs(entry.path);
    if (slugs.isEmpty) {
      throw StateError('缺少 Standard Ebooks 路径');
    }
    Object? lastError;
    for (final String slug in slugs) {
      final String url =
          'https://github.com/standardebooks/$slug/archive/refs/heads/master.zip';
      // Server-side unzip first: illustrated editions ship 30–110 MB of art and
      // phones (and the API relay) time out on the raw archive.
      final String? apiText = await _standardEbookTextViaApi(url);
      if (apiText != null) {
        return _standardEbookDoc(entry, apiText);
      }
      try {
        final Response<List<int>> response = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            followRedirects: true,
            validateStatus: (int? code) =>
                code != null && code >= 200 && code < 400,
          ),
        );
        final List<int>? data = response.data;
        if (data == null || data.isEmpty) {
          throw StateError('空响应');
        }
        final String text = parseEpubImport(Uint8List.fromList(data));
        if (text.trim().isEmpty) {
          throw StateError('未能从源码包提取正文');
        }
        return _standardEbookDoc(entry, text);
      } catch (e) {
        lastError = e;
      }
    }
    throw StateError('Standard Ebooks 下载失败：$lastError');
  }

  Future<String?> _standardEbookTextViaApi(String zipUrl) async {
    try {
      final Response<String> response = await _dio.get<String>(
        '${_apiBaseUrl}api/reading/source-text',
        queryParameters: <String, dynamic>{'url': zipUrl},
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: true,
          receiveTimeout: const Duration(seconds: 120),
        ),
      );
      final String text = (response.data ?? '').trim();
      return text.length < 200 ? null : text;
    } catch (_) {
      return null;
    }
  }

  ReadingDoc _standardEbookDoc(ReadingCatalogEntry entry, String text) {
    final String zh =
        readingTitleZhFor(entry.title, titleZh: entry.titleZh) ?? '';
    final String? cover =
        featuredReadingCoverRelativeForTitle(entry.title) ??
        (entry.id == kDefaultWizardOfOzEntry.id
            ? kWizardOfOzCoverRelative
            : null);
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(entry.title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: entry.level,
      plainText: text,
      sourceLabel: 'Standard Ebooks',
      courseTitle: '公版文本 · Standard Ebooks 排版（CC0）。仅供个人学习。',
      episodeTitle: entry.subtitle,
      coverUrl: cover ?? '',
      createdAt: DateTime.now(),
    );
  }

  static List<String> _standardEbooksGithubSlugs(String path) {
    final List<String> parts = path
        .split('/')
        .map((String p) => p.trim())
        .where((String p) => p.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return const <String>[];
    final List<String> out = <String>[parts.join('_')];
    // Translator / illustrator segment is often not in the GitHub repo name.
    if (parts.length >= 3) {
      out.add(parts.take(2).join('_'));
    }
    return out.toSet().toList(growable: false);
  }

  List<Map<String, String>> _loadCefrCache() {
    if (!Hive.isBoxOpen('prefs')) return const <Map<String, String>>[];
    final String? raw = Hive.box<String>('prefs').get(_cefrCacheKey);
    if (raw == null || raw.isEmpty) return const <Map<String, String>>[];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return const <Map<String, String>>[];
      final Object? items = decoded['items'];
      if (items is! List) return const <Map<String, String>>[];
      return <Map<String, String>>[
        for (final Object? item in items)
          if (item is Map)
            <String, String>{
              'id': '${item['id'] ?? ''}',
              'title': '${item['title'] ?? ''}',
              'level': '${item['level'] ?? ''}',
              'text': '${item['text'] ?? ''}',
            },
      ];
    } catch (_) {
      return const <Map<String, String>>[];
    }
  }

  List<ReadingCatalogEntry> _listLicensedSections(
    List<LicensedSection> sections,
    String prefix,
  ) {
    return <ReadingCatalogEntry>[
      for (final LicensedSection section in sections)
        ReadingCatalogEntry(
          id: '$prefix:${section.id}',
          title: section.title,
          kind: ReadingCatalogEntryKind.folder,
          level: section.level,
          path: section.path,
          subtitle: section.subtitle,
          externalUrl: section.path.startsWith('https://')
              ? section.path
              : null,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listLit2GoBooks() async {
    final String html = await _getString(kLit2GoBooksUrl);
    final List<Lit2GoBookRef> books = parseLit2GoBooksPage(html);
    return <ReadingCatalogEntry>[
      for (final Lit2GoBookRef book in books.take(80))
        ReadingCatalogEntry(
          id: 'lit2go:${book.id}',
          title: book.title,
          kind: ReadingCatalogEntryKind.ebook,
          level: 'B1',
          path: book.url,
          subtitle: 'Lit2Go · USF',
          downloadUrl: book.url,
          externalUrl: book.url,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listFreeKidsPosts() async {
    final String raw = await _getString(kFreeKidsWpPostsUrl);
    final List<FreeKidsPost> posts = parseFreeKidsWpPostsJson(raw);
    return <ReadingCatalogEntry>[
      for (final FreeKidsPost post in posts)
        ReadingCatalogEntry(
          id: 'fkb:${post.id}',
          title: post.title,
          kind: ReadingCatalogEntryKind.article,
          level: 'A1',
          path: post.url,
          subtitle: _preview(post.text),
          downloadUrl: post.url,
          externalUrl: post.url,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listNewsInLevelsFeed(String levelPath) async {
    final String xml = await _getString(kNewsInLevelsFeedUrl);
    final List<NewsInLevelsItem> items = parseNewsInLevelsRss(
      xml,
      levelFilter: levelPath,
    );
    final String levelLabel = switch (levelPath) {
      'level-1' => 'A1',
      'level-2' => 'A2',
      'level-3' => 'B1',
      _ => 'A2',
    };
    return <ReadingCatalogEntry>[
      for (final NewsInLevelsItem item in items)
        ReadingCatalogEntry(
          id: 'nil:${item.id}',
          title: item.title,
          kind: ReadingCatalogEntryKind.article,
          level: levelLabel,
          path: item.url,
          subtitle: 'News in Levels · ${item.level}',
          downloadUrl: item.url,
          externalUrl: item.url,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listBbcFeature(String featureUrl) async {
    final String html = await _getString(featureUrl);
    final List<String> links = parseBbcFeatureLinks(html);
    return <ReadingCatalogEntry>[
      for (final String url in links.take(40))
        ReadingCatalogEntry(
          id: 'bbc:${url.hashCode.abs()}',
          title: Uri.parse(url).pathSegments.isNotEmpty
              ? Uri.parse(url).pathSegments.last.replaceAll('-', ' ')
              : 'BBC lesson',
          kind: ReadingCatalogEntryKind.article,
          level: 'B1',
          path: url,
          subtitle: 'BBC Learning English',
          downloadUrl: url,
          externalUrl: url,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listOpenStaxBooks() async {
    final String raw = await _getString(kOpenStaxBooksApiUrl);
    final List<OpenStaxBookRef> books = parseOpenStaxBooksJson(raw);
    return <ReadingCatalogEntry>[
      for (final OpenStaxBookRef book in books)
        ReadingCatalogEntry(
          id: 'osx:${book.id}',
          title: book.title,
          kind: ReadingCatalogEntryKind.ebook,
          level: 'B2',
          path: book.url,
          subtitle: book.subtitle.isEmpty ? 'OpenStax · CC BY' : book.subtitle,
          downloadUrl: book.url,
          externalUrl: book.url,
        ),
    ];
  }

  Future<List<ReadingCatalogEntry>> _listHtmlFeatureLinks(
    String pageUrl, {
    required String idPrefix,
    required String level,
  }) async {
    final String html = await _getString(pageUrl);
    final RegExp re = RegExp(
      r'href="(https?://[^"]+)"[^>]*>([^<]{3,100})</a>',
      caseSensitive: false,
    );
    final Map<String, ReadingCatalogEntry> byUrl =
        <String, ReadingCatalogEntry>{};
    final Uri base = Uri.parse(pageUrl);
    for (final RegExpMatch m in re.allMatches(html)) {
      final String href = (m.group(1) ?? '').trim();
      final String title = decodeHtmlEntities(
        (m.group(2) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim(),
      );
      if (href.isEmpty || title.isEmpty) continue;
      final Uri? resolved = Uri.tryParse(href);
      if (resolved == null || !resolved.hasScheme) continue;
      if (resolved.host != base.host &&
          !resolved.host.endsWith('.${base.host}') &&
          !base.host.endsWith('.${resolved.host}')) {
        continue;
      }
      if (title.toLowerCase().contains('login') ||
          title.toLowerCase().contains('sign up')) {
        continue;
      }
      byUrl.putIfAbsent(
        resolved.toString(),
        () => ReadingCatalogEntry(
          id: '$idPrefix:${resolved.hashCode.abs()}',
          title: title,
          kind: ReadingCatalogEntryKind.article,
          level: level,
          path: resolved.toString(),
          subtitle: base.host,
          downloadUrl: resolved.toString(),
          externalUrl: resolved.toString(),
        ),
      );
      if (byUrl.length >= 40) break;
    }
    return byUrl.values.toList(growable: false);
  }

  Future<ReadingDoc> _downloadLit2Go(ReadingCatalogEntry entry) async {
    final String bookUrl = (entry.downloadUrl ?? entry.path).trim();
    if (!bookUrl.startsWith('https://etc.usf.edu/lit2go/')) {
      throw StateError('无效的 Lit2Go 地址');
    }
    final String bookHtml = await _getString(bookUrl);
    final List<String> chapters = parseLit2GoChapterUrls(bookHtml);
    if (chapters.isEmpty) {
      final String alone = parseLit2GoChapterText(bookHtml);
      if (alone.length < 80) throw StateError('没能提取 Lit2Go 正文');
      return _licensedDoc(
        entry: entry,
        text: alone,
        sourceLabel: 'Lit2Go',
        courseTitle: '已获授权 · etc.usf.edu/lit2go',
      );
    }
    final StringBuffer buf = StringBuffer();
    for (final String chapterUrl in chapters.take(48)) {
      final String chapterHtml = await _getString(chapterUrl);
      final String text = parseLit2GoChapterText(chapterHtml);
      if (text.isEmpty) continue;
      if (buf.isNotEmpty) buf.writeln('\n\n');
      buf.write(text);
    }
    final String plain = buf.toString().trim();
    if (plain.length < 80) throw StateError('没能提取 Lit2Go 正文');
    return _licensedDoc(
      entry: entry,
      text: plain,
      sourceLabel: 'Lit2Go',
      courseTitle: '已获授权 · etc.usf.edu/lit2go',
    );
  }

  Future<ReadingDoc> _downloadFreeKids(ReadingCatalogEntry entry) async {
    final String url = (entry.downloadUrl ?? entry.path).trim();
    if (!url.contains('freekidsbooks.org')) {
      throw StateError('无效的 Free Kids Books 地址');
    }
    // Prefer cached excerpt from list; else fetch page.
    String text = entry.subtitle.trim();
    if (text.length < 80 || text.endsWith('…')) {
      final String html = await _getString(url);
      text = freeKidsPostPlainText(html);
    }
    if (text.length < 60) throw StateError('没能提取 Free Kids Books 正文');
    return _licensedDoc(
      entry: entry,
      text: text,
      sourceLabel: 'Free Kids Books',
      courseTitle: '已获授权 · freekidsbooks.org',
      level: 'A1',
    );
  }

  Future<ReadingDoc> _downloadNewsInLevels(ReadingCatalogEntry entry) async {
    final String url = (entry.downloadUrl ?? entry.path).trim();
    if (!url.contains('newsinlevels.com')) {
      throw StateError('无效的 News in Levels 地址');
    }
    final String text = parseNewsInLevelsArticle(await _getString(url));
    if (text.length < 80) throw StateError('没能提取 News in Levels 正文');
    return _licensedDoc(
      entry: entry,
      text: text,
      sourceLabel: 'News in Levels',
      courseTitle: '已获授权 · newsinlevels.com',
    );
  }

  Future<ReadingDoc> _downloadBbcLesson(ReadingCatalogEntry entry) async {
    final String url = (entry.downloadUrl ?? entry.path).trim();
    if (!url.contains('bbc.co.uk/learningenglish')) {
      throw StateError('无效的 BBC Learning English 地址');
    }
    final String text = parseBbcLessonText(await _getString(url));
    if (text.length < 80) throw StateError('没能提取 BBC 课文正文');
    return _licensedDoc(
      entry: entry,
      text: text,
      sourceLabel: 'BBC Learning English',
      courseTitle: '已获授权 · bbc.co.uk/learningenglish',
    );
  }

  Future<ReadingDoc> _downloadOpenStaxBlurb(ReadingCatalogEntry entry) async {
    final String url = (entry.downloadUrl ?? entry.path).trim();
    if (!url.contains('openstax.org')) {
      throw StateError('无效的 OpenStax 地址');
    }
    final String html = await _getString(url);
    final String text = freeKidsPostPlainText(html);
    if (text.length < 80) {
      throw StateError('这本教材请在站点阅读全文；简介提取失败');
    }
    return _licensedDoc(
      entry: entry,
      text: text,
      sourceLabel: 'OpenStax',
      courseTitle: '已获授权 · openstax.org · CC BY',
      level: 'B2',
    );
  }

  Future<ReadingDoc> _downloadLicensedHtmlPage({
    required ReadingCatalogEntry entry,
    required String sourceLabel,
  }) async {
    final String url = (entry.downloadUrl ?? entry.externalUrl ?? entry.path)
        .trim();
    if (!url.startsWith('https://')) {
      throw StateError('缺少可下载地址');
    }
    final String text = freeKidsPostPlainText(await _getString(url));
    if (text.length < 80) {
      throw StateError('没能从页面提取可读正文，可点右上角打开原站');
    }
    return _licensedDoc(
      entry: entry,
      text: text,
      sourceLabel: sourceLabel,
      courseTitle: '已获授权 · $sourceLabel',
    );
  }

  ReadingDoc _licensedDoc({
    required ReadingCatalogEntry entry,
    required String text,
    required String sourceLabel,
    required String courseTitle,
    String? level,
  }) {
    final String zh =
        readingTitleZhFor(entry.title, titleZh: entry.titleZh) ?? '';
    return ReadingDoc(
      id: entry.stableDocId,
      title: readingDisplayTitle(entry.title, titleZh: zh),
      titleZh: zh,
      sourceType: ReadingSourceType.catalog,
      level: level ?? entry.level,
      plainText: text.trim(),
      sourceLabel: sourceLabel,
      courseTitle: courseTitle,
      episodeTitle: entry.subtitle,
      createdAt: DateTime.now(),
    );
  }

  Future<String> _getString(String url) async {
    final Response<String> response = await _dio.get<String>(
      url,
      options: Options(responseType: ResponseType.plain),
    );
    return response.data ?? '';
  }

  static bool _shouldProxyReadingSource(String host) {
    const Set<String> exact = <String>{
      'api.github.com',
      'raw.githubusercontent.com',
      'standardebooks.org',
      'github.com',
      'codeload.github.com',
      'bookdash.org',
      'www.bookdash.org',
      'learningenglish.voanews.com',
      'etc.usf.edu',
      'freekidsbooks.org',
      'www.freekidsbooks.org',
      'newsinlevels.com',
      'www.newsinlevels.com',
      'bbc.co.uk',
      'www.bbc.co.uk',
      'openstax.org',
      'libretexts.org',
      'www.libretexts.org',
      'human.libretexts.org',
      'socialsci.libretexts.org',
      'biz.libretexts.org',
      'k12.libretexts.org',
      'childrenslibrary.org',
      'www.childrenslibrary.org',
      'eslreading.org',
      'www.eslreading.org',
      'eslfast.com',
      'www.eslfast.com',
      'commonlit.org',
      'www.commonlit.org',
    };
    return exact.contains(host);
  }

  static String _onestopLevel(String path) {
    if (path.contains('Ele')) return 'Ele';
    if (path.contains('Int')) return 'Int';
    if (path.contains('Adv')) return 'Adv';
    return '';
  }

  static String _standardEbooksEpubUrl(String path) {
    final String slug = path.replaceAll('/', '_');
    // Prefer GitHub source zip — standardebooks.org returns HTML to app clients.
    return 'https://github.com/standardebooks/$slug/archive/refs/heads/master.zip';
  }

  static String _pathFromSeEpub(String epubUrl) {
    final Match? m = RegExp(
      r'standardebooks\.org/ebooks/(.+?)/downloads/',
    ).firstMatch(epubUrl);
    return m?.group(1) ?? '';
  }

  static String _preview(String text) {
    final String t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length <= 80) return t;
    return '${t.substring(0, 80)}…';
  }

  static String _cefrTitle(String text, String label, int index) {
    final String preview = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final String head = preview.length <= 42
        ? preview
        : '${preview.substring(0, 42)}…';
    return 'CEFR $label · #$index · $head';
  }
}

List<ReadingCatalogEntry> parseCefrLeveledCsv(String raw) {
  final List<({String text, String label})> rows = _parseCefrRows(raw);
  return <ReadingCatalogEntry>[
    for (int i = 0; i < rows.length; i++)
      ReadingCatalogEntry(
        id: 'cefr_${rows[i].label.toLowerCase()}_${i + 1}',
        title: ReadingCatalogClient._cefrTitle(
          rows[i].text,
          rows[i].label,
          i + 1,
        ),
        kind: ReadingCatalogEntryKind.article,
        level: rows[i].label.toUpperCase(),
        subtitle: ReadingCatalogClient._preview(rows[i].text),
        path: 'cefr_${rows[i].label.toLowerCase()}_${i + 1}',
      ),
  ];
}

List<({String text, String label})> _parseCefrRows(String raw) {
  final List<List<String>> table = _parseCsv(raw);
  if (table.isEmpty) return const <({String text, String label})>[];
  final List<String> header = table.first
      .map((String c) => c.trim().toLowerCase())
      .toList();
  int textCol = header.indexOf('text');
  int labelCol = header.indexOf('label');
  if (labelCol < 0) labelCol = header.indexOf('level');
  if (textCol < 0) textCol = 0;
  if (labelCol < 0) labelCol = header.length > 1 ? 1 : 0;
  final List<({String text, String label})> out =
      <({String text, String label})>[];
  for (int i = 1; i < table.length; i++) {
    final List<String> row = table[i];
    if (row.length <= textCol || row.length <= labelCol) continue;
    final String text = row[textCol].trim();
    final String label = row[labelCol].trim().toUpperCase();
    if (text.isEmpty || label.isEmpty) continue;
    out.add((text: text, label: label));
  }
  return out;
}

List<List<String>> _parseCsv(String raw) {
  final List<List<String>> rows = <List<String>>[];
  final List<String> current = <String>[];
  final StringBuffer cell = StringBuffer();
  bool inQuotes = false;
  for (int i = 0; i < raw.length; i++) {
    final String ch = raw[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < raw.length && raw[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      current.add(cell.toString());
      cell.clear();
    } else if (ch == '\n') {
      current.add(cell.toString());
      cell.clear();
      if (current.any((String c) => c.trim().isNotEmpty)) {
        rows.add(List<String>.from(current));
      }
      current.clear();
    } else if (ch != '\r') {
      cell.write(ch);
    }
  }
  current.add(cell.toString());
  if (current.any((String c) => c.trim().isNotEmpty)) {
    rows.add(current);
  }
  return rows;
}

/// Extract stories from Magic English Buddy `index.ts` story arrays.
///
/// Real files nest `words: [...]` inside each paragraph; a naive non-greedy
/// `content: [...]` regex stops at the first nested `]`, so we walk brackets.
List<ReadingCatalogEntry> parseMagicStoriesIndex(
  String raw, {
  required String path,
}) {
  final String level =
      RegExp(r'/l(\d+)', caseSensitive: false).firstMatch(path)?.group(1) ?? '';
  final List<ReadingCatalogEntry> out = <ReadingCatalogEntry>[];
  // Stories have `level: N` right after id; quiz items use `type:` instead.
  // Without that anchor, `id: '…_q1' … title:` would skip into the next story.
  final RegExp storyRe = RegExp(
    r"id:\s*'([^']+)'\s*,\s*level:\s*\d+[\s\S]*?title:\s*'((?:\\'|[^'])*)'[\s\S]*?content:\s*\[",
  );
  final RegExp quizIdRe = RegExp(r'_q\d+$');
  for (final RegExpMatch m in storyRe.allMatches(raw)) {
    final String id = m.group(1) ?? '';
    if (id.isEmpty || quizIdRe.hasMatch(id)) continue;
    final String title = (m.group(2) ?? '').replaceAll(r"\'", "'");
    final int openIdx = m.end - 1; // points at '['
    final String contentBlock = _extractBalancedBracketBlock(raw, openIdx);
    if (contentBlock.isEmpty) continue;
    final List<String> paras = <String>[];
    for (final RegExpMatch tm in RegExp(
      r"text:\s*'((?:\\'|[^'])*)'",
    ).allMatches(contentBlock)) {
      paras.add((tm.group(1) ?? '').replaceAll(r"\'", "'"));
    }
    if (title.isEmpty || paras.isEmpty) continue;
    final String text = paras.join(' ');
    out.add(
      ReadingCatalogEntry(
        id: 'magic:$id',
        title: title,
        kind: ReadingCatalogEntryKind.article,
        level: level.isEmpty ? '' : 'L$level',
        path: '$path#$id',
        subtitle: text, // full text for download without second parse
      ),
    );
  }
  return out;
}

/// Returns the interior of a `[...]` block starting at [openIndex].
String _extractBalancedBracketBlock(String source, int openIndex) {
  if (openIndex < 0 ||
      openIndex >= source.length ||
      source.codeUnitAt(openIndex) != 0x5B /* [ */ ) {
    return '';
  }
  int depth = 0;
  for (int i = openIndex; i < source.length; i++) {
    final int cu = source.codeUnitAt(i);
    if (cu == 0x5B) {
      depth += 1;
    } else if (cu == 0x5D) {
      depth -= 1;
      if (depth == 0) {
        return source.substring(openIndex + 1, i);
      }
    }
  }
  return '';
}

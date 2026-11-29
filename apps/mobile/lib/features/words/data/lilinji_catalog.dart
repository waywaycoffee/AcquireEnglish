import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';
import '../domain/syllabus_book.dart';
import 'lilinji_xlsx_parser.dart';

/// Attribution for downloads from https://github.com/lilinji/English (CC BY-NC-SA 4.0).
const String kLilinjiSourceDisclaimer =
    '来源：English Vocabulary Vault（lilinji/English，CC BY-NC-SA 4.0）。'
    '仅供个人学习，请勿商用再分发。';

/// Top-level categories from https://github.com/lilinji/English
///
/// Priority order: K12 → exams → NCE / Cambridge → college / abroad / career.
const List<LilinjiCategory> kLilinjiCategories = <LilinjiCategory>[
  LilinjiCategory(
    path: '1.全国各大教材版本中小学同步',
    title: '中小学教材同步',
    tag: 'K12',
  ),
  LilinjiCategory(path: '2.中考', title: '中考', tag: 'ZK'),
  LilinjiCategory(path: '2.高考', title: '高考', tag: 'GK'),
  LilinjiCategory(
    path: '__curated__/cambridge',
    title: '剑桥 KET·PET·FCE',
    tag: 'CAMBRIDGE',
    curatedEntries: kCambridgeCuratedBooks,
  ),
  LilinjiCategory(path: '8.新概念英语', title: '新概念英语', tag: 'NCE'),
  LilinjiCategory(path: '8.国际英语', title: '国际英语教材', tag: 'INTL'),
  LilinjiCategory(path: '3.大学英语', title: '大学英语', tag: 'COLLEGE'),
  LilinjiCategory(path: '3.四级', title: '四级 CET-4', tag: 'CET4'),
  LilinjiCategory(path: '3.专四', title: '专四 TEM-4', tag: 'TEM4'),
  LilinjiCategory(path: '4.六级', title: '六级 CET-6', tag: 'CET6'),
  LilinjiCategory(path: '4.专八', title: '专八 TEM-8', tag: 'TEM8'),
  LilinjiCategory(path: '5.考研', title: '考研', tag: 'KY'),
  LilinjiCategory(path: '6.研究生', title: '研究生', tag: 'GRAD'),
  LilinjiCategory(path: '6.考博', title: '考博', tag: 'PHD'),
  LilinjiCategory(path: '7.雅思', title: '雅思 IELTS', tag: 'IELTS'),
  LilinjiCategory(path: '7.托福', title: '托福 TOEFL', tag: 'TOEFL'),
  LilinjiCategory(path: '8.商务英语', title: '商务英语', tag: 'BEC'),
  LilinjiCategory(path: '8.新世纪英专', title: '新世纪英专', tag: 'MAJOR'),
  LilinjiCategory(path: '9.扇贝英语（IT）', title: 'IT / 开发英语', tag: 'IT'),
  LilinjiCategory(path: '9.其他（更多）', title: '其他（GRE/SAT/GMAT 等）', tag: 'OTHER'),
];

/// Cambridge Young Learners / secondary exams live under「其他」 in the upstream repo.
const List<LilinjiCatalogEntry> kCambridgeCuratedBooks = <LilinjiCatalogEntry>[
  LilinjiCatalogEntry(
    name: 'KET核心词 巧记速练.xlsx',
    path: '9.其他（更多）/KET核心词 巧记速练.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '14天攻克KET核心词汇.xlsx',
    path: '9.其他（更多）/14天攻克KET核心词汇.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: 'PET核心词 巧记速练.xlsx',
    path: '9.其他（更多）/PET核心词 巧记速练.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '21天攻克PET核心词汇.xlsx',
    path: '9.其他（更多）/21天攻克PET核心词汇.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: 'FCE核心词 巧记速练.xlsx',
    path: '9.其他（更多）/FCE核心词 巧记速练.xlsx',
    kind: LilinjiEntryKind.book,
  ),
];

/// Vault folders already copied into the cloud syllabus catalog.
/// The shelf lists those books directly and does not also show「打开书架」.
const Set<String> kLilinjiCloudMirroredPaths = <String>{
  '1.全国各大教材版本中小学同步',
  '2.中考',
  '2.高考',
  '__curated__/cambridge',
  '3.大学英语',
  '3.四级',
  '3.专四',
  '4.六级',
  '4.专八',
  '5.考研',
  '6.研究生',
  '6.考博',
  '7.雅思',
  '7.托福',
  '8.商务英语',
  '8.国际英语',
  '8.新世纪英专',
  '8.新概念英语',
  '9.其他（更多）',
  '9.扇贝英语（IT）',
};

/// Root-shelf shortcuts for the books users ask for most.
const List<LilinjiCatalogEntry> kLilinjiFeaturedBooks = <LilinjiCatalogEntry>[
  ...kCambridgeCuratedBooks,
  LilinjiCatalogEntry(
    name: '新概念英语第一册（新版）.xlsx',
    path: '8.新概念英语/新概念英语第一册（新版）.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '新概念英语第二册（新版）.xlsx',
    path: '8.新概念英语/新概念英语第二册（新版）.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '新概念英语第三册（新版）.xlsx',
    path: '8.新概念英语/新概念英语第三册（新版）.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '新概念英语第四册（新版）.xlsx',
    path: '8.新概念英语/新概念英语第四册（新版）.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '初中英语大纲词汇.xlsx',
    path: '2.中考/初中英语大纲词汇.xlsx',
    kind: LilinjiEntryKind.book,
  ),
  LilinjiCatalogEntry(
    name: '人教版',
    path: '1.全国各大教材版本中小学同步/人教版',
    kind: LilinjiEntryKind.folder,
  ),
  LilinjiCatalogEntry(
    name: '外研版',
    path: '1.全国各大教材版本中小学同步/外研版',
    kind: LilinjiEntryKind.folder,
  ),
  LilinjiCatalogEntry(
    name: '牛津版',
    path: '1.全国各大教材版本中小学同步/牛津版',
    kind: LilinjiEntryKind.folder,
  ),
];

class LilinjiCategory {
  const LilinjiCategory({
    required this.path,
    required this.title,
    required this.tag,
    this.curatedEntries,
  });

  final String path;
  final String title;
  final String tag;

  /// When set, [LilinjiCatalogClient.listPath] returns these without GitHub API.
  final List<LilinjiCatalogEntry>? curatedEntries;

  bool get isCurated => curatedEntries != null;
}

enum LilinjiEntryKind { folder, book }

class LilinjiCatalogEntry {
  const LilinjiCatalogEntry({
    required this.name,
    required this.path,
    required this.kind,
    this.sizeBytes = 0,
    this.downloadUrl,
  });

  final String name;
  final String path;
  final LilinjiEntryKind kind;
  final int sizeBytes;
  final String? downloadUrl;

  String get displayTitle {
    final String base = name.replaceAll(
      RegExp(r'\.(xlsx|xls|txt|csv|tsv)$', caseSensitive: false),
      '',
    );
    return base.isEmpty ? name : base;
  }

  String get stableBookId {
    final Digest digest = sha1.convert(utf8.encode(path));
    return 'lilinji_${digest.toString().substring(0, 16)}';
  }
}

/// Infer a short exam tag from Vault path / filename when category tag is too coarse.
String inferLilinjiExamTag({
  required String path,
  required String name,
  String fallback = 'LILINJI',
}) {
  final String hay = '$path $name'.toLowerCase();
  if (RegExp(r'(^|[^a-z])ket([^a-z]|$)').hasMatch(hay) || hay.contains('ket')) {
    return 'KET';
  }
  if (RegExp(r'(^|[^a-z])pet([^a-z]|$)').hasMatch(hay) &&
      !hay.contains('pets')) {
    return 'PET';
  }
  if (hay.contains('pets')) return 'PETS';
  if (RegExp(r'(^|[^a-z])fce([^a-z]|$)').hasMatch(hay) || hay.contains('fce')) {
    return 'FCE';
  }
  if (hay.contains('雅思') || RegExp(r'(^|[^a-z])ielts([^a-z]|$)').hasMatch(hay)) {
    return 'IELTS';
  }
  if (hay.contains('托福') || RegExp(r'(^|[^a-z])toefl([^a-z]|$)').hasMatch(hay)) {
    return 'TOEFL';
  }
  if (hay.contains('8.国际英语') ||
      hay.contains('power up') ||
      hay.contains('国家地理') ||
      hay.contains('national geographic') ||
      hay.contains('side by side') ||
      hay.contains('剑桥国际英语教程') ||
      hay.contains('朗文国际英语教程') ||
      RegExp(r'(^|[^a-z])think([^a-z]|$)').hasMatch(hay)) {
    return 'ORIGINAL';
  }
  if (hay.contains('新概念') || hay.contains('nce')) {
    if (hay.contains('青少') || hay.contains('入门')) return 'NCE-YLE';
    if (hay.contains('第一册') || hay.contains('1册') || hay.contains('一册')) {
      return 'NCE1';
    }
    if (hay.contains('第二册') || hay.contains('2册') || hay.contains('二册')) {
      return 'NCE2';
    }
    if (hay.contains('第三册') || hay.contains('3册') || hay.contains('三册')) {
      return 'NCE3';
    }
    if (hay.contains('第四册') || hay.contains('4册') || hay.contains('四册')) {
      return 'NCE4';
    }
    return 'NCE';
  }
  if (hay.contains('中考') || hay.contains('/2.中考')) return 'ZK';
  if (hay.contains('高考') || hay.contains('/2.高考')) return 'GK';
  if (hay.contains('人教') ||
      hay.contains('外研') ||
      hay.contains('牛津') ||
      hay.contains('中小学') ||
      hay.contains('pep')) {
    return 'K12';
  }
  return fallback;
}

class LilinjiCatalogClient {
  LilinjiCatalogClient({Dio? dio, String apiBaseUrl = Endpoints.baseUrl})
    : _apiBaseUrl = Endpoints.normalizeBaseUrl(apiBaseUrl),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 90),
              responseType: ResponseType.json,
              headers: const <String, String>{
                'Accept': 'application/vnd.github+json',
                'User-Agent': 'AcquireEnglish-SyllabusCatalog',
              },
            ),
          ) {
    if (dio == null) {
      _dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
            final Uri source = options.uri;
            if (_shouldProxy(source)) {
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

  static const String repoApi =
      'https://api.github.com/repos/lilinji/English/contents';
  static const String rawBase =
      'https://raw.githubusercontent.com/lilinji/English/main';
  static const String ghproxyRawBase =
      'https://ghproxy.net/https://raw.githubusercontent.com/lilinji/English/main';

  final Dio _dio;
  final String _apiBaseUrl;
  final Map<String, List<LilinjiCatalogEntry>> _listCache =
      <String, List<LilinjiCatalogEntry>>{};

  static bool _shouldProxy(Uri source) {
    return source.host == 'api.github.com' ||
        source.host == 'raw.githubusercontent.com';
  }

  Future<List<LilinjiCatalogEntry>> listPath(String path) async {
    final String key = path.trim();
    final List<LilinjiCatalogEntry>? cached = _listCache[key];
    if (cached != null) return cached;

    for (final LilinjiCategory category in kLilinjiCategories) {
      if (category.path == key && category.curatedEntries != null) {
        final List<LilinjiCatalogEntry> curated =
            List<LilinjiCatalogEntry>.unmodifiable(category.curatedEntries!);
        _listCache[key] = curated;
        return curated;
      }
    }

    final String url = key.isEmpty
        ? repoApi
        : '$repoApi/${key.split('/').map(Uri.encodeComponent).join('/')}';
    final Response<dynamic> response = await _dio.get<dynamic>(url);
    final Object? data = response.data;
    final List<dynamic> items = _asJsonList(data);
    final List<LilinjiCatalogEntry> entries = <LilinjiCatalogEntry>[];
    for (final Object? item in items) {
      if (item is! Map) continue;
      final Map<String, dynamic> map = Map<String, dynamic>.from(item);
      final String name = '${map['name'] ?? ''}';
      final String itemPath = '${map['path'] ?? ''}';
      final String type = '${map['type'] ?? ''}';
      if (name.isEmpty || itemPath.isEmpty) continue;
      if (type == 'dir') {
        entries.add(
          LilinjiCatalogEntry(
            name: name,
            path: itemPath,
            kind: LilinjiEntryKind.folder,
          ),
        );
        continue;
      }
      if (!_isVocabFile(name)) continue;
      entries.add(
        LilinjiCatalogEntry(
          name: name,
          path: itemPath,
          kind: LilinjiEntryKind.book,
          sizeBytes: (map['size'] as num?)?.toInt() ?? 0,
          downloadUrl: '${map['download_url'] ?? ''}'.isEmpty
              ? null
              : '${map['download_url']}',
        ),
      );
    }
    entries.sort((LilinjiCatalogEntry a, LilinjiCatalogEntry b) {
      if (a.kind != b.kind) {
        return a.kind == LilinjiEntryKind.folder ? -1 : 1;
      }
      return a.name.compareTo(b.name);
    });
    _listCache[key] = List<LilinjiCatalogEntry>.unmodifiable(entries);
    return _listCache[key]!;
  }

  Future<({SyllabusBook book, List<SyllabusWord> words})> downloadBook({
    required LilinjiCatalogEntry entry,
    required String examTag,
  }) async {
    if (entry.kind != LilinjiEntryKind.book) {
      throw StateError('不是可下载词书');
    }
    final Uint8List bytes = await _downloadBytes(entry);
    final String lower = entry.name.toLowerCase();
    late final List<SyllabusWord> words;
    if (lower.endsWith('.xlsx') || lower.endsWith('.xls')) {
      words = parseLilinjiXlsx(bytes);
    } else {
      words = parseLilinjiText(utf8.decode(bytes, allowMalformed: true));
    }
    if (words.isEmpty) {
      throw StateError('未能从该文件解析出单词');
    }
    final String resolvedTag = inferLilinjiExamTag(
      path: entry.path,
      name: entry.name,
      fallback: examTag,
    );
    final SyllabusBook book = SyllabusBook(
      id: entry.stableBookId,
      title: entry.displayTitle,
      examTag: resolvedTag,
      disclaimer: kLilinjiSourceDisclaimer,
      words: words,
      builtin: false,
    );
    return (book: book, words: words);
  }

  Future<Uint8List> _downloadBytes(LilinjiCatalogEntry entry) async {
    final String encodedPath =
        entry.path.split('/').map(Uri.encodeComponent).join('/');
    final List<String> candidates = <String>[
      if (entry.downloadUrl != null && entry.downloadUrl!.isNotEmpty)
        entry.downloadUrl!,
      '$rawBase/$encodedPath',
      '$ghproxyRawBase/$encodedPath',
    ];
    Object? lastError;
    for (final String url in candidates) {
      try {
        final Response<List<int>> response = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: const <String, String>{
              'Accept': '*/*',
              'User-Agent': 'AcquireEnglish-SyllabusCatalog',
            },
          ),
        );
        final List<int>? data = response.data;
        if (data != null && data.isNotEmpty) {
          return Uint8List.fromList(data);
        }
      } catch (e) {
        lastError = e;
      }
    }
    throw StateError('下载失败：${lastError ?? 'empty response'}');
  }

  List<dynamic> _asJsonList(Object? data) {
    if (data is List) return data;
    if (data is String) {
      final Object? decoded = jsonDecode(data);
      if (decoded is List) return decoded;
    }
    if (data is List<int>) {
      final Object? decoded = jsonDecode(utf8.decode(data));
      if (decoded is List) return decoded;
    }
    throw StateError('词库目录格式异常');
  }

  bool _isVocabFile(String name) {
    final String lower = name.toLowerCase();
    if (lower.endsWith('.md') ||
        lower.endsWith('.pdf') ||
        lower.endsWith('.docx') ||
        lower.endsWith('.doc') ||
        lower.endsWith('.pptx') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp')) {
      return false;
    }
    return lower.endsWith('.xlsx') ||
        lower.endsWith('.xls') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.tsv');
  }
}

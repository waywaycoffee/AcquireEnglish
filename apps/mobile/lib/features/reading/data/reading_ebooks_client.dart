import 'package:dio/dio.dart';

import '../../../constants/endpoints.dart';
import '../domain/reading_doc.dart';

class ReadingEbookSeriesBook {
  const ReadingEbookSeriesBook({
    required this.docId,
    required this.title,
    required this.titleZh,
    required this.displayTitle,
    required this.author,
    required this.wordCount,
    required this.contentHash,
    required this.level,
    this.index = 0,
  });

  final String docId;
  final String title;
  final String titleZh;
  final String displayTitle;
  final String author;
  final int wordCount;
  final String contentHash;
  final String level;
  final int index;

  factory ReadingEbookSeriesBook.fromJson(Map<String, dynamic> json) {
    return ReadingEbookSeriesBook(
      docId: '${json['doc_id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      titleZh: '${json['title_zh'] ?? ''}'.trim(),
      displayTitle: '${json['display_title'] ?? json['title'] ?? ''}'.trim(),
      author: '${json['author'] ?? ''}'.trim(),
      wordCount: (json['word_count'] as num?)?.toInt() ?? 0,
      contentHash: '${json['content_hash'] ?? ''}'.trim(),
      level: '${json['level'] ?? 'B2'}'.trim(),
      index: (json['index'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReadingEbookSeries {
  const ReadingEbookSeries({
    required this.seriesId,
    required this.seriesTitle,
    required this.author,
    required this.books,
  });

  final String seriesId;
  final String seriesTitle;
  final String author;
  final List<ReadingEbookSeriesBook> books;

  factory ReadingEbookSeries.fromJson(Map<String, dynamic> json) {
    final List<ReadingEbookSeriesBook> books = <ReadingEbookSeriesBook>[];
    final Object? raw = json['books'];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is! Map) continue;
        final ReadingEbookSeriesBook book = ReadingEbookSeriesBook.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (book.docId.isEmpty) continue;
        books.add(book);
      }
    }
    return ReadingEbookSeries(
      seriesId: '${json['series_id'] ?? ''}'.trim(),
      seriesTitle: '${json['series_title'] ?? ''}'.trim(),
      author: '${json['author'] ?? ''}'.trim(),
      books: books,
    );
  }
}

class ReadingEbooksClient {
  ReadingEbooksClient({
    required String apiBaseUrl,
    required String accessToken,
  }) : _dio = Dio(
         BaseOptions(
           baseUrl: Endpoints.normalizeBaseUrl(apiBaseUrl),
           connectTimeout: const Duration(seconds: 20),
           receiveTimeout: const Duration(seconds: 120),
           headers: <String, String>{
             if (accessToken.trim().isNotEmpty)
               'Authorization': 'Bearer ${accessToken.trim()}',
           },
         ),
       );

  final Dio _dio;

  Future<List<ReadingEbookSeries>> listSeries() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Endpoints.readingEbooksSeries,
    );
    final Object? data = response.data;
    if (data is! Map) return const <ReadingEbookSeries>[];
    final Object? raw = data['series'];
    if (raw is! List) return const <ReadingEbookSeries>[];
    return <ReadingEbookSeries>[
      for (final Object? item in raw)
        if (item is Map)
          ReadingEbookSeries.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  Future<ReadingDoc> downloadBook(String docId) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      Endpoints.readingEbookBook(docId),
    );
    final Object? data = response.data;
    if (data is! Map) {
      throw StateError('云端电子书响应无效');
    }
    final ReadingDoc doc = ReadingDoc.fromJson(
      Map<String, dynamic>.from(data),
    );
    if (!doc.hasBody) {
      throw StateError('云端电子书正文为空');
    }
    return doc;
  }

  void close() => _dio.close();
}

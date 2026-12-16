// Run from apps/mobile with the Dart SDK. This complements the structural and
// media checks in tools/tapbook/scripts/validate_book.py. It never runs OCR,
// opens a media URL, writes a manifest or prints content from the book.
// ignore_for_file: avoid_relative_lib_imports
import 'dart:convert';
import 'dart:io';

import '../lib/features/reading/domain/tap_picture_book.dart';
import '../lib/features/reading/domain/tap_story_text.dart';

const String _help = '''
在 apps/mobile 目录下运行离线绘本质检
  dart tool/audit_tapbook_pages.dart /path/to/book.json
  dart tool/audit_tapbook_pages.dart --strict --jsonl /path/to/tapbooks
递归查找 book.json，跳过符号链接。按文件路径排序，从第 1 本起编号。
页码按 pages 数组从第 1 页起计，与源文件 index 的起始值无关。
仅检查清单中的英文和字幕，不联网、不执行 OCR、不修改教材。
--jsonl 每本输出一行 JSON。为保护隐私，不输出路径、书名、标识和正文。
退出码 0 为完成，1 为 --strict 下存在待识图、已清理或可疑页，2 为输入错误。
''';

enum _Kind {
  ok('正文可用'),
  ocr('有页图但缺英文，待 OCR 或核实是否纯插图'),
  credits('仅有版权、署名或出版信息'),
  metadata('仅有标题或分级等非正文'),
  cleaned('已清理杂字、修正 OCR 或裁剪旧字幕，仍有正文'),
  suspicious('有文字但未得到可靠英文，需复核'),
  invalid('页面结构异常或缺少页图和文字');

  const _Kind(this.reason);
  final String reason;
}

final RegExp _publication = RegExp(
  r'©|\b(?:copyright|isbn|all\s*rights\s*reserved|photo\s*credits?|'
  r'(?:written|illustrated|retold|adapted|translated|photographed)\s*by|'
  r'(?:reading|learning)\s*a[-– ]?z)\b',
  caseSensitive: false,
);

List<String>? _labels(Object? tokens) {
  if (tokens == null) return const <String>[];
  if (tokens is! List<dynamic>) return null;
  final List<String> labels = <String>[];
  for (final Object? token in tokens) {
    if (token is! Map<String, dynamic> || token['text'] is! String) return null;
    labels.add((token['text'] as String).trim());
  }
  return labels;
}

_Kind _inspect(Object? data, String title) {
  if (data is! Map<String, dynamic>) return _Kind.invalid;
  final List<String>? timings = _labels(
    data['wordTimings'] ?? data['word_timings'],
  );
  final List<String>? words = _labels(data['words']);
  final Object? en = data['enText'] ?? '';
  final Object? image = data['image_url'] ?? data['image'] ?? '';
  if (timings == null || words == null || en is! String || image is! String) {
    return _Kind.invalid;
  }
  // Match TapKaraokeClock.captionTokens before the reader trims any tokens.
  final String raw = en.trim().isNotEmpty
      ? en.trim()
      : (timings.isNotEmpty ? timings : words)
            .where((String label) => label.isNotEmpty)
            .join(' ');
  if (raw.isEmpty) return image.trim().isEmpty ? _Kind.invalid : _Kind.ocr;

  final String text = companionPageText(raw, title: title).split('\n').first;
  if (text.isEmpty && companionIsCreditsPage(raw, title: title)) {
    return _publication.hasMatch(raw) ? _Kind.credits : _Kind.metadata;
  }
  if (!usablePageText(text) || RegExp('[|_<>¢]').hasMatch(text)) {
    return _Kind.suspicious;
  }
  if (text != raw.replaceAll(RegExp(r'\s+'), ' ')) return _Kind.cleaned;

  // The pack can have fresh text but stale audio or OCR captions. Only give
  // the reader the labels, never media URLs or unrelated timing/box fields.
  if (timings.isNotEmpty || words.isNotEmpty) {
    List<Map<String, String>> tokens(List<String> labels) =>
        <Map<String, String>>[
          for (final String label in labels) <String, String>{'text': label},
        ];
    final TapPicturePage page = TapPicturePage.fromJson(<String, dynamic>{
      'enText': en,
      'words': tokens(words),
      'wordTimings': tokens(timings),
    }, title: title);
    bool changed(List<String> original, Iterable<String> clean) {
      int i = 0;
      for (final String token in clean) {
        if (i >= original.length || token != original[i++]) return true;
      }
      return i != original.length;
    }

    if (changed(words, page.words.map((TapPictureWord w) => w.text)) ||
        changed(timings, page.wordTimings.map((TapWordTiming w) => w.text))) {
      return _Kind.cleaned;
    }
  }
  return _Kind.ok;
}

class _Report {
  _Report(this.number);
  final int number;
  String? error;
  final Map<String, int> counts = <String, int>{
    for (final _Kind kind in _Kind.values) kind.name: 0,
  };
  final List<Map<String, Object>> issues = <Map<String, Object>>[];
  int pages = 0;

  void add(_Kind kind) {
    pages++;
    counts[kind.name] = counts[kind.name]! + 1;
    if (kind != _Kind.ok) {
      issues.add(<String, Object>{
        'page': pages,
        'kind': kind.name,
        'reason': kind.reason,
      });
    }
  }

  int status(bool strict) {
    if (error != null || counts['invalid']! > 0) return 2;
    if (strict &&
        counts['ocr']! + counts['cleaned']! + counts['suspicious']! > 0) {
      return 1;
    }
    return 0;
  }

  void write(StringSink out, bool jsonl) {
    if (jsonl) {
      out.writeln(
        jsonEncode(<String, Object?>{
          'book': number,
          if (error != null)
            'error': error
          else ...<String, Object>{
            'pages': pages,
            'counts': counts,
            'issues': issues,
          },
        }),
      );
    } else if (error != null) {
      out.writeln('第 $number 本  $error');
    } else {
      out.writeln(
        '第 $number 本  共 $pages 页  正文 ${counts['ok']}  待识图 ${counts['ocr']}  '
        '版权署名 ${counts['credits']}  标题分级 ${counts['metadata']}  已清理 ${counts['cleaned']}  '
        '可疑 ${counts['suspicious']}  无效 ${counts['invalid']}',
      );
      for (final Map<String, Object> issue in issues) {
        out.writeln("  P${issue['page']}  ${issue['reason']}");
      }
    }
  }
}

Future<_Report> _audit(File file, int number) async {
  final _Report report = _Report(number);
  try {
    final Object? data = jsonDecode(await file.readAsString());
    if (data is! Map<String, dynamic>) throw const FormatException();
    final Object? pages = data['pages'];
    final Object? title = data['title'] ?? '';
    if (title is! String || pages is! List<dynamic> || pages.isEmpty) {
      throw const FormatException();
    }
    for (final Object? page in pages) {
      report.add(_inspect(page, title.trim()));
    }
  } on FileSystemException {
    report.error = '无法读取清单';
  } on FormatException {
    report.error = '清单编码、JSON 或页列表异常';
  }
  return report;
}

Future<int> runAudit(
  List<String> args, {
  required StringSink out,
  required StringSink err,
}) async {
  if (args.contains('--help') || args.contains('-h')) {
    out.write(_help);
    return 0;
  }
  final List<String> paths = args
      .where((String s) => s != '--jsonl' && s != '--strict')
      .toList();
  if (paths.length != 1 || paths.single.startsWith('-')) {
    err.write(_help);
    return 2;
  }
  final String path = paths.single;
  final List<File> files = <File>[];
  try {
    final FileSystemEntityType type = FileSystemEntity.typeSync(
      path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.directory) {
      await for (final FileSystemEntity item in Directory(
        path,
      ).list(recursive: true, followLinks: false)) {
        if (item is File && item.uri.pathSegments.last == 'book.json') {
          files.add(item);
        }
      }
      files.sort((File a, File b) => a.path.compareTo(b.path));
    } else if (type == FileSystemEntityType.file &&
        File(path).uri.pathSegments.last == 'book.json') {
      files.add(File(path));
    }
  } on FileSystemException {
    err.writeln('无法遍历指定目录');
    return 2;
  }
  if (files.isEmpty) {
    err.writeln('未找到可读取的 book.json');
    return 2;
  }

  int result = 0;
  for (final (int i, File file) in files.indexed) {
    final _Report report = await _audit(file, i + 1);
    report.write(out, args.contains('--jsonl'));
    final int status = report.status(args.contains('--strict'));
    if (status > result) result = status;
  }
  return result;
}

Future<void> main(List<String> args) async {
  exitCode = await runAudit(args, out: stdout, err: stderr);
}

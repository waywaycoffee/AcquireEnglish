import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/audit_tapbook_pages.dart' as audit;

typedef _Json = Map<String, dynamic>;

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('PRIVATE-audit-');
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  Future<File> fixture(String directory, List<Object?> pages) async {
    final File file = File('${root.path}/$directory/book.json');
    await file.parent.create(recursive: true);
    return file.writeAsString(
      jsonEncode(<String, Object>{
        'title': 'PRIVATE Title',
        'book_id': 'PRIVATE ID',
        'pages': pages,
      }),
    );
  }

  Future<String> run(List<String> args, int code) async {
    final StringBuffer out = StringBuffer();
    final StringBuffer err = StringBuffer();
    expect(await audit.runAudit(args, out: out, err: err), code);
    expect('$out$err', isNot(contains('PRIVATE')));
    return out.toString();
  }

  test(
    'page numbers count from one, a picture and credits stay distinct',
    () async {
      final File file = await fixture('f', <_Json>[
        for (int i = 1; i <= 12; i++)
          <String, Object>{
            'index': i,
            'image': 'PRIVATE.jpg',
            'zhText': 'PRIVATE 译文',
          },
        <String, Object>{
          'index': 13,
          'enText': 'PRIVATE Title\n© Learning A-Z. All rights reserved.',
        },
      ]);
      final String before = await file.readAsString();
      final String text = await run(<String>[file.path], 0);
      expect(text, contains('P12  有页图但缺英文'));
      expect(text, contains('P13  仅有版权'));
      await run(<String>['--strict', file.path], 1);
      expect(await file.readAsString(), before);
    },
  );

  test('zero-based input, mixed prose and isolated OCR noise', () async {
    final File file = await fixture('k', <_Json>[
      <String, Object>{'index': 0, 'enText': 'PRIVATE Title'},
      <String, Object>{'index': 1, 'enText': 'I can litt it.'},
      <String, Object>{
        'index': 2,
        'enText': 'I can jump.\nAll rights reserved.',
      },
      <String, Object>{'index': 3, 'enText': 'x k z l y'},
      <String, Object>{'index': 4, 'enText': 'Go!'},
      <String, Object>{'index': 5, 'enText': 'The PRIVATE sun is bright.'},
      <String, Object>{'index': 6, 'image_url': 'PRIVATE.jpg'},
      <String, Object>{
        'index': 7,
        'enText': 'LOUD NOISE SIGNS TEXT WALL We can play outside.',
      },
    ]);
    final String result = await run(<String>[
      '--strict',
      '--jsonl',
      file.path,
    ], 1);
    final _Json report = jsonDecode(result) as _Json;
    expect(report['counts'], <String, int>{
      'ok': 2,
      'cleaned': 3,
      'suspicious': 1,
      'metadata': 1,
      'ocr': 1,
      'credits': 0,
      'invalid': 0,
    });
    final List<_Json> issues = (report['issues'] as List<dynamic>)
        .cast<_Json>();
    expect(issues.map((_Json i) => i['page']), <int>[1, 2, 3, 4, 7, 8]);
    expect(issues.every((_Json i) => i['reason'] is String), isTrue);
  });

  test(
    'captions use timing before OCR and detect stale credit tokens',
    () async {
      final List<_Json> words = <_Json>[
        <String, String>{'text': 'We'},
        <String, String>{'text': 'play.'},
      ];
      final List<_Json> stale = <_Json>[
        <String, String>{'text': 'Copyright'},
        <String, String>{'text': 'PRIVATE'},
      ];
      final File file = await fixture('tokens', <_Json>[
        <String, Object>{'words': words},
        <String, Object>{'words': words, 'word_timings': stale},
        <String, Object>{'enText': 'We play.', 'wordTimings': stale},
        <String, Object>{'enText': 'We play.', 'words': stale},
        <String, Object>{
          'enText': 'I can lift it.',
          'words': <_Json>[
            for (final String label in 'I can litt it.'.split(' '))
              <String, String>{'text': label},
          ],
        },
      ]);
      final String text = await run(<String>['--strict', file.path], 1);
      expect(text, contains('正文 1'));
      expect(text, contains('P2  仅有版权'));
      expect(text, contains('P3  已清理'));
      expect(text, contains('P4  已清理'));
      expect(text, contains('P5  已清理'));
    },
  );

  test(
    'batch sorted by path skips links and continues after private malformed inputs',
    () async {
      final File valid = await fixture('z/valid', <_Json>[
        <String, String>{'enText': 'We play.'},
      ]);
      final File bad = await fixture('a', <Object?>[]);
      await bad.writeAsString('{"PRIVATE": broken');
      await fixture('b', <Object?>[
        null,
        <String, Object>{'words': 42},
        <String, Object>{},
      ]);
      await fixture('c', <Object?>[]);
      await Link('${root.path}/PRIVATE-link').create(valid.parent.path);
      final String text = await run(<String>[
        '--strict',
        '--jsonl',
        root.path,
      ], 2);
      final List<_Json> rows = const LineSplitter()
          .convert(text)
          .map((String line) => jsonDecode(line) as _Json)
          .toList();
      expect(rows.map((_Json r) => r['book']), <int>[1, 2, 3, 4]);
      expect(rows.first, contains('error'));
      expect((rows[1]['counts'] as _Json)['invalid'], 3);
      expect(rows[2], contains('error'));
      expect((rows.last['counts'] as _Json)['ok'], 1);
    },
  );

  test('empty input fails, clear credits alone do not trip review', () async {
    await run(<String>[root.path], 2);
    final File file = await fixture('ok', <_Json>[
      <String, String>{'enText': 'We play.'},
      <String, String>{'enText': '© PRIVATE'},
    ]);
    await run(<String>['--strict', file.path], 0);
  });
}

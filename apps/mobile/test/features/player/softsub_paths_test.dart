import 'package:common_learn_english/features/player/data/softsub_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OSS redirect subtitle paths count as present remote softsubs', () {
    const String rel =
        '/api/content/media/oss-redirect?rel=subtitles/bilibili/BV1K3hPznEyx/en.srt';
    expect(classifySoftsubPath(rel), SoftsubPathKind.mediaRelative);
    expect(softsubPathLooksPresent(rel), isTrue);
  });

  test('legacy /media/ paths stay media-relative', () {
    expect(
      classifySoftsubPath('/media/reading/see_talk/001/subtitle.srt'),
      SoftsubPathKind.mediaRelative,
    );
  });

  test('imports API wins over media-relative', () {
    expect(
      classifySoftsubPath('/api/imports/12/srt/en'),
      SoftsubPathKind.importsApi,
    );
  });
}

import 'dart:io';

import 'package:common_learn_english/features/phrases/data/private_reference.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final file = Platform.environment['AE_TEST_DB'];
  test(
    'read-only local study export, particles, meanings and relationships',
    () {
      final path = file!;
      expect(readReference(path, 'particles', '', 0), hasLength(48));
      final cards = readReference(path, 'cards', 'pick up', 0);
      expect(cards.first['search'], 'pick up');
      expect(readReference(path, 'particle', 'up', 0), isNotEmpty);
      final list = cards
          .map((r) => readReference(path, 'details', r['id']! as String, 0))
          .expand((r) => r)
          .toList();
      for (final kind in ['tag', 'example', 'link']) {
        expect(list.any((r) => r['type'] == kind), isTrue);
      }
      expect(readReference(path, 'cards', "' OR 1=1 --", 0), isEmpty);
    },
    skip: file == null,
  );
}

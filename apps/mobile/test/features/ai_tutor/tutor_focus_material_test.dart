import 'package:common_learn_english/features/ai_tutor/domain/tutor_focus_material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TutorFocusMaterial', () {
    test('typeLabel covers episode and tapbook', () {
      expect(
        const TutorFocusMaterial(
          materialType: 'episode',
          materialId: 'e1',
          label: '视频',
        ).typeLabel,
        '视频',
      );
      expect(
        const TutorFocusMaterial(
          materialType: 'tapbook',
          materialId: 't1',
          label: '绘本',
        ).typeLabel,
        '绘本',
      );
      expect(
        const TutorFocusMaterial(
          materialType: 'picture_book',
          materialId: 't2',
          label: '绘本',
        ).typeLabel,
        '绘本',
      );
    });

    test('catalog includes episode and tapbook anchors', () {
      expect(
        TutorFocusMaterial.catalog.any(
          (TutorFocusMaterial m) => m.materialType == 'episode',
        ),
        isTrue,
      );
      expect(
        TutorFocusMaterial.catalog.any(
          (TutorFocusMaterial m) => m.materialType == 'tapbook',
        ),
        isTrue,
      );
    });

    test('resolve keeps unknown episode/tapbook ids', () {
      final TutorFocusMaterial ep = TutorFocusMaterial.resolve(
        materialId: 'ep-99',
        materialType: 'episode',
        label: '本集',
      );
      expect(ep.materialType, 'episode');
      expect(ep.materialId, 'ep-99');
      expect(ep.label, '本集');

      final TutorFocusMaterial book = TutorFocusMaterial.resolve(
        materialId: 'tap-99',
        materialType: 'tapbook',
      );
      expect(book.materialType, 'tapbook');
      expect(book.materialId, 'tap-99');
    });
  });
}

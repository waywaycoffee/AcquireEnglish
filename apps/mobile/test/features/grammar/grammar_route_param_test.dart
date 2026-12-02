import 'package:flutter_test/flutter_test.dart';

String routeParam(String raw) {
  if (!raw.contains('%')) return raw;
  try {
    return Uri.decodeComponent(raw);
  } catch (_) {
    return raw;
  }
}

void main() {
  test('safe route param for chinese grammar node ids', () {
    const String id = 'club.ch01.五种单句的基本句型';
    final String enc = Uri.encodeComponent(id);
    final String once = Uri.decodeComponent(enc);
    expect(once, id);
    expect(() => Uri.decodeComponent(once), throwsA(isA<ArgumentError>()));
    expect(routeParam(once), id);
    expect(routeParam(enc), id);
    expect(routeParam('grammar-basic-sentence-complement'),
        'grammar-basic-sentence-complement');
  });
}

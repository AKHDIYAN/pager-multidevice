import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_flutter/utils/uuid_v4.dart';

void main() {
  final v4 = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  test('format UUID v4 (huruf kecil, versi 4, varian RFC 4122)', () {
    for (var i = 0; i < 200; i++) {
      final id = uuidV4();
      expect(id.length, 36);
      expect(v4.hasMatch(id), isTrue, reason: id);
    }
  });

  test('1000 id berbeda semua', () {
    final ids = List.generate(1000, (_) => uuidV4()).toSet();
    expect(ids.length, 1000);
  });
}

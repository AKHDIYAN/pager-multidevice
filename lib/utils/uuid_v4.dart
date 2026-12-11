import 'dart:math';

final Random _secureRandom = Random.secure();

/// UUID versi 4 (acak) tanpa package tambahan, mis. "3f2b8c1e-9a4d-4f6b-8e21-7c5d0a9b1e44".
/// Dipakai sebagai clientOrderId agar "Kirim ulang" tidak membuat pesanan dobel.
String uuidV4() {
  final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // versi 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // varian RFC 4122
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

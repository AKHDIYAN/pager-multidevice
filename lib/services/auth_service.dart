import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models/store_profile.dart';
import 'realtime_service.dart';
import 'storage_service.dart';

/// Hasil login: [ok] = true bila berhasil, selain itu [message] berisi alasan gagal.
class LoginResult {
  final bool ok;
  final String? message;
  const LoginResult.success() : ok = true, message = null;
  const LoginResult.failure(this.message) : ok = false;
}

/// Sesi login per perangkat (token Bearer dari backend Express).
class AuthService {
  AuthService._();

  static const String appVersion = '1.0.0';

  /// Dipasang di MaterialApp agar layanan (mis. saat 401) bisa berpindah halaman
  /// & menampilkan SnackBar tanpa BuildContext.
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  static bool get isLoggedIn => StorageService.hasAuthToken();
  static String? get token => StorageService.getAuthToken();

  static String get platformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.linux:
        return 'linux';
      case TargetPlatform.fuchsia:
        return 'fuchsia';
    }
  }

  static String _platformLabel(String p) => const {
        'android': 'Android',
        'ios': 'iOS',
        'web': 'Web',
        'windows': 'Windows',
        'macos': 'macOS',
        'linux': 'Linux',
      }[p] ??
      p;

  /// Login dengan Username ATAU Email. Metadata perangkat dikirim otomatis.
  static Future<LoginResult> login({
    required String identifier,
    required String password,
    String? cashierName,
  }) async {
    final baseUrl = StorageService.getBaseUrl();
    final deviceUid = await StorageService.getOrCreateDeviceUid();
    final platform = platformName;
    final deviceName = '${_platformLabel(platform)} • ${deviceUid.substring(0, 6).toUpperCase()}';

    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$baseUrl/api/v1/auth/login'),
            headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({
              'identifier': identifier.trim(),
              'password': password,
              'deviceName': deviceName,
              'cashierName': (cashierName == null || cashierName.trim().isEmpty) ? null : cashierName.trim(),
              'deviceUid': deviceUid,
              'platform': platform,
              'appVersion': appVersion,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      return const LoginResult.failure('Server tidak merespons. Periksa URL server & koneksi internet.');
    } catch (_) {
      return const LoginResult.failure('Tidak dapat terhubung ke server. Periksa URL server di ikon pengaturan.');
    }

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {
      // body bukan JSON (mis. URL server salah)
    }

    if (res.statusCode != 200 || data['token'] == null) {
      final msg = data['error']?.toString();
      if (res.statusCode == 404 && msg == null) {
        return const LoginResult.failure('Endpoint login tidak ditemukan. Pastikan URL server benar.');
      }
      return LoginResult.failure(msg ?? 'Login gagal (HTTP ${res.statusCode}).');
    }

    final outlet = Map<String, dynamic>.from(data['outlet'] ?? {});
    final user = Map<String, dynamic>.from(data['user'] ?? {});
    final outletId = (outlet['id'] ?? '').toString();

    // Toko berbeda dari sesi sebelumnya -> buang cache menu/profil toko lama.
    final previousOutletId = StorageService.getAuthOutletId();
    if (previousOutletId != null && previousOutletId != outletId) {
      await StorageService.clearOutletCache();
    }

    await StorageService.saveAuthToken(data['token'].toString());
    await StorageService.saveAuthOutletId(outletId);
    await StorageService.saveAuthUser({...user, 'device': data['device']});
    await StorageService.saveLastIdentifier(identifier.trim());
    await StorageService.saveStoreProfile(StoreProfile.fromJson(outlet));

    return const LoginResult.success();
  }

  /// Logout perangkat ini saja (perangkat lain di toko yang sama tetap login).
  static Future<void> logout() async {
    final currentToken = token;
    if (currentToken != null) {
      try {
        await http.post(
          Uri.parse('${StorageService.getBaseUrl()}/api/v1/auth/logout'),
          headers: {'Accept': 'application/json', 'Authorization': 'Bearer $currentToken'},
        ).timeout(const Duration(seconds: 8));
      } catch (_) {
        // Tetap logout lokal walau server tidak terjangkau.
      }
    }
    await _endSession(message: null);
  }

  /// Dipanggil ApiService saat server membalas 401 (token dicabut / kedaluwarsa).
  static Future<void> handleUnauthorized() async {
    if (!isLoggedIn) return; // sudah ditangani oleh request lain
    await _endSession(message: 'Sesi login berakhir. Silakan masuk kembali.');
  }

  static Future<void> _endSession({String? message}) async {
    // Hentikan stream antrean dulu (aman dipanggil berkali-kali / dari alur 401 stream)
    RealtimeService.instance.stop();
    await StorageService.clearAuthToken();
    // Route '/' = home (gerbang sesi di main.dart) -> otomatis menampilkan LoginScreen.
    navigatorKey.currentState?.pushNamedAndRemoveUntil('/', (_) => false);
    if (message != null) {
      messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// Tes koneksi ke backend (dipakai dialog URL server di LoginScreen).
  /// Tanpa token, /api/v1/config membalas 401 JSON -> artinya server Pager aktif.
  static Future<bool> checkServer(String baseUrl) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/api/v1/config'), headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
      return (res.statusCode == 200 || res.statusCode == 401) &&
          (res.headers['content-type'] ?? '').contains('application/json');
    } catch (_) {
      return false;
    }
  }
}

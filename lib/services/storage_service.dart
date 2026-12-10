import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/store_profile.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../config/app_theme.dart';

class StorageService {
  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // Store Profile
  static Future<bool> saveStoreProfile(StoreProfile profile) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setString(
      AppConstants.keyStoreProfile,
      jsonEncode(profile.toJson()),
    );
  }

  static StoreProfile? getStoreProfile() {
    final raw = _prefs?.getString(AppConstants.keyStoreProfile);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      return StoreProfile.fromJson(map);
    } catch (e) {
      return null;
    }
  }

  static bool hasCompletedOnboarding() {
    final profile = getStoreProfile();
    return profile != null && profile.outletName.isNotEmpty;
  }

  static bool isOnboarded() => hasCompletedOnboarding();

  // Base URL
  static String normalizeBaseUrl(String url) {
    return url.trim().replaceAll(RegExp(r'/+$'), '');
  }

  static Future<bool> saveBaseUrl(String url) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setString(AppConstants.keyBaseUrl, normalizeBaseUrl(url));
  }

  static String getBaseUrl() {
    final saved = _prefs?.getString(AppConstants.keyBaseUrl);
    if (saved == null || saved.trim().isEmpty) {
      return AppConstants.defaultBaseUrl;
    }
    return normalizeBaseUrl(saved);
  }

  // Auth Token (Bearer) — satu token per perangkat
  static String? getAuthToken() {
    final token = _prefs?.getString(AppConstants.keyAuthToken);
    return (token == null || token.trim().isEmpty) ? null : token;
  }

  static bool hasAuthToken() => getAuthToken() != null;

  static Future<bool> saveAuthToken(String token) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setString(AppConstants.keyAuthToken, token);
  }

  static Future<void> clearAuthToken() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.keyAuthToken);
    await prefs.remove(AppConstants.keyAuthUser);
  }

  static String? getAuthOutletId() => _prefs?.getString(AppConstants.keyAuthOutletId);

  static Future<bool> saveAuthOutletId(String outletId) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setString(AppConstants.keyAuthOutletId, outletId);
  }

  static Map<String, dynamic>? getAuthUser() {
    final raw = _prefs?.getString(AppConstants.keyAuthUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static Future<bool> saveAuthUser(Map<String, dynamic> user) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setString(AppConstants.keyAuthUser, jsonEncode(user));
  }

  static String? getLastIdentifier() => _prefs?.getString(AppConstants.keyLastIdentifier);

  static Future<bool> saveLastIdentifier(String identifier) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setString(AppConstants.keyLastIdentifier, identifier);
  }

  /// ID acak & permanen milik perangkat ini (dibuat sekali saat pertama login).
  /// Dipakai backend agar login ulang dari perangkat yang sama tidak menumpuk sesi.
  static Future<String> getOrCreateDeviceUid() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final existing = prefs.getString(AppConstants.keyDeviceUid);
    if (existing != null && existing.isNotEmpty) return existing;
    final rnd = Random.secure();
    final uid = List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString(AppConstants.keyDeviceUid, uid);
    return uid;
  }

  /// Hapus cache data toko (profil, menu, kategori) saat akun/toko berganti
  /// supaya data toko lama tidak tampil di toko baru.
  static Future<void> clearOutletCache() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.keyStoreProfile);
    await prefs.remove(AppConstants.keyProducts);
    await prefs.remove(AppConstants.keyCategories);
  }

  // Bluetooth Printer Settings
  static Future<bool> savePrinterSettings({
    required String macAddress,
    required String name,
    int paperSizeMm = 58,
  }) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyPrinterAddress, macAddress);
    await prefs.setString(AppConstants.keyPrinterName, name);
    return await prefs.setInt(AppConstants.keyPaperSize, paperSizeMm);
  }

  static String? getPrinterAddress() => _prefs?.getString(AppConstants.keyPrinterAddress);
  static String? getPrinterName() => _prefs?.getString(AppConstants.keyPrinterName);
  static int getPaperSize() => _prefs?.getInt(AppConstants.keyPaperSize) ?? 58;

  /// Printer 58 mm portabel umumnya tidak punya pemotong otomatis.
  static bool getPrinterHasCutter() => _prefs?.getBool(AppConstants.keyPrinterCutter) ?? false;

  static Future<bool> savePrinterHasCutter(bool value) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return await prefs.setBool(AppConstants.keyPrinterCutter, value);
  }

  // Products
  static Future<bool> saveProducts(List<Product> products) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final jsonList = products.map((p) => p.toJson()).toList();
    return await prefs.setString(AppConstants.keyProducts, jsonEncode(jsonList));
  }

  static List<Product>? getProducts() {
    final raw = _prefs?.getString(AppConstants.keyProducts);
    if (raw == null || raw.isEmpty) return null;
    try {
      final list = jsonDecode(raw) as List;
      return list.map((p) => Product.fromJson(Map<String, dynamic>.from(p))).toList();
    } catch (_) {
      return null;
    }
  }

  // Categories
  static Future<bool> saveCategories(List<Category> categories) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final jsonList = categories.map((c) => c.toJson()).toList();
    return await prefs.setString(AppConstants.keyCategories, jsonEncode(jsonList));
  }

  static List<Category>? getCategories() {
    final raw = _prefs?.getString(AppConstants.keyCategories);
    if (raw == null || raw.isEmpty) return null;
    try {
      final list = jsonDecode(raw) as List;
      return list.map((c) => Category.fromJson(Map<String, dynamic>.from(c))).toList();
    } catch (_) {
      return null;
    }
  }
}

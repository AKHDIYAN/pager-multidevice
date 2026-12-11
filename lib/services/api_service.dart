import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/store_profile.dart';
import '../models/product.dart';
import '../models/order.dart';
import '../models/report_analytics.dart';
import 'auth_service.dart';
import 'storage_service.dart';

/// Client HTTP yang memeriksa setiap respons: 401 = sesi login dicabut/kedaluwarsa
/// -> token lokal dihapus & aplikasi kembali ke LoginScreen.
class _AuthCheckedClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final res = await _inner.send(request);
    if (res.statusCode == 401) {
      AuthService.handleUnauthorized();
    }
    return res;
  }
}

final _http = _AuthCheckedClient();

class ApiService {
  String get baseUrl => StorageService.getBaseUrl();

  // true jika GET kategori/produk terakhir dibalas 200 (server benar-benar terjangkau).
  // Dibutuhkan karena fetchCategories/fetchProducts juga mengembalikan [] saat gagal.
  bool lastFetchOk = false;

  // true jika addCategory terakhir ditolak 409 DUPLICATE_NAME (nama sudah ada di server).
  bool lastCategoryDuplicate = false;

  // Pesan dari server saat panggil/selesai ditolak 409 (mis. "Pesanan A012 sudah selesai").
  // Dikosongkan di awal setiap callOrder/completeOrder.
  String? lastQueueError;

  String _queueConflictMessage(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map && data['error'] is String) return data['error'] as String;
    } catch (_) {}
    return 'Pesanan ini sudah tidak aktif';
  }

  Map<String, String> get _headers {
    final token = StorageService.getAuthToken();
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  // 1. Store Config
  Future<StoreProfile?> fetchStoreConfig() async {
    try {
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/config'), headers: _headers);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        return StoreProfile.fromJson(data);
      }
    } catch (e) {
      print('fetchStoreConfig error: $e');
    }
    return null;
  }

  Future<bool> saveStoreConfig(StoreProfile profile) async {
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/config'),
        headers: _headers,
        body: jsonEncode(profile.toJson()),
      );
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (e) {
      print('saveStoreConfig error: $e');
      return false;
    }
  }

  // 2. Categories & Products
  Future<List<Category>> fetchCategories() async {
    lastFetchOk = false;
    try {
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/categories'), headers: _headers);
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        final result = list.map((c) => Category.fromJson(c)).toList();
        lastFetchOk = true;
        return result;
      }
    } catch (e) {
      print('fetchCategories error: $e');
    }
    return [];
  }

  Future<Category?> addCategory(Category category) async {
    lastCategoryDuplicate = false;
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/categories'),
        headers: _headers,
        body: jsonEncode({
          'name': category.name,
          'sortOrder': category.sortOrder,
        }),
      );
      if (res.statusCode == 201 || res.statusCode == 200) {
        return Category.fromJson(jsonDecode(res.body));
      }
      if (res.statusCode == 409) {
        final data = jsonDecode(res.body);
        lastCategoryDuplicate = data is Map && data['code'] == 'DUPLICATE_NAME';
      }
    } catch (e) {
      print('addCategory error: $e');
    }
    return null;
  }

  Future<bool> updateCategory(Category category) async {
    try {
      final res = await _http.put(
        Uri.parse('$baseUrl/api/v1/categories/${category.id}'),
        headers: _headers,
        body: jsonEncode({
          'name': category.name,
          'sortOrder': category.sortOrder,
        }),
      );
      return res.statusCode == 200;
    } catch (e) {
      print('updateCategory error: $e');
    }
    return false;
  }

  Future<bool> deleteCategory(int id) async {
    try {
      final res = await _http.delete(
        Uri.parse('$baseUrl/api/v1/categories/$id'),
        headers: _headers,
      );
      return res.statusCode == 200;
    } catch (e) {
      print('deleteCategory error: $e');
    }
    return false;
  }

  Future<List<Product>> fetchProducts() async {
    lastFetchOk = false;
    try {
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/products'), headers: _headers);
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        final result = list.map((p) => Product.fromJson(p)).toList();
        lastFetchOk = true;
        return result;
      }
    } catch (e) {
      print('fetchProducts error: $e');
    }
    return [];
  }

  Future<Product?> addProduct(Product product) async {
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/products'),
        headers: _headers,
        body: jsonEncode(product.toJson()),
      );
      if (res.statusCode == 201 || res.statusCode == 200) {
        return Product.fromJson(jsonDecode(res.body));
      }
    } catch (e) {
      print('addProduct error: $e');
    }
    return null;
  }

  Future<bool> updateProduct(Product product) async {
    try {
      final res = await _http.put(
        Uri.parse('$baseUrl/api/v1/products/${product.id}'),
        headers: _headers,
        body: jsonEncode(product.toJson()),
      );
      return res.statusCode == 200;
    } catch (e) {
      print('updateProduct error: $e');
      return false;
    }
  }

  Future<bool> deleteProduct(int productId) async {
    try {
      final res = await _http.delete(
        Uri.parse('$baseUrl/api/v1/products/$productId'),
        headers: _headers,
      );
      return res.statusCode == 200;
    } catch (e) {
      print('deleteProduct error: $e');
      return false;
    }
  }

  // 3. POS & Queue
  Future<CreateOrderResult> createOrder({
    required String paymentMethod,
    required List<Map<String, dynamic>> items,
    required int cashPaid,
    String customerName = 'Pelanggan',
    String orderType = 'dine_in',
    String? tableNo,
    int? expectedTotal,
    String? clientOrderId,
  }) async {
    http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('$baseUrl/api/v1/pos/orders'),
            headers: _headers,
            body: jsonEncode({
              'paymentMethod': paymentMethod,
              'items': items,
              'cashPaid': cashPaid,
              'customerName': customerName,
              'orderType': orderType,
              'tableNo': tableNo,
              if (expectedTotal != null) 'expectedTotal': expectedTotal,
              if (clientOrderId != null) 'clientOrderId': clientOrderId,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      // Timeout / koneksi putus: pesanan mungkin sudah masuk di server
      print('createOrder error: $e');
      return const CreateOrderResult(isNetworkError: true);
    }
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    if (res.statusCode == 201 || res.statusCode == 200) {
      return CreateOrderResult(data: body ?? <String, dynamic>{}, statusCode: res.statusCode);
    }
    final serverTotal = body?['serverTotal'];
    return CreateOrderResult(
      statusCode: res.statusCode,
      code: body?['code']?.toString(),
      message: body?['error']?.toString(),
      serverTotal: serverTotal is num ? serverTotal.toInt() : null,
    );
  }

  Future<List<OrderModel>> fetchActiveQueue() async {
    try {
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/queue/active'), headers: _headers);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = (data['activeTickets'] ?? data['tickets'] ?? []) as List;
        return list.map((t) => OrderModel.fromJson(t)).toList();
      }
    } catch (e) {
      print('fetchActiveQueue error: $e');
    }
    return [];
  }

  // Batal order (perbaikan 9). Pesan penolakan dari server (400/404/409) disimpan di lastQueueError.
  Future<bool> cancelOrder(String orderId, String reason) async {
    lastQueueError = null;
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/queue/$orderId/cancel'),
        headers: _headers,
        body: jsonEncode({'reason': reason}),
      );
      if (res.statusCode == 400 || res.statusCode == 404 || res.statusCode == 409) {
        lastQueueError = _queueConflictMessage(res.body);
      }
      return res.statusCode == 200;
    } catch (e) {
      print('cancelOrder error: $e');
      return false;
    }
  }

  Future<bool> callOrder(String orderId) async {
    lastQueueError = null;
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/queue/$orderId/call'),
        headers: _headers,
      );
      if (res.statusCode == 409) lastQueueError = _queueConflictMessage(res.body);
      return res.statusCode == 200;
    } catch (e) {
      print('callOrder error: $e');
      return false;
    }
  }

  Future<bool> completeOrder(String orderId) async {
    lastQueueError = null;
    try {
      final res = await _http.post(
        Uri.parse('$baseUrl/api/v1/queue/$orderId/complete'),
        headers: _headers,
      );
      if (res.statusCode == 409) lastQueueError = _queueConflictMessage(res.body);
      return res.statusCode == 200;
    } catch (e) {
      print('completeOrder error: $e');
      return false;
    }
  }

  // 4. Reports & Analytics
  Future<DailySummary?> fetchSummary({String? date}) async {
    try {
      final query = date != null ? '?date=$date' : '';
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/reports/summary$query'), headers: _headers);
      if (res.statusCode == 200) {
        return DailySummary.fromJson(jsonDecode(res.body));
      }
    } catch (e) {
      print('fetchSummary error: $e');
    }
    return null;
  }

  // Backend hanya punya tren harian (/reports/trends?days=N, maks 366).
  // Mingguan & bulanan dijumlahkan di sini dari data harian.
  Future<List<RevenueTrendPoint>> fetchRevenueTrend({String type = 'daily', int? count, int? days}) async {
    try {
      final now = DateTime.now();
      final int n;
      if (type == 'weekly') {
        n = 7 * (count ?? 4);
      } else if (type == 'monthly') {
        final months = count ?? 6;
        final start = DateTime.utc(now.year, now.month - (months - 1), 1);
        n = DateTime.utc(now.year, now.month, now.day).difference(start).inDays + 1;
      } else {
        n = count ?? days ?? 7;
      }
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/reports/trends?days=$n'), headers: _headers);
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        final daily = list.map((i) => RevenueTrendPoint.fromJson(i)).toList();
        return _groupTrend(daily, type);
      }
    } catch (e) {
      print('fetchRevenueTrend error: $e');
    }
    return [];
  }

  static const List<String> _bulan = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  // 'YYYY-MM-DD' -> 'dd/MM'
  static String _ddMM(String date) =>
      date.length >= 10 ? '${date.substring(8, 10)}/${date.substring(5, 7)}' : date;

  List<RevenueTrendPoint> _groupTrend(List<RevenueTrendPoint> daily, String type) {
    if (type == 'weekly') {
      final out = <RevenueTrendPoint>[];
      for (var i = 0; i < daily.length; i += 7) {
        final end = i + 7 > daily.length ? daily.length : i + 7;
        final chunk = daily.sublist(i, end);
        out.add(RevenueTrendPoint(
          date: chunk.first.date,
          label: _ddMM(chunk.first.date),
          revenue: chunk.fold<int>(0, (a, p) => a + p.revenue),
          orders: chunk.fold<int>(0, (a, p) => a + p.orders),
        ));
      }
      return out;
    }
    if (type == 'monthly') {
      final byMonth = <String, List<RevenueTrendPoint>>{};
      for (final p in daily) {
        if (p.date.length < 7) continue;
        byMonth.putIfAbsent(p.date.substring(0, 7), () => []).add(p);
      }
      return byMonth.entries.map((e) {
        final month = int.tryParse(e.key.substring(5, 7)) ?? 1;
        return RevenueTrendPoint(
          date: e.key,
          label: _bulan[month >= 1 && month <= 12 ? month - 1 : 0],
          revenue: e.value.fold<int>(0, (a, p) => a + p.revenue),
          orders: e.value.fold<int>(0, (a, p) => a + p.orders),
        );
      }).toList();
    }
    return daily
        .map((p) => RevenueTrendPoint(date: p.date, label: _ddMM(p.date), revenue: p.revenue, orders: p.orders))
        .toList();
  }

  Future<List<HourlySalesPoint>> fetchHourlySales({String? date}) async {
    try {
      final query = date != null ? '?date=$date' : '';
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/reports/hourly$query'), headers: _headers);
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return list.map((i) => HourlySalesPoint.fromJson(i)).toList();
      }
    } catch (e) {
      print('fetchHourlySales error: $e');
    }
    return [];
  }

  Future<List<TopProductItem>> fetchTopProducts({int limit = 5}) async {
    try {
      final res = await _http.get(Uri.parse('$baseUrl/api/v1/reports/top-products?limit=$limit'), headers: _headers);
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return list.map((i) => TopProductItem.fromJson(i)).toList();
      }
    } catch (e) {
      print('fetchTopProducts error: $e');
    }
    return [];
  }

  Future<List<OrderModel>> fetchTransactionHistory({int page = 1, int limit = 30, String? date}) async {
    try {
      // Backend: GET /api/v1/orders?limit=&date= (membalas List; parameter page tidak dipakai)
      final dateParam = date != null ? '&date=$date' : '';
      final res = await _http.get(
        Uri.parse('$baseUrl/api/v1/orders?limit=$limit$dateParam'),
        headers: _headers,
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = (data is List ? data : (data['transactions'] ?? data['orders'] ?? const [])) as List;
        return list.map((o) => OrderModel.fromJson(o)).toList();
      }
    } catch (e) {
      print('fetchTransactionHistory error: $e');
    }
    return [];
  }
}

/// Hasil POST /api/v1/pos/orders.
class CreateOrderResult {
  /// Body respons sukses (201 order baru / 200 order yang sama).
  final Map<String, dynamic>? data;
  final int? statusCode;

  /// Kode error dari server, mis. PRICE_CHANGED, PRODUCT_UNAVAILABLE.
  final String? code;

  /// Pesan error dari server (bahasa Indonesia).
  final String? message;

  /// Total menurut server (hanya pada PRICE_CHANGED).
  final int? serverTotal;

  /// Timeout atau koneksi putus: server mungkin sudah menyimpan pesanan.
  final bool isNetworkError;

  const CreateOrderResult({
    this.data,
    this.statusCode,
    this.code,
    this.message,
    this.serverTotal,
    this.isNetworkError = false,
  });

  bool get ok => data != null;
}

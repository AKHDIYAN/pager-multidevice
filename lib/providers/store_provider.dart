import 'package:flutter/foundation.dart' hide Category;
import '../models/store_profile.dart';
import '../models/order.dart';
import '../models/cart_refresh.dart';
import '../models/product.dart';
import '../models/report_analytics.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import '../services/storage_service.dart';
import '../services/thermal_printer_service.dart';
import '../utils/uuid_v4.dart';

class StoreProvider with ChangeNotifier {
  final ApiService _api = ApiService();

  // Profile & Onboarding
  StoreProfile _profile = StoreProfile(
    outletName: 'Kedai Kopi Aksiva',
    address: 'Jl. Rinjani No. 12, Semarang',
    phoneNumber: '08562872671',
    receiptCustomText: '',
  );
  bool _hasOnboarded = false;
  bool _isInitialized = false;

  // Catalog
  List<Category> _categories = [];
  List<Product> _products = [];
  int? _selectedCategoryId;
  bool _isLoadingCatalog = false;

  // Cart
  final List<CartItem> _cart = [];
  String _orderType = 'dine_in'; // dine_in, take_away
  String? _tableNo;
  String _customerName = 'Pelanggan';

  // Queue
  List<OrderModel> _activeQueue = [];

  // Reports
  DailySummary? _dailySummary;
  List<RevenueTrendPoint> _revenueTrends = [];
  String _trendPeriod = 'daily';
  List<HourlySalesPoint> _hourlySales = [];
  List<TopProductItem> _topProducts = [];
  List<OrderModel> _transactions = [];
  bool _isLoadingReports = false;

  // Printer
  bool _isPrinterConnected = false;
  String? _connectedPrinterName;

  // Status sinkronisasi terakhir ke server (null = tidak ada masalah)
  String? _syncIssue;

  // Mencegah dua sinkronisasi menu lokal berjalan bersamaan (bisa membuat data dobel)
  bool _isSyncingLocalCatalog = false;

  // clientOrderId untuk percobaan checkout yang belum pasti berhasil (hanya di memori).
  // Dipakai ulang selama isi keranjang sama, supaya "Kirim ulang" tidak membuat pesanan dobel.
  String? _pendingClientOrderId;
  String? _pendingCartSignature;

  // Menggabung muat-ulang yang dipicu event realtime beruntun (mis. 6 catalog_updated sekaligus)
  final _Coalescer _queueReload = _Coalescer();
  final _Coalescer _catalogReload = _Coalescer();

  // Pesan gagal terakhir dari panggil/selesai antrean (null = tidak ada pesan khusus dari server)
  String? _lastQueueActionError;

  // Getters
  StoreProfile get profile => _profile;
  bool get hasOnboarded => _hasOnboarded;
  bool get isInitialized => _isInitialized;
  List<Category> get categories => _categories;
  List<Product> get products {
    if (_selectedCategoryId == null) return _products;
    return _products.where((p) => p.categoryId == _selectedCategoryId).toList();
  }
  List<Product> get filteredProducts => products;
  List<Product> get allProducts => _products;
  int? get selectedCategoryId => _selectedCategoryId;
  bool get isLoadingCatalog => _isLoadingCatalog;
  List<CartItem> get cart => _cart;
  String get orderType => _orderType;
  String? get tableNo => _tableNo;
  String get customerName => _customerName;
  int get cartTotal => _cart.fold(0, (sum, item) => sum + item.subtotal);
  int get cartItemCount => _cart.fold(0, (sum, item) => sum + item.quantity);
  List<OrderModel> get activeQueue => _activeQueue;
  DailySummary? get dailySummary => _dailySummary;
  List<RevenueTrendPoint> get revenueTrends => _revenueTrends;
  String get trendPeriod => _trendPeriod;
  List<HourlySalesPoint> get hourlySales => _hourlySales;
  List<TopProductItem> get topProducts => _topProducts;
  List<OrderModel> get transactions => _transactions;
  bool get isLoadingReports => _isLoadingReports;
  bool get isPrinterConnected => _isPrinterConnected;
  String? get connectedPrinterName => _connectedPrinterName;
  String? get syncIssue => _syncIssue;
  String? get lastQueueActionError => _lastQueueActionError;

  // Init
  Future<void> init() async {
    final savedProfile = StorageService.getStoreProfile();
    if (savedProfile != null) {
      _profile = savedProfile;
      _hasOnboarded = true;
    } else {
      final remoteConfig = await _api.fetchStoreConfig();
      if (remoteConfig != null && remoteConfig.outletName.isNotEmpty) {
        _profile = remoteConfig;
        _hasOnboarded = true;
        await StorageService.saveStoreProfile(remoteConfig);
      } else {
        _hasOnboarded = false;
      }
    }

    _connectedPrinterName = StorageService.getPrinterName();
    checkPrinterStatus();

    await loadCatalog();
    await loadActiveQueue();
    _isInitialized = true;
    notifyListeners();

    // Antrean & menu dari tablet lain muncul otomatis (SSE, cadangan polling 10 dtk)
    RealtimeService.instance.start(onEvent: _onRealtimeEvent);
  }

  void _onRealtimeEvent(String event) {
    switch (event) {
      case 'order_created':
      case 'ticket_updated':
      case 'staff_sync':
      case 'poll':
      case 'resume':
        _queueReload.run(loadActiveQueue);
        break;
      case 'catalog_updated':
        _catalogReload.run(loadCatalog);
        break;
    }
  }

  // 1. Profile Actions
  Future<void> updateProfile(StoreProfile newProfile) async {
    _profile = newProfile;
    _hasOnboarded = true;
    await StorageService.saveStoreProfile(newProfile);
    final ok = await _api.saveStoreConfig(newProfile);
    _reportSync(ok, 'Simpan profil kedai');
    notifyListeners();
  }

  Future<void> updateServerUrl(String url) async {
    await StorageService.saveBaseUrl(url);
    _syncIssue = null;
    RealtimeService.instance.restart();
    await loadCatalog();
    await loadActiveQueue();
    notifyListeners();
  }

  // 2. Catalog Actions
  Future<void> loadCatalog() async {
    _isLoadingCatalog = true;
    notifyListeners();

    final apiCategories = await _api.fetchCategories();
    final categoriesOk = _api.lastFetchOk;
    final apiProducts = await _api.fetchProducts();
    final productsOk = _api.lastFetchOk;

    final cachedCategories = StorageService.getCategories() ?? [];
    final cachedProducts = StorageService.getProducts() ?? [];

    // Server terjangkau -> daftar server dipakai walau kosong (menu terakhir yang dihapus
    // di tablet lain harus ikut hilang). Cache hanya dipakai saat server tidak terjangkau.
    final baseCategories = categoriesOk ? apiCategories : cachedCategories;
    final baseProducts = productsOk ? apiProducts : cachedProducts;

    // Semua produk tetap dipakai, termasuk yang belum punya foto.
    // Menu/kategori yang belum sempat terkirim ke server (id lokal negatif)
    // tetap dipertahankan supaya tidak hilang saat katalog server dimuat ulang.
    if (categoriesOk && productsOk && !_isSyncingLocalCatalog) {
      // Server terjangkau: kirim kategori/menu lokal (id negatif) lalu pakai id dari server
      await _syncLocalCatalog(
        baseCategories,
        baseProducts,
        cachedCategories.where((c) => c.isLocal).toList(),
        cachedProducts.where((p) => p.isLocal).toList(),
      );
    } else {
      _categories = _mergeCategories(
        baseCategories,
        cachedCategories.where((c) => c.isLocal),
      );
      _products = _mergeProducts(
        baseProducts,
        cachedProducts.where((p) => p.isLocal),
      );
    }

    await StorageService.saveCategories(_categories);
    await StorageService.saveProducts(_products);

    _isLoadingCatalog = false;
    notifyListeners();
  }

  /// Kirim kategori & menu lokal ke server, lalu ganti id lokal dengan id server.
  /// Nama dicocokkan tanpa membedakan huruf besar-kecil:
  /// - kategori yang namanya sudah ada di server (atau ditolak 409 karena tablet lain
  ///   baru saja mengirimnya) dipetakan ke kategori server, bukan dikirim lagi;
  /// - menu yang namanya sudah ada di server tidak dikirim lagi (mencegah dobel
  ///   jika respons addProduct sebelumnya hilang).
  Future<void> _syncLocalCatalog(
    List<Category> serverCategories,
    List<Product> serverProducts,
    List<Category> localCategories,
    List<Product> localProducts,
  ) async {
    _isSyncingLocalCatalog = true;
    try {
      var failed = false;
      // jaga-jaga: daftar server tidak boleh berisi item lokal (id negatif)
      final categories = serverCategories.where((c) => !c.isLocal).toList();
      final idMap = <int, int>{}; // id kategori lokal -> id server
      final stillLocalCategories = <Category>[];

      int? findCategoryId(String name) {
        final key = name.toLowerCase();
        for (final c in categories) {
          if (c.name.toLowerCase() == key) return c.id;
        }
        return null;
      }

      for (final local in localCategories) {
        var serverId = findCategoryId(local.name);
        if (serverId == null) {
          final created = await _api.addCategory(local);
          if (created != null) {
            categories.add(created);
            serverId = created.id;
          } else if (_api.lastCategoryDuplicate) {
            // Tablet lain sudah mengirim kategori bernama sama: ambil ulang lalu petakan berdasarkan nama
            final fresh = await _api.fetchCategories();
            if (_api.lastFetchOk) {
              categories
                ..clear()
                ..addAll(fresh);
              serverId = findCategoryId(local.name);
            }
          }
        }
        if (serverId != null) {
          idMap[local.id] = serverId;
        } else {
          stillLocalCategories.add(local);
          failed = true;
        }
      }

      Product remapCategory(Product p) {
        final catId = p.categoryId;
        if (catId == null || !idMap.containsKey(catId)) return p;
        return p.copyWith(categoryId: idMap[catId]);
      }

      final products = serverProducts.where((p) => !p.isLocal).map(remapCategory).toList();
      final stillLocalProducts = <Product>[];
      for (final local in localProducts) {
        final p = remapCategory(local);
        final key = p.name.toLowerCase();
        if (products.any((s) => s.name.toLowerCase() == key)) {
          continue; // sudah ada di server: pakai produk server, jangan kirim lagi
        }
        final catId = p.categoryId;
        if (catId != null && catId < 0) {
          // kategorinya belum tersinkron; tunggu supaya kategori produk tidak hilang
          stillLocalProducts.add(p);
          failed = true;
          continue;
        }
        final created = await _api.addProduct(p);
        if (created != null) {
          products.add(created);
        } else {
          stillLocalProducts.add(p);
          failed = true;
        }
      }

      _categories = [...categories, ...stillLocalCategories];
      _products = [...products, ...stillLocalProducts];

      final selected = _selectedCategoryId;
      if (selected != null && idMap.containsKey(selected)) {
        _selectedCategoryId = idMap[selected];
      }
      if (failed) _reportSync(false, 'Kategori/menu lokal');
    } finally {
      _isSyncingLocalCatalog = false;
    }
  }

  List<Category> _mergeCategories(List<Category> base, Iterable<Category> pending) {
    final existingNames = base.map((c) => c.name.toLowerCase()).toSet();
    return [
      ...base,
      ...pending.where((c) => !existingNames.contains(c.name.toLowerCase())),
    ];
  }

  List<Product> _mergeProducts(List<Product> base, Iterable<Product> pending) {
    final existingNames = base.map((p) => p.name.toLowerCase()).toSet();
    return [
      ...base,
      ...pending.where((p) => !existingNames.contains(p.name.toLowerCase())),
    ];
  }

  void selectCategory(int? id) {
    _selectedCategoryId = id;
    notifyListeners();
  }

  Future<void> addCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final created = await _api.addCategory(Category(
      id: 0,
      name: trimmed,
      sortOrder: _categories.length + 1,
    ));
    final newCat = created ??
        Category(
          id: _localId(),
          name: trimmed,
          sortOrder: _categories.length + 1,
        );
    _categories = [..._categories, newCat];
    await StorageService.saveCategories(_categories);
    _reportSync(created != null, 'Tambah kategori "$trimmed"');
    notifyListeners();
  }

  Future<void> editCategory(int id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx == -1) return;

    final updated = _categories[idx].copyWith(name: trimmed);
    final nextCategories = [..._categories];
    nextCategories[idx] = updated;
    _categories = nextCategories;
    await StorageService.saveCategories(_categories);
    notifyListeners();

    if (id < 0) return; // belum ada di server
    final ok = await _api.updateCategory(updated);
    _reportSync(ok, 'Ubah kategori "$trimmed"');
    notifyListeners();
  }

  Future<void> deleteCategory(int id, {bool deleteProductsUnderCategory = false}) async {
    _categories = _categories.where((c) => c.id != id).toList();
    if (_selectedCategoryId == id) {
      _selectedCategoryId = null;
    }

    var syncOk = true;

    if (deleteProductsUnderCategory) {
      final toDelete = _products.where((p) => p.categoryId == id).toList();
      _products = _products.where((p) => p.categoryId != id).toList();
      for (final p in toDelete) {
        if (!p.isLocal) {
          syncOk = await _api.deleteProduct(p.id) && syncOk;
        }
      }
      await StorageService.saveProducts(_products);
    } else {
      var productsChanged = false;
      final nextProducts = <Product>[];
      for (final p in _products) {
        if (p.categoryId == id) {
          final updatedProduct = p.copyWith(clearCategoryId: true);
          nextProducts.add(updatedProduct);
          productsChanged = true;
          if (!updatedProduct.isLocal) {
            syncOk = await _api.updateProduct(updatedProduct) && syncOk;
          }
        } else {
          nextProducts.add(p);
        }
      }
      if (productsChanged) {
        _products = nextProducts;
        await StorageService.saveProducts(_products);
      }
    }

    await StorageService.saveCategories(_categories);
    if (id > 0) {
      syncOk = await _api.deleteCategory(id) && syncOk;
    }
    _reportSync(syncOk, 'Hapus kategori');
    notifyListeners();
  }

  Future<void> toggleProductAvailability(Product product) async {
    final idx = _products.indexWhere((p) => p.id == product.id);
    if (idx == -1) return;

    final updated = product.copyWith(isAvailable: !product.isAvailable);
    final nextProducts = [..._products];
    nextProducts[idx] = updated;
    _products = nextProducts;
    await StorageService.saveProducts(_products);
    notifyListeners();

    if (updated.isLocal) return; // belum ada di server
    final ok = await _api.updateProduct(updated);
    _reportSync(ok, 'Ubah status "${updated.name}"');
    notifyListeners();
  }

  Future<void> addProduct(Product product) async {
    final created = await _api.addProduct(product);
    final saved = created ?? product.copyWith(id: _localId());
    _products = [..._products, saved];
    await StorageService.saveProducts(_products);
    _reportSync(created != null, 'Tambah menu "${product.name}"');
    notifyListeners();
  }

  Future<void> editProduct(Product product) async {
    final idx = _products.indexWhere((p) => p.id == product.id);
    if (idx == -1) return;

    final nextProducts = [..._products];
    nextProducts[idx] = product;
    _products = nextProducts;
    await StorageService.saveProducts(_products);
    notifyListeners();

    if (product.isLocal) return; // belum ada di server
    final ok = await _api.updateProduct(product);
    _reportSync(ok, 'Simpan menu "${product.name}"');
    notifyListeners();
  }

  Future<void> deleteProduct(int productId) async {
    final idx = _products.indexWhere((p) => p.id == productId);
    final target = idx == -1 ? null : _products[idx];
    _products = _products.where((p) => p.id != productId).toList();
    await StorageService.saveProducts(_products);
    notifyListeners();

    if (target != null && target.isLocal) return; // belum ada di server
    final ok = await _api.deleteProduct(productId);
    _reportSync(ok, 'Hapus menu "${target?.name ?? productId}"');
    notifyListeners();
  }

  // 3. Cart Actions
  void addToCart(
    Product product, {
    String notes = '',
    List<ProductAddon> selectedAddOns = const [],
    int quantity = 1,
  }) {
    if (!product.isAvailable) return;

    final index = _cart.indexWhere(
      (c) => _isSameCartSignature(c, product, notes, selectedAddOns),
    );

    if (index != -1) {
      _cart[index].quantity += quantity;
    } else {
      _cart.add(CartItem(
        product: product,
        quantity: quantity,
        notes: notes.trim(),
        selectedAddOns: List.from(selectedAddOns),
      ));
    }
    notifyListeners();
  }

  bool _isSameCartSignature(
    CartItem c,
    Product product,
    String notes,
    List<ProductAddon> selectedAddOns,
  ) {
    if (c.product.id != product.id) return false;
    if (c.notes.trim() != notes.trim()) return false;
    if (c.selectedAddOns.length != selectedAddOns.length) return false;
    final existingIds = c.selectedAddOns.map((a) => a.id).toSet();
    final newIds = selectedAddOns.map((a) => a.id).toSet();
    return existingIds.containsAll(newIds);
  }

  void updateItemNotes(CartItem item, String notes) {
    final idx = _cart.indexOf(item);
    if (idx == -1) return;

    final trimmed = notes.trim();
    final duplicateIdx = _cart.indexWhere(
      (c) =>
          !identical(c, item) &&
          _isSameCartSignature(c, item.product, trimmed, item.selectedAddOns),
    );

    if (duplicateIdx != -1) {
      _cart[duplicateIdx].quantity += item.quantity;
      _cart.removeAt(idx);
    } else {
      item.notes = trimmed;
    }
    notifyListeners();
  }

  void updateQuantity(CartItem item, int delta) {
    item.quantity += delta;
    if (item.quantity <= 0) {
      _cart.remove(item);
    }
    notifyListeners();
  }

  void clearCart() {
    _cart.clear();
    _tableNo = null;
    notifyListeners();
  }

  void setOrderType(String type) {
    if (_orderType == type) return;
    _orderType = type;
    notifyListeners();
  }

  void setTableNo(String? table) {
    _tableNo = table;
    notifyListeners();
  }

  void setCustomerName(String name) {
    _customerName = name;
    notifyListeners();
  }

  // 4. POS Checkout
  Future<CheckoutResult> checkout({
    required String paymentMethod,
    required int cashPaid,
    String? customerName,
  }) async {
    if (_cart.isEmpty) return const CheckoutResult();

    final targetCustomerName = (customerName != null && customerName.trim().isNotEmpty)
        ? customerName.trim()
        : _customerName;

    final items = _cart.map((c) => c.toJson()).toList();
    final signature = _cart
        .map((c) =>
            '${c.product.id}|${c.quantity}|${c.fullNotes}|${c.selectedAddOns.map((a) => a.id).join(',')}')
        .join(';');
    if (_pendingClientOrderId == null || _pendingCartSignature != signature) {
      _pendingClientOrderId = uuidV4();
      _pendingCartSignature = signature;
    }
    final result = await _api.createOrder(
      paymentMethod: paymentMethod,
      items: items,
      cashPaid: cashPaid,
      customerName: targetCustomerName,
      orderType: _orderType,
      tableNo: _tableNo,
      expectedTotal: cartTotal,
      clientOrderId: _pendingClientOrderId,
    );

    final res = result.data;
    if (res != null) {
      final Map<String, dynamic> orderData = res['ticket'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(res['ticket'])
          : (res['order'] is Map<String, dynamic>
              ? Map<String, dynamic>.from(res['order'])
              : Map<String, dynamic>.from(res));
      if (res['ticketUrl'] != null) {
        orderData['ticketUrl'] = res['ticketUrl'];
      }
      final newOrder = OrderModel.fromJson(orderData);
      _pendingClientOrderId = null;
      _pendingCartSignature = null;
      clearCart();
      _customerName = 'Pelanggan';
      _tableNo = null;
      loadActiveQueue();
      loadReports();
      return CheckoutResult(order: newOrder);
    }

    if (result.isNetworkError) return const CheckoutResult(networkError: true);

    // Harga/menu di tablet usang -> muat ulang katalog, hitung ulang keranjang
    const catalogCodes = {
      'PRICE_CHANGED',
      'PRODUCT_UNAVAILABLE',
      'PRODUCT_NOT_FOUND',
      'ADDON_UNAVAILABLE',
      'PRODUCT_NOT_SYNCED',
      'CASH_INSUFFICIENT',
    };
    if (catalogCodes.contains(result.code)) {
      await loadCatalog();
      final refreshed = refreshCart(_cart, _products);
      _cart
        ..clear()
        ..addAll(refreshed.items);
      notifyListeners();
      return CheckoutResult(
        priceChanged: result.code == 'PRICE_CHANGED',
        code: result.code,
        message: result.message,
        newTotal: cartTotal,
        removedNames: refreshed.removedNames,
      );
    }
    return CheckoutResult(code: result.code, message: result.message);
  }

  // 5. Queue Actions
  Future<void> loadActiveQueue() async {
    _activeQueue = await _api.fetchActiveQueue();
    notifyListeners();
  }

  Future<bool> callQueue(String orderId) async {
    final ok = await _api.callOrder(orderId);
    _lastQueueActionError = _api.lastQueueError;
    // 409: order sudah selesai/dibatalkan → muat ulang supaya hilang dari daftar
    if (ok || _lastQueueActionError != null) await loadActiveQueue();
    return ok;
  }

  // Batal order (perbaikan 9): berhasil -> muat ulang antrean & laporan; 409 -> muat ulang antrean
  Future<bool> cancelQueue(String orderId, String reason) async {
    final ok = await _api.cancelOrder(orderId, reason);
    _lastQueueActionError = _api.lastQueueError;
    if (ok) {
      await loadActiveQueue();
      await loadReports();
    } else if (_lastQueueActionError != null) {
      await loadActiveQueue();
    }
    return ok;
  }

  Future<bool> completeQueue(String orderId) async {
    final ok = await _api.completeOrder(orderId);
    _lastQueueActionError = _api.lastQueueError;
    if (ok) {
      await loadActiveQueue();
      await loadReports();
    } else if (_lastQueueActionError != null) {
      await loadActiveQueue();
    }
    return ok;
  }

  // 6. Reports Actions
  Future<void> setTrendPeriod(String period) async {
    if (_trendPeriod == period) return;
    _trendPeriod = period;
    notifyListeners();
    _revenueTrends = await _api.fetchRevenueTrend(type: _trendPeriod);
    notifyListeners();
  }

  Future<void> loadReports({int trendDays = 7, String? date}) async {
    _isLoadingReports = true;
    notifyListeners();

    _dailySummary = await _api.fetchSummary(date: date);
    _revenueTrends = await _api.fetchRevenueTrend(type: _trendPeriod);
    _hourlySales = await _api.fetchHourlySales(date: date);
    _topProducts = await _api.fetchTopProducts(limit: 5);
    _transactions = await _api.fetchTransactionHistory(date: date);

    _isLoadingReports = false;
    notifyListeners();
  }

  // 7. Thermal Printer Actions
  Future<void> checkPrinterStatus() async {
    _isPrinterConnected = await ThermalPrinterService.isConnected();
    notifyListeners();
  }

  Future<bool> printOrderReceipt(OrderModel order) async {
    final ok = await ThermalPrinterService.printReceipt(
      order: order,
      storeProfile: _profile,
    );
    await checkPrinterStatus();
    return ok;
  }

  /// Id sementara untuk data yang dibuat saat server tidak terjangkau.
  /// Selalu negatif supaya tidak pernah bentrok dengan id dari PostgreSQL.
  int _localId() => -DateTime.now().microsecondsSinceEpoch;

  /// Mencatat hasil sinkronisasi supaya kegagalan tidak lagi senyap.
  void _reportSync(bool ok, String action) {
    _syncIssue = ok ? null : '$action gagal terkirim ke server. Perubahan tersimpan di perangkat saja.';
  }

  void clearSyncIssue() {
    if (_syncIssue == null) return;
    _syncIssue = null;
    notifyListeners();
  }

  // Seed default menu data without emojis
  void _seedDefaultCatalog() {
    _categories = [
      Category(id: 1, name: 'Kopi', sortOrder: 1),
      Category(id: 2, name: 'Non-Kopi', sortOrder: 2),
      Category(id: 3, name: 'Makanan', sortOrder: 3),
      Category(id: 4, name: 'Camilan', sortOrder: 4),
    ];
    _products = [];
  }
}

/// Menjalankan satu tugas async tanpa tumpang tindih: panggilan saat tugas masih
/// berjalan cukup ditandai, lalu tugas diulang satu kali setelah selesai.
class _Coalescer {
  bool _running = false;
  bool _pending = false;

  Future<void> run(Future<void> Function() task) async {
    if (_running) {
      _pending = true;
      return;
    }
    _running = true;
    try {
      do {
        _pending = false;
        await task();
      } while (_pending);
    } finally {
      _running = false;
    }
  }
}

/// Hasil checkout untuk layar POS.
class CheckoutResult {
  /// Terisi bila pesanan berhasil dibuat.
  final OrderModel? order;

  /// Server menolak karena total di tablet beda dengan harga terbaru (409 PRICE_CHANGED).
  final bool priceChanged;

  /// Timeout / koneksi putus: pesanan mungkin sudah masuk di server.
  final bool networkError;

  /// Pesan error dari server.
  final String? message;

  /// Kode error dari server, mis. CASH_INSUFFICIENT.
  final String? code;

  /// Total keranjang setelah dihitung ulang dari katalog terbaru.
  final int? newTotal;

  /// Menu yang dikeluarkan dari keranjang (hilang/habis/add-on hilang).
  final List<String> removedNames;

  const CheckoutResult({
    this.order,
    this.priceChanged = false,
    this.networkError = false,
    this.message,
    this.code,
    this.newTotal,
    this.removedNames = const [],
  });
}

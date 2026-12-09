import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_flutter/main.dart';
import 'package:kasir_flutter/models/product.dart';
import 'package:kasir_flutter/providers/store_provider.dart';
import 'package:kasir_flutter/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    expect(KasirApp, isNotNull);
  });

  test('Product.copyWith supports clearing imageUrl', () {
    final product = Product(
      id: 1,
      name: 'Kopi Susu',
      price: 18000,
      imageUrl: 'https://example.com/kopi.jpg',
    );

    final kept = product.copyWith(name: 'Kopi Susu Aren');
    expect(kept.imageUrl, 'https://example.com/kopi.jpg');

    final cleared = product.copyWith(clearImageUrl: true);
    expect(cleared.imageUrl, isNull);
  });

  test('StoreProvider.updateItemNotes updates and merges cart items without add-ons', () {
    final provider = StoreProvider();
    final product = Product(id: 10, name: 'Americano', price: 15000);

    provider.addToCart(product, quantity: 1);
    provider.addToCart(product, notes: 'Less sugar', quantity: 2);
    expect(provider.cart.length, 2);

    // Tambah catatan pada item tanpa add-on yang awalnya tidak punya catatan
    provider.updateItemNotes(provider.cart.first, 'Less sugar');
    expect(provider.cart.length, 1);
    expect(provider.cart.first.quantity, 3);
    expect(provider.cart.first.notes, 'Less sugar');

    // Ubah catatan menjadi teks baru
    provider.updateItemNotes(provider.cart.first, '  Tanpa es  ');
    expect(provider.cart.first.notes, 'Tanpa es');
  });

  test('StoreProvider catalog mutations replace filteredProducts list reference', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await StorageService.init();

    final provider = StoreProvider();
    final initialList = provider.filteredProducts;

    await provider.addProduct(Product(id: 0, name: 'Es Kopi', price: 18000));
    final afterAdd = provider.filteredProducts;
    expect(identical(initialList, afterAdd), isFalse);
    expect(afterAdd.length, 1);

    await provider.toggleProductAvailability(afterAdd.first);
    final afterToggle = provider.filteredProducts;
    expect(identical(afterAdd, afterToggle), isFalse);
    expect(afterToggle.first.isAvailable, isFalse);

    await provider.deleteProduct(afterToggle.first.id);
    final afterDelete = provider.filteredProducts;
    expect(identical(afterToggle, afterDelete), isFalse);
    expect(afterDelete, isEmpty);
  });
}

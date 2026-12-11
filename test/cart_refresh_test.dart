import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_flutter/models/cart_refresh.dart';
import 'package:kasir_flutter/models/order.dart';
import 'package:kasir_flutter/models/product.dart';

void main() {
  final shotLama = ProductAddon(id: 'shot', name: 'Extra Shot', price: 3000);
  final kopiLama = Product(id: 1, name: 'Kopi Aren', price: 18000, addOns: [shotLama]);

  test('harga & add-on diganti dengan versi katalog terbaru', () {
    final shotBaru = ProductAddon(id: 'shot', name: 'Extra Shot', price: 5000);
    final kopiBaru = Product(id: 1, name: 'Kopi Aren', price: 20000, addOns: [shotBaru]);
    final cart = [CartItem(product: kopiLama, quantity: 2, notes: 'less sugar', selectedAddOns: [shotLama])];

    final r = refreshCart(cart, [kopiBaru]);
    expect(r.removedNames, isEmpty);
    expect(r.items.single.unitPrice, 25000);
    expect(r.items.single.subtotal, 50000);
    expect(r.items.single.quantity, 2);
    expect(r.items.single.notes, 'less sugar');
  });

  test('menu yang hilang, habis, atau add-on-nya hilang dikeluarkan', () {
    final roti = Product(id: 2, name: 'Roti', price: 12000);
    final teh = Product(id: 3, name: 'Teh', price: 8000);
    final cart = [
      CartItem(product: kopiLama, selectedAddOns: [shotLama]),
      CartItem(product: roti),
      CartItem(product: teh),
    ];
    final catalog = [
      Product(id: 1, name: 'Kopi Aren', price: 18000), // add-on "shot" sudah dihapus
      roti.copyWith(isAvailable: false), // habis
      // teh sudah dihapus
    ];

    final r = refreshCart(cart, catalog);
    expect(r.items, isEmpty);
    expect(r.removedNames, ['Kopi Aren', 'Roti', 'Teh']);
  });

  test('menu lokal (id negatif) dipetakan ke menu server berdasarkan nama', () {
    final lokal = Product(id: -1733900000000000, name: 'Es Teh', price: 5000);
    final server = Product(id: 42, name: 'ES TEH', price: 6000);

    final r = refreshCart([CartItem(product: lokal, quantity: 3)], [server]);
    expect(r.removedNames, isEmpty);
    expect(r.items.single.product.id, 42);
    expect(r.items.single.subtotal, 18000);
  });

  test('toJson hanya mengirim productId, quantity, notes, dan id add-on', () {
    final item = CartItem(product: kopiLama, quantity: 2, notes: 'panas', selectedAddOns: [shotLama]);
    expect(item.toJson(), {
      'productId': 1,
      'quantity': 2,
      'notes': 'Extra Shot (+Rp 3000) | panas',
      'selectedAddOns': ['shot'],
    });
  });
}

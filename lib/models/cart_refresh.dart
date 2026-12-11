import 'order.dart';
import 'product.dart';

/// Hasil menyesuaikan keranjang dengan katalog terbaru dari server.
class CartRefreshResult {
  final List<CartItem> items;

  /// Nama menu yang dikeluarkan karena sudah tidak ada, habis, atau add-on-nya hilang.
  final List<String> removedNames;

  const CartRefreshResult(this.items, this.removedNames);
}

/// Hitung ulang keranjang dari katalog terbaru (fungsi murni, diuji di test/).
///
/// - Produk diganti dengan versi katalog (harga terbaru).
/// - Add-on dicocokkan ulang berdasarkan id.
/// - Menu lokal (id negatif) dicocokkan berdasarkan nama, karena id-nya berubah
///   setelah tersinkron ke server.
/// - Menu yang hilang, habis, atau add-on-nya hilang dikeluarkan dari keranjang.
CartRefreshResult refreshCart(List<CartItem> cart, List<Product> catalog) {
  final byId = <int, Product>{for (final p in catalog) p.id: p};
  final items = <CartItem>[];
  final removed = <String>[];

  for (final item in cart) {
    Product? fresh = byId[item.product.id];
    if (fresh == null && item.product.isLocal) {
      final key = item.product.name.toLowerCase();
      for (final p in catalog) {
        if (!p.isLocal && p.name.toLowerCase() == key) {
          fresh = p;
          break;
        }
      }
    }
    if (fresh == null || !fresh.isAvailable) {
      removed.add(item.product.name);
      continue;
    }

    final addOns = <ProductAddon>[];
    var addOnMissing = false;
    for (final selected in item.selectedAddOns) {
      ProductAddon? match;
      for (final a in fresh.addOns) {
        if (a.id == selected.id) {
          match = a;
          break;
        }
      }
      if (match == null) {
        addOnMissing = true;
        break;
      }
      addOns.add(match);
    }
    if (addOnMissing) {
      removed.add(item.product.name);
      continue;
    }

    items.add(CartItem(
      product: fresh,
      quantity: item.quantity,
      notes: item.notes,
      selectedAddOns: addOns,
    ));
  }
  return CartRefreshResult(items, removed);
}

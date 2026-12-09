import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import '../models/order.dart';
import '../models/store_profile.dart';
import 'storage_service.dart';

class ThermalPrinterService {
  /// Alasan terakhir saat operasi Bluetooth gagal, supaya layar bisa
  /// menampilkan penyebabnya alih-alih "gagal" tanpa keterangan.
  static String? _lastError;
  static String? get lastError => _lastError;

  /// Meminta izin Bluetooth. Di Android 12+ ini yang memunculkan dialog izin;
  /// kalau izinnya sudah ada, plugin langsung menjawab true tanpa dialog.
  static Future<bool> ensurePermission() async {
    try {
      final granted = await PrintBluetoothThermal.isPermissionBluetoothGranted;
      _lastError = granted
          ? null
          : 'Izin Bluetooth belum diberikan. Aktifkan izin "Perangkat di sekitar" untuk aplikasi ini.';
      return granted;
    } on PlatformException catch (e) {
      _lastError = e.message ?? 'Gagal meminta izin Bluetooth.';
      return false;
    } catch (e) {
      _lastError = 'Gagal meminta izin Bluetooth: $e';
      return false;
    }
  }

  // Check Bluetooth state
  static Future<bool> isBluetoothEnabled() async {
    if (!await ensurePermission()) return false;
    try {
      final enabled = await PrintBluetoothThermal.bluetoothEnabled;
      if (!enabled) {
        _lastError = 'Bluetooth mati. Nyalakan Bluetooth terlebih dahulu.';
      }
      return enabled;
    } on PlatformException catch (e) {
      _lastError = e.message ?? 'Bluetooth tidak dapat diakses.';
      return false;
    } catch (e) {
      _lastError = 'Bluetooth tidak dapat diakses: $e';
      return false;
    }
  }

  // Get paired Bluetooth devices
  static Future<List<BluetoothInfo>> getPairedDevices() async {
    if (!await ensurePermission()) return [];
    try {
      return await PrintBluetoothThermal.pairedBluetooths;
    } on PlatformException catch (e) {
      _lastError = e.message ?? 'Gagal membaca daftar perangkat Bluetooth.';
      return [];
    } catch (e) {
      _lastError = 'Gagal membaca daftar perangkat Bluetooth: $e';
      return [];
    }
  }

  // Connect to specific Bluetooth MAC address
  static Future<bool> connect(String macAddress) async {
    if (!await ensurePermission()) return false;
    try {
      final connected = await PrintBluetoothThermal.connect(macPrinterAddress: macAddress);
      _lastError = connected ? null : 'Printer menolak koneksi. Pastikan printer menyala dan sudah di-pairing.';
      return connected;
    } on PlatformException catch (e) {
      _lastError = e.message ?? 'Gagal menyambung ke printer.';
      return false;
    } catch (e) {
      _lastError = 'Gagal menyambung ke printer: $e';
      return false;
    }
  }

  static Future<bool> isConnected() async {
    try {
      return await PrintBluetoothThermal.connectionStatus;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> disconnect() async {
    try {
      return await PrintBluetoothThermal.disconnect;
    } catch (e) {
      _lastError = 'Gagal memutus sambungan printer: $e';
      return false;
    }
  }

  // Generate ESC/POS byte commands for order receipt with Pager QR Code
  static Future<List<int>> generateReceiptBytes({
    required OrderModel order,
    required StoreProfile storeProfile,
    int paperSizeMm = 58,
  }) async {
    final profile = await CapabilityProfile.load();
    final paperSize = paperSizeMm == 80 ? PaperSize.mm80 : PaperSize.mm58;
    final generator = Generator(paperSize, profile);
    List<int> bytes = [];

    // 1. Header (Store Name, Address, Phone)
    bytes += generator.text(
      storeProfile.outletName,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size2,
      ),
    );

    if (storeProfile.address.isNotEmpty) {
      bytes += generator.text(
        storeProfile.address,
        styles: const PosStyles(align: PosAlign.center),
      );
    }

    if (storeProfile.phoneNumber.isNotEmpty) {
      bytes += generator.text(
        'Telp/WA: ${storeProfile.phoneNumber}',
        styles: const PosStyles(align: PosAlign.center),
      );
    }

    bytes += generator.hr(ch: '=');

    // 2. Transaction Metadata
    final dateStr = '${order.createdAt.day.toString().padLeft(2, '0')}/${order.createdAt.month.toString().padLeft(2, '0')}/${order.createdAt.year} ${order.createdAt.hour.toString().padLeft(2, '0')}:${order.createdAt.minute.toString().padLeft(2, '0')}';
    bytes += generator.row([
      PosColumn(text: 'Tgl : $dateStr', width: 6),
      PosColumn(text: 'Tipe: ${order.orderType == "dine_in" ? "Dine In" : "Take Away"}', width: 6, styles: const PosStyles(align: PosAlign.right)),
    ]);

    if (order.tableNo != null && order.tableNo!.isNotEmpty) {
      bytes += generator.row([
        PosColumn(text: 'Pelanggan: ${order.customerName}', width: 6),
        PosColumn(text: 'Meja: ${order.tableNo}', width: 6, styles: const PosStyles(align: PosAlign.right)),
      ]);
    } else {
      bytes += generator.text('Pelanggan: ${order.customerName}');
    }

    bytes += generator.hr(ch: '-');

    // 3. Queue Number (Big & Centered)
    bytes += generator.text(
      'NOMOR ANTREAN',
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    bytes += generator.text(
      order.queueNumber,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size3,
        width: PosTextSize.size3,
      ),
    );

    bytes += generator.hr(ch: '-');

    // 4. Items List
    for (var item in order.items) {
      bytes += generator.row([
        PosColumn(
          text: '${item.quantity}x ${item.itemName}',
          width: 8,
          styles: const PosStyles(bold: true),
        ),
        PosColumn(
          text: _formatRupiah(item.subtotal),
          width: 4,
          styles: const PosStyles(align: PosAlign.right),
        ),
      ]);
      if (item.notes != null && item.notes!.isNotEmpty) {
        bytes += generator.text(
          '   * ${item.notes}',
          styles: const PosStyles(fontType: PosFontType.fontB),
        );
      }
    }

    bytes += generator.hr(ch: '-');

    // 5. Total & Payment
    bytes += generator.row([
      PosColumn(text: 'TOTAL', width: 6, styles: const PosStyles(bold: true)),
      PosColumn(
        text: _formatRupiah(order.totalAmount),
        width: 6,
        styles: const PosStyles(align: PosAlign.right, bold: true),
      ),
    ]);

    if (order.paymentMethod.toLowerCase() == 'qris') {
      bytes += generator.row([
        PosColumn(text: 'Metode Bayar', width: 6),
        PosColumn(
          text: 'QRIS (LUNAS)',
          width: 6,
          styles: const PosStyles(align: PosAlign.right, bold: true),
        ),
      ]);
    } else {
      bytes += generator.row([
        PosColumn(text: 'Bayar (TUNAI)', width: 6),
        PosColumn(
          text: _formatRupiah(order.cashPaid > 0 ? order.cashPaid : order.totalAmount),
          width: 6,
          styles: const PosStyles(align: PosAlign.right),
        ),
      ]);
      if (order.cashPaid > order.totalAmount) {
        bytes += generator.row([
          PosColumn(text: 'KEMBALIAN', width: 6),
          PosColumn(
            text: _formatRupiah(order.cashPaid - order.totalAmount),
            width: 6,
            styles: const PosStyles(align: PosAlign.right),
          ),
        ]);
      }
    }

    bytes += generator.hr(ch: '=');

    // 6. Digital Pager Section & QR Code
    final customerUrl = order.ticketUrl ?? '${StorageService.getBaseUrl()}/t/${order.token}';
    bytes += generator.text(
      'PAGER DIGITAL PESANAN',
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    
    // QR Code
    bytes += generator.qrcode(
      customerUrl,
      size: QRSize.size4,
      cor: QRCorrection.M,
    );

    bytes += generator.text(
      'Scan QR di atas dengan kamera HP',
      styles: const PosStyles(align: PosAlign.center),
    );
    bytes += generator.text(
      'untuk pantau pesanan & bel siap ambil',
      styles: const PosStyles(align: PosAlign.center),
    );

    bytes += generator.hr(ch: '=');

    // 7. Custom Footer Notes (WiFi, Social media, etc.)
    // Penutup struk hanya memakai teks dari profil kedai. Aplikasi tidak lagi
    // menambahkan kalimat apa pun, termasuk baris terima kasih bawaan.
    final customText = storeProfile.receiptCustomText.trim();
    if (customText.isNotEmpty) {
      bytes += generator.text(
        customText,
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
    }

    // Feed paper & Cut
    // Printer tanpa pemotong otomatis kerap menarik kertas panjang begitu
    // menerima perintah cut, jadi perintah itu hanya dikirim kalau memang ada.
    final hasCutter = StorageService.getPrinterHasCutter();
    bytes += generator.feed(hasCutter ? 3 : 2);
    if (hasCutter) {
      bytes += generator.cut();
    }

    return bytes;
  }

  // Print Order to connected Bluetooth printer
  static Future<bool> printReceipt({
    required OrderModel order,
    required StoreProfile storeProfile,
  }) async {
    // Izin diminta di sini juga, supaya cetak dari layar kasir tidak gagal
    // diam-diam kalau pengguna belum pernah membuka Pengaturan Printer.
    if (!await ensurePermission()) return false;

    final isConn = await isConnected();
    if (!isConn) {
      final savedMac = StorageService.getPrinterAddress();
      if (savedMac != null && savedMac.isNotEmpty) {
        final reconnected = await connect(savedMac);
        if (!reconnected) return false;
      } else {
        _lastError = 'Belum ada printer tersimpan. Buka Pengaturan Printer untuk memilih printer.';
        return false;
      }
    }

    final paperSize = StorageService.getPaperSize();
    final bytes = await generateReceiptBytes(
      order: order,
      storeProfile: storeProfile,
      paperSizeMm: paperSize,
    );

    final res = await PrintBluetoothThermal.writeBytes(bytes);
    return res;
  }

  static String _formatRupiah(int amount) {
    return 'Rp ${amount.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}';
  }
}

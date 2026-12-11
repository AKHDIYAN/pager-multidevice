import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'auth_service.dart';
import 'sse_parser.dart';
import 'storage_service.dart';

typedef RealtimeEventHandler = void Function(String event);

/// Sinkron antrean antar-tablet lewat SSE `GET /api/v1/staff/stream`.
///
/// - Token dikirim di header `Authorization: Bearer`, tidak pernah di query string.
/// - Setiap event diteruskan ke [RealtimeEventHandler] (nama event saja).
/// - Stream dianggap tersambung setelah byte pertama diterima (termasuk `:ping`).
/// - Putus → reconnect dengan jeda 2 dtk, berlipat sampai maks. 30 dtk.
///   Selama putus, polling cadangan memanggil handler dengan event `poll` setiap 10 dtk.
/// - Tidak ada data 30 dtk (heartbeat server tiap 10 dtk) → dianggap putus.
/// - 401 → stream berhenti lalu [AuthService.handleUnauthorized].
/// - App ke background (paused/detached) → koneksi ditutup; kembali (resumed) →
///   langsung tersambung lagi + event `resume`. `inactive` diabaikan.
/// - Web: BrowserClient tidak men-stream respons, jadi hanya polling 10 dtk.
class RealtimeService with WidgetsBindingObserver {
  RealtimeService._();
  static final RealtimeService instance = RealtimeService._();

  static const Duration _minDelay = Duration(seconds: 2);
  static const Duration _maxDelay = Duration(seconds: 30);
  static const Duration _idleTimeout = Duration(seconds: 30);
  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _pollInterval = Duration(seconds: 10);

  RealtimeEventHandler? _onEvent;
  bool _started = false;
  bool _paused = false;
  bool _connected = false;
  Duration _delay = _minDelay;

  // Naik setiap koneksi dibuang; callback dari koneksi lama diabaikan.
  int _generation = 0;

  http.Client? _client;
  StreamSubscription<String>? _subscription;
  Timer? _reconnectTimer;
  Timer? _idleTimer;
  Timer? _pollTimer;

  bool get isConnected => _connected;

  /// Aman dipanggil berkali-kali; panggilan berikutnya hanya mengganti handler.
  void start({required RealtimeEventHandler onEvent}) {
    _onEvent = onEvent;
    if (_started) return;
    _started = true;
    _paused = false;
    _delay = _minDelay;
    WidgetsBinding.instance.addObserver(this);
    _connect();
  }

  /// Aman dipanggil berkali-kali, termasuk dari alur 401
  /// (RealtimeService → handleUnauthorized → _endSession → stop): panggilan kedua tidak berbuat apa-apa.
  void stop() {
    if (!_started) return;
    _started = false;
    _paused = false;
    WidgetsBinding.instance.removeObserver(this);
    _closeConnection();
    _stopPolling();
  }

  /// Sambung ulang dari awal (mis. setelah URL server diganti).
  void restart() {
    if (!_started) return;
    _closeConnection();
    _stopPolling();
    _delay = _minDelay;
    if (!_paused) _connect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_started) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_paused) return;
        _paused = true;
        _closeConnection();
        _stopPolling();
        break;
      case AppLifecycleState.resumed:
        if (!_paused) return;
        _paused = false;
        _delay = _minDelay;
        _connect();
        _emit('resume');
        break;
      default:
        break; // inactive / hidden diabaikan
    }
  }

  Future<void> _connect() async {
    if (!_started || _paused) return;

    // Sampai byte pertama diterima, anggap putus: polling cadangan jalan.
    _startPolling();
    if (kIsWeb) return; // web: polling saja

    final token = AuthService.token;
    if (token == null) return;

    final gen = ++_generation;
    final client = http.Client();
    _client = client;

    try {
      final request = http.Request('GET', Uri.parse('${StorageService.getBaseUrl()}/api/v1/staff/stream'))
        ..headers['Authorization'] = 'Bearer $token'
        ..headers['Accept'] = 'text/event-stream'
        ..headers['Cache-Control'] = 'no-cache';
      final response = await client.send(request).timeout(_connectTimeout);
      if (gen != _generation) return; // koneksi ini sudah dibuang

      if (response.statusCode == 401) {
        stop(); // hentikan dulu supaya stop() dari _endSession tidak berbuat apa-apa
        AuthService.handleUnauthorized();
        return;
      }
      if (response.statusCode != 200) {
        _onDisconnected(gen);
        return;
      }

      final parser = SseParser();
      _armIdleTimer(gen);
      _subscription = response.stream.transform(utf8.decoder).listen(
        (chunk) {
          if (gen != _generation) return;
          if (!_connected) {
            _connected = true;
            _delay = _minDelay;
            _stopPolling();
          }
          _armIdleTimer(gen);
          for (final event in parser.add(chunk)) {
            _emit(event.event);
          }
        },
        onError: (Object _) => _onDisconnected(gen),
        onDone: () => _onDisconnected(gen),
        cancelOnError: true,
      );
    } catch (_) {
      _onDisconnected(gen);
    }
  }

  void _onDisconnected(int gen) {
    if (gen != _generation || !_started) return;
    _closeConnection();
    if (_paused) return;
    _startPolling();
    _reconnectTimer = Timer(_delay, () {
      _reconnectTimer = null;
      _connect();
    });
    final next = _delay * 2;
    _delay = next > _maxDelay ? _maxDelay : next;
  }

  void _armIdleTimer(int gen) {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTimeout, () => _onDisconnected(gen));
  }

  void _closeConnection() {
    _generation++;
    _connected = false;
    _subscription?.cancel();
    _subscription = null;
    _client?.close();
    _client = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _startPolling() {
    if (_pollTimer != null || !_started || _paused) return;
    _pollTimer = Timer.periodic(_pollInterval, (_) => _emit('poll'));
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _emit(String event) {
    final handler = _onEvent;
    if (handler == null || !_started) return;
    try {
      handler(event);
    } catch (e) {
      debugPrint('RealtimeService handler error: $e');
    }
  }
}

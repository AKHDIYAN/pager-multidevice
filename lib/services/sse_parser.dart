/// Satu event Server-Sent Events (SSE) yang sudah lengkap.
class SseEvent {
  final String event;
  final String data;

  const SseEvent(this.event, this.data);

  @override
  String toString() => 'SseEvent($event, $data)';
}

/// Parser SSE murni (tanpa dependency Flutter) supaya bisa diuji dengan unit test.
///
/// Terima potongan teks apa adanya dari stream lewat [add]; hasilnya event yang
/// sudah lengkap. Baris yang terpotong di tengah disimpan sampai potongan berikutnya.
/// - Akhir baris `\n` dan `\r\n` dikenali.
/// - Baris yang diawali `:` adalah komentar (misalnya heartbeat `:ping`) dan diabaikan.
/// - Beberapa baris `data:` dalam satu event digabung dengan `\n`.
/// - Baris kosong mengakhiri satu event; tanpa baris `event:`, namanya `message`.
class SseParser {
  String _buffer = '';
  String? _eventName;
  final List<String> _dataLines = [];

  List<SseEvent> add(String chunk) {
    _buffer += chunk;
    final events = <SseEvent>[];
    var newline = _buffer.indexOf('\n');
    while (newline >= 0) {
      var line = _buffer.substring(0, newline);
      _buffer = _buffer.substring(newline + 1);
      if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
      _processLine(line, events);
      newline = _buffer.indexOf('\n');
    }
    return events;
  }

  /// Kosongkan semua sisa data (dipakai saat koneksi baru dibuka).
  void reset() {
    _buffer = '';
    _eventName = null;
    _dataLines.clear();
  }

  void _processLine(String line, List<SseEvent> events) {
    if (line.isEmpty) {
      if (_dataLines.isNotEmpty) {
        final name = _eventName;
        events.add(SseEvent(
          name == null || name.isEmpty ? 'message' : name,
          _dataLines.join('\n'),
        ));
      }
      _eventName = null;
      _dataLines.clear();
      return;
    }
    if (line.startsWith(':')) return; // komentar / heartbeat

    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);

    if (field == 'event') {
      _eventName = value;
    } else if (field == 'data') {
      _dataLines.add(value);
    }
    // field lain (id, retry) tidak dipakai aplikasi ini
  }
}

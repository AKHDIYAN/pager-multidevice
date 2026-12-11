import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_flutter/services/sse_parser.dart';

void main() {
  group('SseParser', () {
    test('satu event lengkap', () {
      final events = SseParser().add('event: order_created\ndata: {"a":1}\n\n');
      expect(events.length, 1);
      expect(events.first.event, 'order_created');
      expect(events.first.data, '{"a":1}');
    });

    test('event terpotong di beberapa chunk (termasuk di tengah baris)', () {
      final parser = SseParser();
      expect(parser.add('event: ticket_upd'), isEmpty);
      expect(parser.add('ated\ndata: {"tick'), isEmpty);
      expect(parser.add('et":2}\n'), isEmpty);
      final events = parser.add('\n');
      expect(events.length, 1);
      expect(events.first.event, 'ticket_updated');
      expect(events.first.data, '{"ticket":2}');
    });

    test('akhir baris \\r\\n, termasuk \\r dan \\n di chunk berbeda', () {
      final parser = SseParser();
      expect(parser.add('event: staff_sync\r'), isEmpty);
      final events = parser.add('\ndata: {}\r\n\r\n');
      expect(events.length, 1);
      expect(events.first.event, 'staff_sync');
      expect(events.first.data, '{}');
    });

    test('beberapa baris data digabung dengan \\n', () {
      final events = SseParser().add('event: x\ndata: baris1\ndata: baris2\ndata:baris3\n\n');
      expect(events.single.data, 'baris1\nbaris2\nbaris3');
    });

    test(':ping dan komentar lain diabaikan', () {
      final parser = SseParser();
      expect(parser.add(':ping\n\n'), isEmpty);
      expect(parser.add(': komentar\n\n'), isEmpty);
      final events = parser.add(':ping\nevent: a\ndata: 1\n\n');
      expect(events.single.event, 'a');
      expect(events.single.data, '1');
    });

    test('event tanpa baris event: bernama "message"', () {
      final events = SseParser().add('data: halo\n\n');
      expect(events.single.event, 'message');
      expect(events.single.data, 'halo');
    });

    test('dua event dalam satu chunk', () {
      final events = SseParser().add(
        'event: order_created\ndata: {"n":1}\n\nevent: ticket_updated\ndata: {"n":2}\n\n',
      );
      expect(events.map((e) => e.event).toList(), ['order_created', 'ticket_updated']);
      expect(events.map((e) => e.data).toList(), ['{"n":1}', '{"n":2}']);
    });

    test('nama event tidak terbawa ke event berikutnya; reset membuang sisa', () {
      final parser = SseParser();
      final events = parser.add('event: a\ndata: 1\n\ndata: 2\n\n');
      expect(events.map((e) => e.event).toList(), ['a', 'message']);
      expect(parser.add('event: b\ndata: 3'), isEmpty);
      parser.reset();
      expect(parser.add('\n\n'), isEmpty);
    });
  });
}

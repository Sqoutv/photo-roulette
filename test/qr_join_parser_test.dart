import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/utils/qr_join_parser.dart';

void main() {
  group('QrJoinParser', () {
    test('formats and parses photoroulette:// URIs', () {
      final formatted = QrJoinParser.format('192.168.178.42', 8765);
      expect(formatted, 'photoroulette://192.168.178.42:8765');

      final parsed = QrJoinParser.parse(formatted);
      expect(parsed, isNotNull);
      expect(parsed!.hostIp, '192.168.178.42');
      expect(parsed.port, 8765);
    });

    test('parses plain IP:port and http://IP:port with whitespace', () {
      final plain = QrJoinParser.parse(' 10.0.0.5:8765 ');
      expect(plain, isNotNull);
      expect(plain!.hostIp, '10.0.0.5');
      expect(plain.port, 8765);

      final httpUrl = QrJoinParser.parse('http://172.20.10.2:9000/join');
      expect(httpUrl, isNotNull);
      expect(httpUrl!.hostIp, '172.20.10.2');
      expect(httpUrl.port, 9000);
    });

    test('rejects malformed payloads and out-of-range ports', () {
      expect(QrJoinParser.parse(null), isNull);
      expect(QrJoinParser.parse(''), isNull);
      expect(QrJoinParser.parse('192.168.1.1'), isNull);
      expect(QrJoinParser.parse('192.168.1.1:0'), isNull);
      expect(QrJoinParser.parse('192.168.1.1:70000'), isNull);
      expect(QrJoinParser.parse('hello world:8765'), isNull);
    });
  });
}

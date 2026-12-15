import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/services/remote_scan_bridge.dart';

void main() {
  group('RemoteScanEvent.fromMap', () {
    test('parses a valid phone scan payload', () {
      final event = RemoteScanEvent.fromMap({
        'barcode': '8901234567890',
        'targetMode': RemoteScanTarget.billing,
        'scanId': '1700000000000',
      });

      expect(event, isNotNull);
      expect(event!.barcode, '8901234567890');
      expect(event.targetMode, RemoteScanTarget.billing);
      expect(event.scanId, '1700000000000');
    });

    test('defaults a blank targetMode to billing', () {
      final event = RemoteScanEvent.fromMap({
        'barcode': '8901234567890',
        'scanId': '42',
        'targetMode': '   ',
      });

      expect(event, isNotNull);
      expect(event!.targetMode, RemoteScanTarget.billing);
    });

    test('rejects payloads missing a barcode or scanId', () {
      expect(RemoteScanEvent.fromMap(null), isNull);
      expect(RemoteScanEvent.fromMap({'scanId': '1'}), isNull);
      expect(RemoteScanEvent.fromMap({'barcode': '8901234567890'}), isNull);
      expect(
        RemoteScanEvent.fromMap({'barcode': '   ', 'scanId': '1'}),
        isNull,
      );
    });
  });

  group('RemoteScanBridge.watchScans', () {
    test('returns an empty stream for an empty uid', () async {
      final bridge = RemoteScanBridge();
      expect(await bridge.watchScans('').isEmpty, isTrue);
    });
  });
}

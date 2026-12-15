import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/utils/barcode_validator.dart';

void main() {
  group('GS1 check digits', () {
    test('valid EAN-13', () {
      expect(BarcodeValidator.validate('8906116951163', format: 'ean_13'),
          '8906116951163');
      expect(BarcodeValidator.validate('4006381333931', format: 'EAN_13'),
          '4006381333931');
    });

    test('invalid EAN-13 check digit is rejected', () {
      expect(BarcodeValidator.validate('8906116951164', format: 'ean_13'),
          isNull);
    });

    test('valid and invalid UPC-A', () {
      expect(BarcodeValidator.validate('036000291452', format: 'upc_a'),
          '036000291452');
      expect(BarcodeValidator.validate('036000291453', format: 'upc_a'),
          isNull);
    });

    test('valid and invalid EAN-8', () {
      expect(BarcodeValidator.validate('73513537', format: 'ean_8'),
          '73513537');
      expect(BarcodeValidator.validate('73513538', format: 'ean_8'), isNull);
    });

    test('valid and invalid UPC-E', () {
      expect(BarcodeValidator.expandUpcE('04252614'), '042100005264');
      expect(BarcodeValidator.validate('04252614', format: 'upc_e'),
          '04252614');
      expect(BarcodeValidator.validate('04252615', format: 'upc_e'), isNull);
    });
  });

  group('false reads', () {
    test('6 digit numeric read is rejected', () {
      expect(BarcodeValidator.validate('238240', format: 'itf'), isNull);
      expect(BarcodeValidator.validate('238240', format: 'code_128'), isNull);
    });

    test('too short codes are rejected', () {
      expect(BarcodeValidator.validate('AB123', format: 'code_128'), isNull);
    });

    test('text codes need CODE_128 or QR', () {
      expect(BarcodeValidator.validate('ABC12345', format: 'code_128'),
          'ABC12345');
      expect(BarcodeValidator.validate('ABC12345', format: 'code_39'), isNull);
      expect(BarcodeValidator.validate('ABC12345'), isNull);
    });

    test('internal numeric SKU only from CODE_128', () {
      expect(BarcodeValidator.validate('1234567890', format: 'code_128'),
          '1234567890');
      expect(BarcodeValidator.validate('1234567890', format: 'itf'), isNull);
    });
  });

  group('BarcodeConsensus', () {
    final t0 = DateTime(2026, 1, 1, 12);

    test('confirms on the second read inside the window', () {
      final c = BarcodeConsensus();
      expect(c.add('8906116951163', now: t0), isNull);
      expect(
        c.add('8906116951163', now: t0.add(const Duration(milliseconds: 300))),
        '8906116951163',
      );
    });

    test('does not confirm when reads are too far apart', () {
      final c = BarcodeConsensus();
      expect(c.add('8906116951163', now: t0), isNull);
      expect(
        c.add('8906116951163', now: t0.add(const Duration(milliseconds: 700))),
        isNull,
      );
    });

    test('different codes do not confirm each other', () {
      final c = BarcodeConsensus();
      expect(c.add('8906116951163', now: t0), isNull);
      expect(
        c.add('4006381333931', now: t0.add(const Duration(milliseconds: 100))),
        isNull,
      );
    });

    test('reset clears pending reads', () {
      final c = BarcodeConsensus();
      c.add('8906116951163', now: t0);
      c.reset();
      expect(
        c.add('8906116951163', now: t0.add(const Duration(milliseconds: 100))),
        isNull,
      );
    });
  });
}
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';

void main() {
  group('ExpiryCalculator Tests', () {
    final refDate = DateTime(2026, 6, 15);

    test(
      'calculateExpiryDate prefers explicit expiry date over expiryDays',
      () {
        final explicit = DateTime(2026, 12, 31);
        final base = DateTime(2026, 6, 15);
        final result = ExpiryCalculator.calculateExpiryDate(
          explicitExpiryDate: explicit,
          baseDate: base,
          expiryDays: 30,
        );
        expect(result, equals(explicit));
      },
    );

    test(
      'calculateExpiryDate computes baseDate + expiryDays when explicit is null',
      () {
        final base = DateTime(2026, 6, 15);
        final result = ExpiryCalculator.calculateExpiryDate(
          explicitExpiryDate: null,
          baseDate: base,
          expiryDays: 10,
        );
        expect(result, equals(DateTime(2026, 6, 25)));
      },
    );

    test('calculateExpiryDate returns null when both are null', () {
      final base = DateTime(2026, 6, 15);
      final result = ExpiryCalculator.calculateExpiryDate(
        explicitExpiryDate: null,
        baseDate: base,
        expiryDays: null,
      );
      expect(result, isNull);
    });

    test('getStatus returns noExpiry when expiryDate is null', () {
      final status = ExpiryCalculator.getStatus(null, referenceDate: refDate);
      expect(status, equals(ExpiryStatus.noExpiry));
    });

    test('getStatus returns expired when expiryDate is in the past', () {
      final pastDate = DateTime(2026, 6, 10);
      final status = ExpiryCalculator.getStatus(
        pastDate,
        referenceDate: refDate,
      );
      expect(status, equals(ExpiryStatus.expired));
    });

    test(
      'getStatus returns expiringSoon when expiryDate is within 7 days (0 to 7)',
      () {
        // Same day (0 days)
        expect(
          ExpiryCalculator.getStatus(
            DateTime(2026, 6, 15),
            referenceDate: refDate,
          ),
          equals(ExpiryStatus.expiringSoon),
        );

        // 3 days away
        expect(
          ExpiryCalculator.getStatus(
            DateTime(2026, 6, 18),
            referenceDate: refDate,
          ),
          equals(ExpiryStatus.expiringSoon),
        );

        // Exactly 7 days away
        expect(
          ExpiryCalculator.getStatus(
            DateTime(2026, 6, 22),
            referenceDate: refDate,
          ),
          equals(ExpiryStatus.expiringSoon),
        );
      },
    );

    test('getStatus returns safe when expiryDate is more than 7 days away', () {
      // 8 days away
      expect(
        ExpiryCalculator.getStatus(
          DateTime(2026, 6, 23),
          referenceDate: refDate,
        ),
        equals(ExpiryStatus.safe),
      );

      // 30 days away
      expect(
        ExpiryCalculator.getStatus(
          DateTime(2026, 7, 15),
          referenceDate: refDate,
        ),
        equals(ExpiryStatus.safe),
      );
    });

    test('getDaysRemaining calculates correct day difference', () {
      expect(
        ExpiryCalculator.getDaysRemaining(
          DateTime(2026, 6, 20),
          referenceDate: refDate,
        ),
        equals(5),
      );
      expect(
        ExpiryCalculator.getDaysRemaining(
          DateTime(2026, 6, 10),
          referenceDate: refDate,
        ),
        equals(-5),
      );
      expect(
        ExpiryCalculator.getDaysRemaining(null, referenceDate: refDate),
        isNull,
      );
    });
  });
}

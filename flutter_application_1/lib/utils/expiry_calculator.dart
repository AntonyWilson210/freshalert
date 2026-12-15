enum ExpiryStatus { expired, expiringSoon, safe, noExpiry }

class ExpiryCalculator {
  /// Calculates the effective expiry date.
  /// Uses explicit [explicitExpiryDate] when provided,
  /// otherwise calculates [baseDate] + [expiryDays] (if [expiryDays] is provided).
  static DateTime? calculateExpiryDate({
    DateTime? explicitExpiryDate,
    required DateTime baseDate,
    int? expiryDays,
  }) {
    if (explicitExpiryDate != null) {
      return explicitExpiryDate;
    }
    if (expiryDays != null) {
      return baseDate.add(Duration(days: expiryDays));
    }
    return null;
  }

  /// Normalizes a DateTime to start of day (midnight) for accurate day comparisons.
  static DateTime _dateOnly(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }

  /// Returns the number of days remaining until expiry relative to [referenceDate].
  /// Returns null if [expiryDate] is null.
  static int? getDaysRemaining(
    DateTime? expiryDate, {
    DateTime? referenceDate,
  }) {
    if (expiryDate == null) return null;
    final now = _dateOnly(referenceDate ?? DateTime.now());
    final expiry = _dateOnly(expiryDate);
    return expiry.difference(now).inDays;
  }

  /// Determines the [ExpiryStatus] for a given [expiryDate] relative to [referenceDate].
  /// - [ExpiryStatus.noExpiry] if expiryDate is null.
  /// - [ExpiryStatus.expired] if expiryDate is in the past (daysRemaining < 0).
  /// - [ExpiryStatus.expiringSoon] if daysRemaining is between 0 and 7 (inclusive).
  /// - [ExpiryStatus.safe] if daysRemaining > 7.
  static ExpiryStatus getStatus(
    DateTime? expiryDate, {
    DateTime? referenceDate,
  }) {
    if (expiryDate == null) {
      return ExpiryStatus.noExpiry;
    }

    final daysRemaining = getDaysRemaining(
      expiryDate,
      referenceDate: referenceDate,
    );
    if (daysRemaining == null) {
      return ExpiryStatus.noExpiry;
    }

    if (daysRemaining < 0) {
      return ExpiryStatus.expired;
    } else if (daysRemaining <= 7) {
      return ExpiryStatus.expiringSoon;
    } else {
      return ExpiryStatus.safe;
    }
  }
}

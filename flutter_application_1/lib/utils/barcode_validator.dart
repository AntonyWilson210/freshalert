/// Retail barcode validation helpers shared by the scanners.
///
/// Pure Dart (no web or Flutter imports) so it can be unit tested on the VM.
library;

class BarcodeValidator {
  const BarcodeValidator._();

  static final RegExp _digitsOnly = RegExp(r'^\d+$');

  /// Returns the trimmed [raw] code if it is a trustworthy read, otherwise null.
  ///
  /// [format] is the decoder's format name (e.g. `ean_13`, `EAN_13`, `code_128`).
  /// Text (non-numeric) codes are only accepted from CODE_128 or QR_CODE, so a
  /// decoder must tell us the format for them to pass.
  static String? validate(String? raw, {String? format}) {
    if (raw == null) return null;
    final code = raw.trim();

    // Minimum length guard. Every valid EAN-8 / UPC-E code is 8 characters,
    // so anything under 6 can never pass the check-digit rules anyway.
    if (code.length < 6) return null;

    final fmt = _normalizeFormat(format);

    if (_digitsOnly.hasMatch(code)) {
      return _isValidNumeric(code, fmt) ? code : null;
    }
    return (fmt == 'code128' || fmt == 'qrcode') ? code : null;
  }

  static bool _isValidNumeric(String code, String? fmt) {
    switch (code.length) {
      case 8:
        return isValidEan8(code) || isValidUpcE(code);
      case 12:
        return isValidUpcA(code);
      case 13:
        return isValidEan13(code);
      case 14:
        return isValidGtin14(code);
      default:
        // Shop-printed internal numeric SKUs (Code 128) or numeric QR text.
        // 6-7 digit numeric reads are always rejected (the "238240" case).
        if (fmt == 'qrcode') return true;
        return fmt == 'code128' && code.length >= 8;
    }
  }

  static bool isValidEan13(String code) =>
      code.length == 13 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidEan8(String code) =>
      code.length == 8 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidUpcA(String code) =>
      code.length == 12 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidGtin14(String code) =>
      code.length == 14 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  /// UPC-E (8 digits: number system 0/1 + 6 digits + check digit).
  /// Expands to UPC-A and verifies the check digit there.
  static bool isValidUpcE(String code) {
    final expanded = expandUpcE(code);
    return expanded != null && isValidUpcA(expanded);
  }

  /// Expands an 8-digit UPC-E code to its 12-digit UPC-A form, or null.
  static String? expandUpcE(String code) {
    if (code.length != 8 || !_digitsOnly.hasMatch(code)) return null;
    final ns = code[0];
    if (ns != '0' && ns != '1') return null;

    final d = code.substring(1, 7);
    final check = code[7];
    final last = d[5];

    final String body;
    switch (last) {
      case '0':
      case '1':
      case '2':
        body = '${d[0]}${d[1]}${last}00' '00${d[2]}${d[3]}${d[4]}';
      case '3':
        body = '${d[0]}${d[1]}${d[2]}00' '000${d[3]}${d[4]}';
      case '4':
        body = '${d[0]}${d[1]}${d[2]}${d[3]}0' '0000${d[4]}';
      default:
        body = '${d[0]}${d[1]}${d[2]}${d[3]}${d[4]}' '0000$last';
    }
    return '$ns$body$check';
  }

  /// GS1 modulo-10: from the digit left of the check digit, weights go
  /// 3, 1, 3, 1 ... moving left. Works for EAN-8/13, UPC-A and GTIN-14.
  static bool _gs1CheckOk(String digits) {
    var sum = 0;
    var weight = 3;
    for (var i = digits.length - 2; i >= 0; i--) {
      sum += (digits.codeUnitAt(i) - 48) * weight;
      weight = weight == 3 ? 1 : 3;
    }
    final expected = (10 - sum % 10) % 10;
    return expected == digits.codeUnitAt(digits.length - 1) - 48;
  }

  static String? _normalizeFormat(String? format) {
    if (format == null) return null;
    final f = format.toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '');
    return f.isEmpty ? null : f;
  }
}

/// Requires the same validated code to be read [requiredReads] times within
/// [window] before it is confirmed. Different codes never confirm each other.
class BarcodeConsensus {
  BarcodeConsensus({
    this.requiredReads = 2,
    this.window = const Duration(milliseconds: 600),
  });

  final int requiredReads;
  final Duration window;
  final Map<String, List<DateTime>> _reads = {};

  /// Records a read. Returns [code] when it is confirmed, otherwise null.
  String? add(String code, {DateTime? now}) {
    final t = now ?? DateTime.now();

    _reads.forEach((_, times) {
      times.removeWhere((x) => t.difference(x) > window);
    });
    _reads.removeWhere((_, times) => times.isEmpty);

    final times = _reads.putIfAbsent(code, () => <DateTime>[]);
    times.add(t);

    if (times.length >= requiredReads) {
      _reads.clear();
      return code;
    }
    return null;
  }

  void reset() => _reads.clear();
}
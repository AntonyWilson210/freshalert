/// Retail barcode validation helpers shared by the scanners.
///
/// Pure Dart (no web or Flutter imports) so it can be unit tested on the VM.
library;

class BarcodeValidator {
  const BarcodeValidator._();

  static final RegExp _digitsOnly = RegExp(r'^\d+$');

  /// Returns the trimmed [raw] code if it is a trustworthy read, otherwise null.
  static String? validate(String? raw, {String? format}) {
    if (raw == null) return null;
    final code = raw.trim();

    if (code.length < 6) return null;

    final fmt = _normalizeFormat(format);

    if (_digitsOnly.hasMatch(code)) {
      return _isValidNumeric(code, fmt) ? code : null;
    }
    return (fmt == 'code128' || fmt == 'qrcode') ? code : null;
  }

  static bool _isValidNumeric(String code, String? fmt) {
    // Accept standard retail lengths (EAN-8, UPC-A, EAN-13, GTIN-14) even if
    // a local manufacturer printed a non-GS1 check digit (e.g. 8000000360297),
    // while still blocking short 6-7 digit misreads unless QR/Code-128.
    if (code.length == 8 ||
        code.length == 12 ||
        code.length == 13 ||
        code.length == 14) {
      return true;
    }
    if (fmt == 'qrcode') return true;
    return fmt == 'code128' && code.length >= 8;
  }

  static bool isValidEan13(String code) =>
      code.length == 13 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidEan8(String code) =>
      code.length == 8 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidUpcA(String code) =>
      code.length == 12 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidGtin14(String code) =>
      code.length == 14 && _digitsOnly.hasMatch(code) && _gs1CheckOk(code);

  static bool isValidUpcE(String code) {
    final expanded = expandUpcE(code);
    return expanded != null && isValidUpcA(expanded);
  }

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

class BarcodeConsensus {
  BarcodeConsensus({
    this.requiredReads = 2,
    this.window = const Duration(milliseconds: 600),
  });

  final int requiredReads;
  final Duration window;
  final Map<String, List<DateTime>> _reads = {};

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

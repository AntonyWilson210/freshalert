import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';

/// First-Expired, First-Out batch selection.
class FefoSelector {
  static String normalizeBarcode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final stripped = trimmed.replaceFirst(RegExp(r'^0+'), '');
    return stripped.isEmpty ? trimmed : stripped;
  }

  static bool barcodesMatch(String a, String b) {
    final na = normalizeBarcode(a);
    final nb = normalizeBarcode(b);
    return na.isNotEmpty && na == nb;
  }

  static InventoryItem? pickBatch({
    required List<InventoryItem> items,
    required String barcode,
    Map<String, int> reserved = const {},
    DateTime? referenceDate,
  }) {
    final target = normalizeBarcode(barcode);
    if (target.isEmpty) return null;

    final now = referenceDate ?? DateTime.now();
    final candidates = items.where((item) {
      if (!barcodesMatch(item.barcode, target)) return false;

      final reservedQty = reserved[item.id] ?? 0;
      if (item.quantity - reservedQty <= 0) return false;

      final status = ExpiryCalculator.getStatus(
        item.expiryDate,
        referenceDate: now,
      );
      return status != ExpiryStatus.expired;
    }).toList();

    if (candidates.isEmpty) return null;

    candidates.sort(compareBatches);
    return candidates.first;
  }

  static int availableStock(
    InventoryItem item, {
    Map<String, int> reserved = const {},
  }) {
    return item.quantity - (reserved[item.id] ?? 0);
  }

  /// Expiring batches come first, batches without an expiry date last.
  static int compareBatches(InventoryItem a, InventoryItem b) {
    final aExpiry = a.expiryDate;
    final bExpiry = b.expiryDate;

    if (aExpiry != null && bExpiry != null) {
      final byExpiry = aExpiry.compareTo(bExpiry);
      if (byExpiry != 0) return byExpiry;
    } else if (aExpiry != null) {
      return -1;
    } else if (bExpiry != null) {
      return 1;
    }

    final byCreatedAt = a.createdAt.compareTo(b.createdAt);
    if (byCreatedAt != 0) return byCreatedAt;

    return a.id.compareTo(b.id);
  }
}

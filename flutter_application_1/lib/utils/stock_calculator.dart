import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/models/inventory_item.dart';

class StockCalculator {
  /// Returns the inventory list after a sale. Batches whose quantity reaches 0
  /// are removed, matching the existing dashboard behaviour where decrementing
  /// stock to 0 deletes the document.
  static List<InventoryItem> applySale(
    List<InventoryItem> items,
    List<BillItem> cartItems,
  ) {
    final soldById = <String, int>{};
    for (final item in cartItems) {
      if (item.itemId.isEmpty || item.quantity <= 0) continue;
      soldById.update(
        item.itemId,
        (value) => value + item.quantity,
        ifAbsent: () => item.quantity,
      );
    }

    if (soldById.isEmpty) return List<InventoryItem>.from(items);

    final updated = <InventoryItem>[];
    for (final item in items) {
      final sold = soldById[item.id] ?? 0;
      if (sold <= 0) {
        updated.add(item);
        continue;
      }

      final remaining = item.quantity - sold;
      if (remaining > 0) {
        updated.add(item.copyWith(quantity: remaining));
      }
    }
    return updated;
  }

  static Map<String, int> reservedQuantities(List<BillItem> cartItems) {
    final reserved = <String, int>{};
    for (final item in cartItems) {
      if (item.itemId.isEmpty || item.quantity <= 0) continue;
      reserved.update(
        item.itemId,
        (value) => value + item.quantity,
        ifAbsent: () => item.quantity,
      );
    }
    return reserved;
  }

  static int itemCount(List<BillItem> cartItems) {
    return cartItems.fold(0, (sum, item) => sum + item.quantity);
  }

  static double total(List<BillItem> cartItems) {
    return cartItems.fold(0.0, (sum, item) => sum + item.lineTotal);
  }
}

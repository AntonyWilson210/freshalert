import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/utils/stock_calculator.dart';

InventoryItem _item(String id, int quantity) {
  return InventoryItem(
    id: id,
    barcode: 'BC-$id',
    name: 'Item $id',
    quantity: quantity,
    addedDate: DateTime(2026, 1, 1),
    expiryDate: DateTime(2027, 1, 1),
    createdAt: DateTime(2026, 1, 1),
  );
}

BillItem _sold(String itemId, int quantity, {double price = 10}) {
  return BillItem(
    itemId: itemId,
    barcode: 'BC-$itemId',
    productName: 'Item $itemId',
    unitPrice: price,
    quantity: quantity,
  );
}

void main() {
  group('StockCalculator.applySale', () {
    test('deducts sold quantity from the matching batch', () {
      final result = StockCalculator.applySale(
        [_item('a', 5), _item('b', 8)],
        [_sold('a', 2)],
      );

      expect(result.firstWhere((item) => item.id == 'a').quantity, 3);
      expect(result.firstWhere((item) => item.id == 'b').quantity, 8);
    });

    test('removes a batch when its remaining quantity reaches zero', () {
      final result = StockCalculator.applySale(
        [_item('a', 2), _item('b', 4)],
        [_sold('a', 2)],
      );

      expect(result.any((item) => item.id == 'a'), isFalse);
      expect(result.single.id, 'b');
    });

    test('subtracts stock exactly when selling the whole batch', () {
      final result = StockCalculator.applySale(
        [_item('a', 7)],
        [_sold('a', 7)],
      );

      expect(result, isEmpty);
    });

    test('aggregates duplicate cart lines for the same item id', () {
      final result = StockCalculator.applySale(
        [_item('a', 10)],
        [_sold('a', 2), _sold('a', 3)],
      );

      expect(result.single.quantity, 5);
    });

    test('ignores inventory that is not in the cart', () {
      final result = StockCalculator.applySale(
        [_item('a', 5), _item('b', 6)],
        [_sold('b', 1)],
      );

      expect(result.firstWhere((item) => item.id == 'a').quantity, 5);
      expect(result.firstWhere((item) => item.id == 'b').quantity, 5);
    });
  });

  group('StockCalculator totals', () {
    test('computes line totals, item count, and grand total', () {
      final cart = [
        _sold('a', 2, price: 50),
        _sold('b', 3, price: 10.5),
      ];

      expect(cart[0].lineTotal, 100);
      expect(cart[1].lineTotal, 31.5);
      expect(StockCalculator.itemCount(cart), 5);
      expect(StockCalculator.total(cart), 131.5);
    });

    test('reserved quantities aggregate duplicate lines', () {
      final reserved = StockCalculator.reservedQuantities([
        _sold('a', 2),
        _sold('a', 3),
        _sold('b', 1),
      ]);

      expect(reserved, {'a': 5, 'b': 1});
    });
  });
}

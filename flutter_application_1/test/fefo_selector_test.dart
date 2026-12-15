import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/utils/fefo_selector.dart';

InventoryItem _item({
  required String id,
  required String barcode,
  int quantity = 5,
  DateTime? expiryDate,
  DateTime? createdAt,
}) {
  return InventoryItem(
    id: id,
    barcode: barcode,
    name: 'Product $id',
    quantity: quantity,
    addedDate: DateTime(2026, 1, 1),
    expiryDate: expiryDate,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
  );
}

void main() {
  group('FefoSelector', () {
    final reference = DateTime(2026, 6, 15);

    test('picks the non-expired batch expiring earliest', () {
      final items = [
        _item(id: 'later', barcode: '111', expiryDate: DateTime(2026, 8, 1)),
        _item(id: 'earlier', barcode: '111', expiryDate: DateTime(2026, 7, 1)),
        _item(id: 'expired', barcode: '111', expiryDate: DateTime(2026, 6, 1)),
      ];

      final picked = FefoSelector.pickBatch(
        items: items,
        barcode: '111',
        referenceDate: reference,
      );

      expect(picked?.id, 'earlier');
    });

    test(
      'skips a fully reserved earliest batch and moves to the next FEFO',
      () {
        final items = [
          _item(
            id: 'earliest',
            barcode: '111',
            quantity: 2,
            expiryDate: DateTime(2026, 7, 1),
          ),
          _item(
            id: 'second',
            barcode: '111',
            quantity: 4,
            expiryDate: DateTime(2026, 9, 1),
          ),
        ];

        final picked = FefoSelector.pickBatch(
          items: items,
          barcode: '111',
          reserved: {'earliest': 2},
          referenceDate: reference,
        );

        expect(picked?.id, 'second');
      },
    );

    test('never picks expired stock', () {
      final items = [
        _item(id: 'expired', barcode: '222', expiryDate: DateTime(2026, 5, 1)),
      ];

      final picked = FefoSelector.pickBatch(
        items: items,
        barcode: '222',
        referenceDate: reference,
      );

      expect(picked, isNull);
    });

    test('puts batches without an expiry date last', () {
      final items = [
        _item(id: 'no-expiry', barcode: '333', expiryDate: null),
        _item(id: 'dated', barcode: '333', expiryDate: DateTime(2027, 1, 1)),
      ];

      final picked = FefoSelector.pickBatch(
        items: items,
        barcode: '333',
        referenceDate: reference,
      );

      expect(picked?.id, 'dated');
    });

    test('returns null when the barcode has no sellable stock', () {
      final items = [
        _item(id: 'a', barcode: '444', quantity: 0),
        _item(id: 'b', barcode: '444', quantity: 3),
      ];

      expect(
        FefoSelector.pickBatch(
          items: items,
          barcode: '999',
          referenceDate: reference,
        ),
        isNull,
      );
      expect(
        FefoSelector.pickBatch(
          items: items,
          barcode: '444',
          reserved: {'b': 3},
          referenceDate: reference,
        ),
        isNull,
      );
    });

    test('availableStock subtracts reserved cart quantities', () {
      final item = _item(id: 'a', barcode: '555', quantity: 5);

      expect(FefoSelector.availableStock(item), 5);
      expect(FefoSelector.availableStock(item, reserved: {'a': 2}), 3);
    });
  });
}

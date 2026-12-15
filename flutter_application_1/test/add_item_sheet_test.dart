import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/models/product.dart';
import 'package:flutter_application_1/repositories/bill_repository.dart';
import 'package:flutter_application_1/repositories/inventory_repository.dart';
import 'package:flutter_application_1/repositories/product_repository.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/add_item_sheet.dart';
import 'package:flutter_application_1/ui/theme/app_theme.dart';

class _FakeProductRepository implements ProductRepository {
  @override
  Future<Product?> findByBarcode(String barcode) async => Product(
    barcode: barcode,
    name: 'Catalog Milk',
    category: 'Dairy',
    brand: 'Amul',
    price: 42,
    expiryDays: 30,
  );

  @override
  Future<Product?> getProduct(String barcode) async => findByBarcode(barcode);

  @override
  Future<void> saveProduct(Product product) async {}
}

class _FakeInventoryRepository implements InventoryRepository {
  @override
  Stream<List<InventoryItem>> streamItems(String uid) =>
      Stream.value(const <InventoryItem>[]);

  @override
  Future<List<InventoryItem>> fetchItems(String uid) async =>
      const <InventoryItem>[];

  @override
  Future<String> addItem(
    String uid,
    InventoryItem item, {
    double unitPrice = 0.0,
  }) async => 'new-id';

  @override
  Future<void> updateQuantity(
    String uid,
    String itemId,
    int newQuantity,
  ) async {}

  @override
  Future<void> deleteItem(String uid, String itemId) async {}
}

class _FakeBillRepository implements BillRepository {
  @override
  Stream<List<BillRecord>> streamBills(String uid) =>
      Stream.value(const <BillRecord>[]);

  @override
  Future<List<BillRecord>> fetchBills(String uid) async => const <BillRecord>[];

  @override
  Future<BillRecord> processCheckout({
    required String uid,
    required List<BillItem> items,
  }) async {
    throw UnimplementedError();
  }
}

void main() {
  testWidgets(
    'AddItemSheet auto-fills from the catalog after the first frame without '
    'a build-phase error or a wedged scan lock',
    (tester) async {
      final scanState = ScanState(
        productRepository: _FakeProductRepository(),
        inventoryRepository: _FakeInventoryRepository(),
      );
      final inventoryState = InventoryState(
        inventoryRepository: _FakeInventoryRepository(),
        billRepository: _FakeBillRepository(),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<InventoryState>.value(value: inventoryState),
            ChangeNotifierProvider<ScanState>.value(value: scanState),
          ],
          child: MaterialApp(
            theme: buildFreshAlertTheme(),
            home: Scaffold(
              body: AddItemSheet(
                uid: 'user-1',
                initialBarcode: '8901234567890',
                scanState: scanState,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Catalog Milk'), findsOneWidget);
      expect(scanState.isProcessing, isFalse);
    },
  );

  testWidgets(
    'AddItemSheet refreshes in place when a remote scan updates initialBarcode',
    (tester) async {
      final scanState = ScanState(
        productRepository: _FakeProductRepository(),
        inventoryRepository: _FakeInventoryRepository(),
      );
      final inventoryState = InventoryState(
        inventoryRepository: _FakeInventoryRepository(),
        billRepository: _FakeBillRepository(),
      );
      final barcode = ValueNotifier<String>('8901234567890');
      addTearDown(barcode.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<InventoryState>.value(value: inventoryState),
            ChangeNotifierProvider<ScanState>.value(value: scanState),
          ],
          child: MaterialApp(
            theme: buildFreshAlertTheme(),
            home: Scaffold(
              body: ValueListenableBuilder<String>(
                valueListenable: barcode,
                builder: (context, value, _) => AddItemSheet(
                  uid: 'user-1',
                  initialBarcode: value,
                  scanState: scanState,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Catalog Milk'), findsOneWidget);

      barcode.value = '4006381333931';
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('4006381333931'), findsWidgets);
      expect(find.text('Catalog Milk'), findsOneWidget);
      expect(scanState.isProcessing, isFalse);
    },
  );
}

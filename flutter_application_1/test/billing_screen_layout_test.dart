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
import 'package:flutter_application_1/ui/billing/billing_screen.dart';
import 'package:flutter_application_1/ui/theme/app_theme.dart';

class _FakeProductRepository implements ProductRepository {
  @override
  Future<Product?> findByBarcode(String barcode) async => null;

  @override
  Future<Product?> getProduct(String barcode) async => null;

  @override
  Future<void> saveProduct(Product product) async {}
}

class _FakeInventoryRepository implements InventoryRepository {
  _FakeInventoryRepository(this.items);

  final List<InventoryItem> items;

  @override
  Stream<List<InventoryItem>> streamItems(String uid) => Stream.value(items);

  @override
  Future<List<InventoryItem>> fetchItems(String uid) async => items;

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
    throw UnimplementedError('Not needed for layout tests');
  }
}

List<InventoryItem> _sampleItems() {
  final now = DateTime.now();
  return [
    InventoryItem(
      id: 'item-milk',
      barcode: '8901234567890',
      name: 'Whole Milk 1L',
      category: 'Dairy',
      quantity: 8,
      addedDate: now,
      expiryDate: now.add(const Duration(days: 30)),
      createdAt: now,
    ),
    InventoryItem(
      id: 'item-bread',
      barcode: '8907654321098',
      name: 'Sourdough Loaf',
      category: 'Bakery',
      quantity: 2,
      addedDate: now,
      expiryDate: now.add(const Duration(days: 3)),
      createdAt: now,
    ),
  ];
}

Widget _wrapBilling() {
  final items = _sampleItems();
  final inventoryState = InventoryState(
    inventoryRepository: _FakeInventoryRepository(items),
    billRepository: _FakeBillRepository(),
    initialUid: 'user-1',
  );

  return MultiProvider(
    providers: [
      ChangeNotifierProvider<InventoryState>.value(value: inventoryState),
      ChangeNotifierProvider<ScanState>(
        create: (_) => ScanState(
          productRepository: _FakeProductRepository(),
          inventoryRepository: _FakeInventoryRepository(items),
        ),
      ),
    ],
    child: MaterialApp(
      theme: buildFreshAlertTheme(),
      home: const BillingScreen(uid: 'user-1'),
    ),
  );
}

void main() {
  testWidgets('billing renders the desktop two-pane layout, not a blank body', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_wrapBilling());
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('POS Billing'), findsOneWidget);
    expect(find.text('Scan Product Barcode'), findsWidgets);
    expect(find.text('Current bill'), findsOneWidget);
    expect(find.text('Whole Milk 1L'), findsWidgets);
  });

  testWidgets('billing renders a scrollable layout on mobile', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_wrapBilling());
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(ListView), findsWidgets);
    expect(find.text('Scan Product Barcode'), findsWidgets);
    expect(find.text('Sourdough Loaf'), findsWidgets);
  });
}

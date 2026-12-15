import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/models/product.dart';
import 'package:flutter_application_1/repositories/inventory_repository.dart';
import 'package:flutter_application_1/repositories/product_repository.dart';
import 'package:flutter_application_1/state/scan_state.dart';

class _FakeProductRepository implements ProductRepository {
  _FakeProductRepository(this.products);

  final Map<String, Product> products;

  @override
  Future<Product?> findByBarcode(String barcode) async => products[barcode];

  @override
  Future<Product?> getProduct(String barcode) async => products[barcode];

  @override
  Future<void> saveProduct(Product product) async {
    products[product.barcode] = product;
  }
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

void main() {
  Product product(String barcode) => Product(
    barcode: barcode,
    name: 'Product $barcode',
    category: 'General',
    brand: 'Brand',
    price: 10,
  );

  ScanState buildState() {
    return ScanState(
      productRepository: _FakeProductRepository({
        '111': product('111'),
        '222': product('222'),
      }),
      inventoryRepository: _FakeInventoryRepository(),
    );
  }

  test(
    'scan lock is always released so consecutive scans keep working',
    () async {
      final state = buildState();

      expect(await state.handleBarcodeScanned('111'), isNotNull);
      expect(state.isProcessing, isFalse);

      // A different product can be scanned immediately.
      expect(await state.handleBarcodeScanned('222'), isNotNull);
      expect(state.isProcessing, isFalse);

      // The same product is blocked by the 3s debounce ...
      expect(await state.handleBarcodeScanned('222'), isNull);
      // ... but resetScanLock clears the debounce for the next item.
      state.resetScanLock();
      expect(state.isProcessing, isFalse);
      expect(await state.handleBarcodeScanned('222'), isNotNull);
      expect(state.isProcessing, isFalse);
    },
  );

  test('re-entrant scans are ignored without wedging the lock', () async {
    final state = buildState();

    final first = state.handleBarcodeScanned('111');
    // Fires while the first scan is still marked as processing.
    expect(await state.handleBarcodeScanned('222'), isNull);

    expect(await first, isNotNull);
    expect(state.isProcessing, isFalse);

    state.resetScanLock();
    expect(await state.handleBarcodeScanned('222'), isNotNull);
  });
}

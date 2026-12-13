import 'package:flutter/foundation.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/models/product.dart';
import 'package:flutter_application_1/repositories/inventory_repository.dart';
import 'package:flutter_application_1/repositories/product_repository.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';

class ScanState extends ChangeNotifier {
  final ProductRepository _productRepository;
  final InventoryRepository _inventoryRepository;

  bool _isProcessing = false;
  String? _lastScannedBarcode;
  DateTime? _lastScanTime;

  ScanState({
    ProductRepository? productRepository,
    InventoryRepository? inventoryRepository,
  })  : _productRepository = productRepository ?? ProductRepository(),
        _inventoryRepository = inventoryRepository ?? InventoryRepository();

  bool get isProcessing => _isProcessing;
  String? get lastScannedBarcode => _lastScannedBarcode;

  /// Handle barcode detection with a debounce/lock so the camera doesn't fire 30 times a second for the same barcode.
  Future<Product?> handleBarcodeScanned(String barcode) async {
    final trimmed = barcode.trim();
    if (trimmed.isEmpty) return null;

    final now = DateTime.now();
    if (_isProcessing) return null;

    // Debounce/lock: ignore same barcode scanned within 3 seconds
    if (_lastScannedBarcode == trimmed &&
        _lastScanTime != null &&
        now.difference(_lastScanTime!).inMilliseconds < 3000) {
      return null;
    }

    _isProcessing = true;
    _lastScannedBarcode = trimmed;
    _lastScanTime = now;
    notifyListeners();

    try {
      final product = await _productRepository.findByBarcode(trimmed);
      _isProcessing = false;
      notifyListeners();
      return product;
    } catch (_) {
      _isProcessing = false;
      notifyListeners();
      return null;
    }
  }

  /// When saving:
  /// a) If the barcode wasn't in products/{barcode} yet, save it to products/{barcode} (keyed cleanly by barcode) so future scans auto-fill it.
  /// b) Save the inventory entry to items/{uid}/items via InventoryRepository with createdAt always populated.
  Future<void> saveScannedItem({
    required String uid,
    required String barcode,
    required String name,
    required String category,
    required String brand,
    required double price,
    int? expiryDays,
    required int quantity,
    DateTime? explicitExpiryDate,
    required DateTime manufactureDate,
  }) async {
    if (uid.isEmpty || name.trim().isEmpty) return;

    final trimmedBarcode = barcode.trim().isEmpty
        ? 'BARCODE-${DateTime.now().millisecondsSinceEpoch}'
        : barcode.trim();

    // 1. Save product to products/{barcode} if not already present or update
    final product = Product(
      barcode: trimmedBarcode,
      name: name.trim(),
      category: category.trim(),
      brand: brand.trim(),
      price: price,
      expiryDays: expiryDays,
    );
    await _productRepository.saveProduct(product);

    // 2. Use ExpiryCalculator so the user can pick an explicit printed expiry date from the package
    // OR calculate from manufacture date + expiryDays (or leave expiry null if non-perishable).
    final expiryDate = ExpiryCalculator.calculateExpiryDate(
      explicitExpiryDate: explicitExpiryDate,
      baseDate: manufactureDate,
      expiryDays: expiryDays,
    );

    // 3. Save inventory entry to items/{uid}/items via InventoryRepository with createdAt always populated
    final inventoryItem = InventoryItem(
      id: '',
      barcode: trimmedBarcode,
      name: name.trim(),
      quantity: quantity,
      addedDate: manufactureDate,
      expiryDate: expiryDate,
      createdAt: DateTime.now(),
    );

    await _inventoryRepository.addItem(uid, inventoryItem);

    // Reset scan lock so next scan can occur
    _lastScannedBarcode = null;
    _lastScanTime = null;
    notifyListeners();
  }

  void resetScanLock() {
    _lastScannedBarcode = null;
    _lastScanTime = null;
    _isProcessing = false;
    notifyListeners();
  }
}

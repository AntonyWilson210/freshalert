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
  String? _errorMessage;
  String? _lastScannedBarcode;
  DateTime? _lastScanTime;

  /// Incremented whenever a scan is started or the lock is reset. An in-flight
  /// scan only releases the processing lock if it still owns the current
  /// generation, so a reset can never be undone by a stale async completion.
  int _scanGeneration = 0;

  ScanState({
    ProductRepository? productRepository,
    InventoryRepository? inventoryRepository,
  }) : _productRepository = productRepository ?? ProductRepository(),
       _inventoryRepository = inventoryRepository ?? InventoryRepository();

  bool get isProcessing => _isProcessing;
  String? get errorMessage => _errorMessage;
  String? get lastScannedBarcode => _lastScannedBarcode;

  /// `notifyListeners()` throws if it is invoked while the widget tree is
  /// building/laying out. That used to leave `_isProcessing` stuck at `true`
  /// (the "scanner works only once" bug). Every notification from this class
  /// goes through this guard so a build-phase call can never corrupt state.
  void _notifySafely() {
    try {
      notifyListeners();
    } catch (_) {
      // Ignore build/layout phase notifications; the next scan will retry.
    }
  }

  /// Resolves a scanned code in the strict 3-tier order:
  ///
  /// 1. The user's current inventory ([inventoryItems]) so a known product is
  ///    prefilled instantly without a network round-trip.
  /// 2. The shared Firestore catalogue `products/{barcode}`.
  /// 3. The Open Food Facts REST API (cached back into `products/{barcode}`).
  ///
  /// A short debounce lock prevents the camera from firing 30 times a second for
  /// the same barcode.
  Future<Product?> handleBarcodeScanned(
    String barcode, {
    List<InventoryItem> inventoryItems = const [],
  }) async {
    final trimmed = barcode.trim();
    if (trimmed.isEmpty) return null;

    // Re-entrancy guard: a scan already in flight wins and the camera frame is
    // simply ignored. The lock is always released in `finally` below.
    if (_isProcessing) return null;

    final now = DateTime.now();

    // Debounce/lock: ignore same barcode scanned within 3 seconds
    if (_lastScannedBarcode == trimmed &&
        _lastScanTime != null &&
        now.difference(_lastScanTime!).inMilliseconds < 3000) {
      return null;
    }

    final generation = ++_scanGeneration;
    _isProcessing = true;
    _errorMessage = null;
    _lastScannedBarcode = trimmed;
    _lastScanTime = now;
    _notifySafely();

    try {
      // Tier 1 — the shop's own inventory.
      final owned = _findOwnedItem(inventoryItems, trimmed);
      if (owned != null) {
        return Product(
          barcode: trimmed,
          name: owned.name,
          category: owned.category,
          brand: '',
          price: owned.unitPrice,
        );
      }

      // Tier 2 + Tier 3 — shared catalogue, then Open Food Facts.
      return await _productRepository.findByBarcode(trimmed);
    } catch (error) {
      _errorMessage = error.toString();
      return null;
    } finally {
      // Only the scan that still owns the current generation may release the
      // lock. `resetScanLock()` bumps the generation, so a late network reply
      // cannot re-arm a lock that was already cleared.
      if (generation == _scanGeneration) {
        _isProcessing = false;
        _notifySafely();
      }
    }
  }

  InventoryItem? _findOwnedItem(List<InventoryItem> items, String barcode) {
    InventoryItem? match;
    for (final item in items) {
      if (item.barcode.trim() != barcode) continue;
      if (match == null || item.quantity > match.quantity) {
        match = item;
      }
    }
    return match;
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

    _errorMessage = null;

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
      category: category.trim().isEmpty ? 'General' : category.trim(),
      quantity: quantity,
      unitPrice: price,
      addedDate: manufactureDate,
      expiryDate: expiryDate,
      createdAt: DateTime.now(),
    );

    await _inventoryRepository.addItem(uid, inventoryItem);

    // Reset scan lock so next scan can occur
    _scanGeneration++;
    _isProcessing = false;
    _lastScannedBarcode = null;
    _lastScanTime = null;
    _notifySafely();
  }

  /// Clears every scanning guard so the camera can decode the next barcode
  /// immediately. Called after a sheet saves/cancels and whenever a scanner
  /// route is dismissed, so a single interrupted scan can never wedge the
  /// scanner for the rest of the shift.
  void resetScanLock() {
    _scanGeneration++;
    _isProcessing = false;
    _errorMessage = null;
    _lastScannedBarcode = null;
    _lastScanTime = null;
    _notifySafely();
  }
}

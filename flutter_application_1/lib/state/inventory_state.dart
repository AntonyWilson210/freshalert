import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/repositories/inventory_repository.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';

class InventoryState extends ChangeNotifier {
  final InventoryRepository _inventoryRepository;

  List<InventoryItem> _items = [];
  StreamSubscription<List<InventoryItem>>? _subscription;

  bool _isLoading = false;
  String? _errorMessage;
  String _searchQuery = '';
  ExpiryStatus? _statusFilter; // null means all

  InventoryState({
    InventoryRepository? inventoryRepository,
    String? initialUid,
  }) : _inventoryRepository = inventoryRepository ?? InventoryRepository() {
    if (initialUid != null && initialUid.isNotEmpty) {
      loadForUser(initialUid);
    }
  }

  List<InventoryItem> get items => _items;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String get searchQuery => _searchQuery;
  ExpiryStatus? get statusFilter => _statusFilter;

  // Counts based on all items
  int get totalCount => _items.fold(0, (sum, item) => sum + item.quantity);
  int get itemCount => _items.length;

  int get expiredCount => _items
      .where((item) =>
          ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.expired)
      .fold(0, (sum, item) => sum + item.quantity);

  int get expiringSoonCount => _items
      .where((item) =>
          ExpiryCalculator.getStatus(item.expiryDate) ==
          ExpiryStatus.expiringSoon)
      .fold(0, (sum, item) => sum + item.quantity);

  int get safeCount => _items
      .where((item) =>
          ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.safe)
      .fold(0, (sum, item) => sum + item.quantity);

  int get noExpiryCount => _items
      .where((item) =>
          ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.noExpiry)
      .fold(0, (sum, item) => sum + item.quantity);

  /// Filtered items based on search query and status filter
  List<InventoryItem> get filteredItems {
    return _items.where((item) {
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final nameMatch = item.name.toLowerCase().contains(query);
        final barcodeMatch = item.barcode.toLowerCase().contains(query);
        if (!nameMatch && !barcodeMatch) return false;
      }

      if (_statusFilter != null) {
        final status = ExpiryCalculator.getStatus(item.expiryDate);
        if (status != _statusFilter) return false;
      }

      return true;
    }).toList();
  }

  void loadForUser(String uid) {
    clearSubscription();
    if (uid.isEmpty) {
      _items = [];
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _subscription = _inventoryRepository.streamItems(uid).listen(
      (items) {
        _items = items;
        _isLoading = false;
        _errorMessage = null;
        notifyListeners();
      },
      onError: (e) {
        _isLoading = false;
        _errorMessage = e.toString();
        notifyListeners();
      },
    );
  }

  void clearSubscription() {
    _subscription?.cancel();
    _subscription = null;
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setStatusFilter(ExpiryStatus? status) {
    _statusFilter = status;
    notifyListeners();
  }

  Future<void> addItem(String uid, InventoryItem item) async {
    try {
      await _inventoryRepository.addItem(uid, item);
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> updateQuantity(String uid, String itemId, int quantity) async {
    try {
      if (quantity <= 0) {
        await deleteItem(uid, itemId);
      } else {
        await _inventoryRepository.updateQuantity(uid, itemId, quantity);
      }
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> deleteItem(String uid, String itemId) async {
    try {
      await _inventoryRepository.deleteItem(uid, itemId);
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    clearSubscription();
    super.dispose();
  }
}

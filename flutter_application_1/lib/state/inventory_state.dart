import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/repositories/bill_repository.dart';
import 'package:flutter_application_1/repositories/inventory_repository.dart';
import 'package:flutter_application_1/services/notification_service.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';
import 'package:flutter_application_1/utils/stock_calculator.dart';

class InventoryState extends ChangeNotifier {
  final InventoryRepository _inventoryRepository;
  final BillRepository _billRepository;

  List<InventoryItem> _items = [];
  List<BillRecord> _bills = [];
  StreamSubscription<List<InventoryItem>>? _subscription;
  StreamSubscription<List<BillRecord>>? _billSubscription;

  bool _isLoading = false;
  String? _errorMessage;
  String _searchQuery = '';
  ExpiryStatus? _statusFilter; // null means all
  bool _expiryAlertsOnly = false;

  InventoryState({
    InventoryRepository? inventoryRepository,
    BillRepository? billRepository,
    String? initialUid,
  }) : _inventoryRepository = inventoryRepository ?? InventoryRepository(),
       _billRepository = billRepository ?? BillRepository() {
    if (initialUid != null && initialUid.isNotEmpty) {
      loadForUser(initialUid);
    }
  }

  List<InventoryItem> get items => _items;
  List<BillRecord> get bills => _bills;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String get searchQuery => _searchQuery;
  ExpiryStatus? get statusFilter => _statusFilter;
  bool get expiryAlertsOnly => _expiryAlertsOnly;

  List<InventoryItem> get inStockItems =>
      _items.where((item) => item.quantity > 0).toList();

  // Counts based on all items
  int get totalCount => _items.fold(0, (sum, item) => sum + item.quantity);
  int get itemCount => _items.length;

  int get expiredCount => _items
      .where(
        (item) =>
            ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.expired,
      )
      .fold(0, (sum, item) => sum + item.quantity);

  int get expiringSoonCount => _items
      .where(
        (item) =>
            ExpiryCalculator.getStatus(item.expiryDate) ==
            ExpiryStatus.expiringSoon,
      )
      .fold(0, (sum, item) => sum + item.quantity);

  int get safeCount => _items
      .where(
        (item) =>
            ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.safe,
      )
      .fold(0, (sum, item) => sum + item.quantity);

  int get noExpiryCount => _items
      .where(
        (item) =>
            ExpiryCalculator.getStatus(item.expiryDate) ==
            ExpiryStatus.noExpiry,
      )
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

      final status = ExpiryCalculator.getStatus(item.expiryDate);

      if (_expiryAlertsOnly &&
          status != ExpiryStatus.expiringSoon &&
          status != ExpiryStatus.expired) {
        return false;
      }

      if (_statusFilter != null && status != _statusFilter) return false;

      return true;
    }).toList();
  }

  void loadForUser(String uid) {
    clearSubscription();
    if (uid.isEmpty) {
      _items = [];
      _bills = [];
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _subscription = _inventoryRepository
        .streamItems(uid)
        .listen(
          (items) {
            _items = items;
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
            NotificationService.instance.syncExpiryAlerts(items);
          },
          onError: (e) {
            _isLoading = false;
            _errorMessage = e.toString();
            notifyListeners();
          },
        );

    _billSubscription = _billRepository
        .streamBills(uid)
        .listen(
          (bills) {
            _bills = bills;
            notifyListeners();
          },
          onError: (e) {
            _errorMessage = e.toString();
            notifyListeners();
          },
        );
  }

  void clearSubscription() {
    _subscription?.cancel();
    _subscription = null;
    _billSubscription?.cancel();
    _billSubscription = null;
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setStatusFilter(ExpiryStatus? status) {
    _statusFilter = status;
    _expiryAlertsOnly = false;
    notifyListeners();
  }

  /// Toggles a combined "expiring soon + expired" filter used by the dashboard
  /// alert banner.
  void toggleExpiryAlertsFilter() {
    _expiryAlertsOnly = !_expiryAlertsOnly;
    if (_expiryAlertsOnly) _statusFilter = null;
    notifyListeners();
  }

  Future<void> addItem(
    String uid,
    InventoryItem item, {
    double unitPrice = 0.0,
  }) async {
    try {
      await _inventoryRepository.addItem(uid, item, unitPrice: unitPrice);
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

  /// Deducts sold stock and saves the invoice atomically, updating local state
  /// immediately so dashboard counts and totals reflect the sale in real time.
  Future<BillRecord?> processCheckout(
    String uid,
    List<BillItem> cartItems,
  ) async {
    if (uid.isEmpty) {
      _errorMessage = 'You must be signed in to complete a sale.';
      notifyListeners();
      return null;
    }
    if (cartItems.isEmpty) {
      _errorMessage = 'Add at least one item before checking out.';
      notifyListeners();
      return null;
    }

    final previousItems = List<InventoryItem>.from(_items);
    _items = StockCalculator.applySale(_items, cartItems);
    _errorMessage = null;
    notifyListeners();
    NotificationService.instance.syncExpiryAlerts(_items);

    try {
      final bill = await _billRepository.processCheckout(
        uid: uid,
        items: cartItems,
      );
      _bills = [bill, ..._bills.where((existing) => existing.id != bill.id)];
      notifyListeners();
      return bill;
    } catch (e) {
      _items = previousItems;
      _errorMessage = e.toString();
      notifyListeners();
      return null;
    }
  }

  @override
  void dispose() {
    clearSubscription();
    super.dispose();
  }
}

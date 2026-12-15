import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/repositories/product_repository.dart';
import 'package:flutter_application_1/services/remote_scan_bridge.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/add_item_sheet.dart';
import 'package:flutter_application_1/ui/scanner/scanner_screen.dart';
import 'package:flutter_application_1/ui/theme/app_theme.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';
import 'package:flutter_application_1/utils/fefo_selector.dart';
import 'package:flutter_application_1/utils/stock_calculator.dart';

import 'bill_history_sheet.dart';

/// Point-of-sale workspace.
///
/// Desktop (`width >= 800`) is a fixed two-pane layout with explicit height
/// bounds: a `flex: 5` catalogue pane (scan hero, instant search, quick-tap
/// product grid) and a `flex: 4` live receipt pane. Mobile is one clean,
/// scrollable `ListView`. This avoids the classic blank-screen crash caused by
/// an `Expanded`/unbounded list nested in a `SingleChildScrollView`.
class BillingScreen extends StatefulWidget {
  final String uid;

  const BillingScreen({super.key, required this.uid});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _CartLine {
  final InventoryItem batch;
  int quantity;
  double unitPrice;

  _CartLine({
    required this.batch,
    required this.quantity,
    required this.unitPrice,
  });

  double get lineTotal => unitPrice * quantity;
}

class _BillingScreenState extends State<BillingScreen> {
  static const double _desktopBreakpoint = 800;
  static const double _contentMaxWidth = 1120;

  final Map<String, double> _priceCache = {};
  final List<_CartLine> _cart = [];
  final TextEditingController _searchController = TextEditingController();
  ProductRepository? _productRepository;

  final RemoteScanBridge _remoteBridge = RemoteScanBridge();
  StreamSubscription<RemoteScanEvent?>? _remoteScanSub;

  String _searchQuery = '';
  bool _isProcessing = false;
  bool _isAdding = false;

  ProductRepository get _products => _productRepository ??= ProductRepository();

  @override
  void initState() {
    super.initState();
    _remoteScanSub = _remoteBridge.watchScans(widget.uid).listen(
      _onRemoteScan,
      onError: (Object error) {
        debugPrint('BILLING: remote scan listener error: $error');
      },
    );
  }

  @override
  void dispose() {
    _remoteScanSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Map<String, int> get _reserved {
    return {for (final line in _cart) line.batch.id: line.quantity};
  }

  List<BillItem> get _billItems {
    return _cart
        .map(
          (line) => BillItem(
            itemId: line.batch.id,
            barcode: line.batch.barcode,
            productName: line.batch.name,
            unitPrice: line.unitPrice,
            quantity: line.quantity,
            lineTotal: line.lineTotal,
            expiryDate: line.batch.expiryDate,
          ),
        )
        .toList();
  }

  Future<double> _resolvePrice(String barcode) async {
    if (_priceCache.containsKey(barcode)) {
      return _priceCache[barcode]!;
    }

    double price = 0;
    try {
      final product = await _products.findByBarcode(barcode);
      price = product?.price ?? 0;
    } catch (_) {
      price = 0;
    }

    if (barcode.isNotEmpty) {
      _priceCache[barcode] = price;
    }
    return price;
  }

  InventoryItem? _pickFefoBatch(String barcode) {
    final items = context.read<InventoryState>().items;
    return FefoSelector.pickBatch(
      items: items,
      barcode: barcode,
      reserved: _reserved,
    );
  }

  /// The cart row for a product barcode, if it is already on the bill.
  _CartLine? _findCartLineByBarcode(String barcode) {
    for (final line in _cart) {
      if (FefoSelector.barcodesMatch(line.batch.barcode, barcode)) return line;
    }
    return null;
  }

  /// Subtle "item added" confirmation for rapid POS scanning.
  Future<void> _playAddFeedback() async {
    try {
      await SystemSound.play(SystemSoundType.click);
    } catch (_) {
      // Not supported on every platform/browser.
    }
    try {
      await HapticFeedback.selectionClick();
    } catch (_) {
      // Not supported on every platform/browser.
    }
  }

  /// Every sellable item in stock, filtered by the instant-search query.
  List<InventoryItem> _quickProducts(InventoryState state) {
    final query = _searchQuery.trim().toLowerCase();
    final items = state.items.where((item) {
      final remaining = item.quantity - (_reserved[item.id] ?? 0);
      if (remaining <= 0) return false;
      if (ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.expired) {
        return false;
      }
      if (query.isEmpty) return true;
      return item.name.toLowerCase().contains(query) ||
          item.barcode.toLowerCase().contains(query) ||
          item.category.toLowerCase().contains(query);
    }).toList();

    items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return items;
  }

  Future<void> _openScanner() async {
    if (_isProcessing || _isAdding) return;

    final scannedCode = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ScannerScreen(
          uid: widget.uid,
          scanState: context.read<ScanState>(),
          returnBarcodeOnly: true,
        ),
      ),
    );

    if (!mounted) return;
    if (scannedCode != null && scannedCode.trim().isNotEmpty) {
      await _handleBarcode(scannedCode.trim());
    }
  }

  Future<void> _handleBarcode(String barcode) async {
    if (_isProcessing || _isAdding) return;

    final trimmed = barcode.trim();
    if (trimmed.isEmpty) return;

    // Rapid-scan fast path: if this product is already on the bill and its
    // FEFO batch still has stock, bump the quantity immediately instead of
    // creating a duplicate row or doing a catalogue/network round-trip.
    final existing = _findCartLineByBarcode(trimmed);
    if (existing != null && existing.quantity < existing.batch.quantity) {
      await _addBatch(existing.batch);
      return;
    }

    final batch = _pickFefoBatch(trimmed);
    if (batch == null) {
      if (existing != null) {
        _showMessage(
          'All available ${existing.batch.name} stock is already on the bill.',
          isError: true,
        );
        return;
      }

      // Check if the product exists in inventory with 0 stock or expired date
      final anyMatch = context.read<InventoryState>().items.where(
        (item) => FefoSelector.barcodesMatch(item.barcode, trimmed),
      );
      if (anyMatch.isNotEmpty) {
        final item = anyMatch.first;
        final isExpired =
            ExpiryCalculator.getStatus(item.expiryDate) == ExpiryStatus.expired;
        _showMessage(
          isExpired
              ? '${item.name} is expired and cannot be billed.'
              : '${item.name} is out of stock (0 qty).',
          isError: true,
        );
        return;
      }

      // Unknown barcode: open AddItemSheet right here, then auto-add to bill if saved.
      final added = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => AddItemSheet(
          uid: widget.uid,
          initialBarcode: trimmed,
          scanState: context.read<ScanState>(),
        ),
      );
      if (added == true && mounted) {
        final newBatch = _pickFefoBatch(trimmed);
        if (newBatch != null) {
          await _addBatch(newBatch);
        }
      }
      return;
    }

    await _addBatch(batch);
  }

  void _onRemoteScan(RemoteScanEvent? event) {
    if (event == null || !mounted) return;
    final barcode = event.barcode.trim();
    if (barcode.isEmpty) return;
    unawaited(_handleRemoteScan(barcode));
  }

  /// A barcode arrived from a paired phone "scanner gun": send it through the
  /// regular FEFO cart path without clobbering any out-of-stock/expired toast.
  Future<void> _handleRemoteScan(String barcode) async {
    await _handleBarcode(barcode);
  }

  Future<void> _addBatch(InventoryItem batch) async {
    if (_isProcessing || _isAdding) return;

    setState(() => _isAdding = true);
    try {
      // Same inventory batch already on the bill -> increment that row.
      _CartLine? existing;
      for (final line in _cart) {
        if (line.batch.id == batch.id) {
          existing = line;
          break;
        }
      }

      if (existing != null) {
        final line = existing;
        if (line.quantity >= batch.quantity) {
          _showMessage(
            'Only ${batch.quantity} of ${batch.name} in this batch.',
            isError: true,
          );
          return;
        }
        setState(() => line.quantity += 1);
        await _playAddFeedback();
        _showMessage('Added +1 ${batch.name}');
        return;
      }

      // Tier 1: the batch's own stored price, otherwise the shared catalogue.
      final price = batch.unitPrice > 0
          ? batch.unitPrice
          : await _resolvePrice(batch.barcode);
      if (!mounted) return;

      final alreadyInOtherBatch = _cart.any(
        (line) => line.batch.barcode == batch.barcode,
      );
      setState(() {
        _cart.add(_CartLine(batch: batch, quantity: 1, unitPrice: price));
      });

      await _playAddFeedback();
      _showMessage(
        alreadyInOtherBatch
            ? 'Added +1 ${batch.name} from the next FEFO batch'
            : 'Added +1 ${batch.name}',
      );
    } finally {
      if (mounted) setState(() => _isAdding = false);
    }
  }

  void _increment(_CartLine line) {
    if (line.quantity >= line.batch.quantity) {
      _showMessage(
        'Only ${line.batch.quantity} available for ${line.batch.name}.',
        isError: true,
      );
      return;
    }
    setState(() => line.quantity += 1);
  }

  void _decrement(_CartLine line) {
    setState(() {
      if (line.quantity > 1) {
        line.quantity -= 1;
      } else {
        _cart.remove(line);
      }
    });
  }

  void _removeLine(_CartLine line) {
    setState(() => _cart.remove(line));
  }

  Future<void> _editPrice(_CartLine line) async {
    final controller = TextEditingController(
      text: line.unitPrice.toStringAsFixed(2),
    );

    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Price for ${line.batch.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Unit price (₹)',
            prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());
              Navigator.pop(dialogContext, value);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (result == null || result < 0 || !mounted) return;
    setState(() => line.unitPrice = result);
  }

  Future<void> _openInventoryPicker() async {
    final inventoryState = context.read<InventoryState>();
    final selected = await showModalBottomSheet<InventoryItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _InventoryPickerSheet(
        items: inventoryState.items,
        reserved: _reserved,
      ),
    );

    if (selected == null || !mounted) return;
    await _addBatch(selected);
  }

  void _openHistory() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const BillHistorySheet(),
    );
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty || _isProcessing) return;

    setState(() => _isProcessing = true);
    final inventoryState = context.read<InventoryState>();
    final bill = await inventoryState.processCheckout(widget.uid, _billItems);

    if (!mounted) return;

    setState(() => _isProcessing = false);

    if (bill == null) {
      _showMessage(
        inventoryState.errorMessage ?? 'Checkout failed. Please try again.',
        isError: true,
      );
      return;
    }

    setState(() => _cart.clear());
    await HapticFeedback.mediumImpact();
    if (!mounted) return;
    _showReceipt(bill);
  }

  void _showReceipt(BillRecord bill) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ReceiptSheet(bill: bill),
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1500),
        backgroundColor: isError ? AppColors.crimson : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inventoryState = context.watch<InventoryState>();
    final cartCount = StockCalculator.itemCount(_billItems);
    final cartTotal = StockCalculator.total(_billItems);

    return Scaffold(
      appBar: AppBar(
        title: const Text('POS Billing'),
        actions: [
          IconButton(
            tooltip: 'Recent bills',
            onPressed: _openHistory,
            icon: const Icon(Icons.receipt_long_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= _desktopBreakpoint;

            if (isDesktop) {
              // The Scaffold body already gives this LayoutBuilder a finite
              // height. Passing that bound explicitly to the Row means every
              // inner Expanded/GridView/ListView gets a bounded constraint, so
              // the body can never collapse to zero height on desktop Chrome.
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: _contentMaxWidth,
                      maxHeight: constraints.maxHeight,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 5,
                          child: _buildCataloguePane(inventoryState),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          flex: 4,
                          child: _buildReceiptPane(cartCount, cartTotal),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return _buildMobileBody(inventoryState, cartCount, cartTotal);
          },
        ),
      ),
      bottomNavigationBar: _SummaryBar(
        itemCount: cartCount,
        total: cartTotal,
        isProcessing: _isProcessing,
        enabled: _cart.isNotEmpty && !_isProcessing && !_isAdding,
        onCheckout: _completeSale,
      ),
    );
  }

  Widget _buildCataloguePane(InventoryState inventoryState) {
    final products = _quickProducts(inventoryState);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ScanHero(onScan: _openScanner, onPick: _openInventoryPicker),
        const SizedBox(height: 14),
        _SearchField(
          controller: _searchController,
          onChanged: (value) => setState(() => _searchQuery = value),
          onSubmitted: (value) => _handleBarcode(value),
          onClear: () {
            _searchController.clear();
            setState(() => _searchQuery = '');
          },
        ),
        const SizedBox(height: 14),
        _SectionLabel(
          title: 'Quick add',
          trailing: '${products.length} in stock',
        ),
        const SizedBox(height: 10),
        Expanded(
          child: products.isEmpty
              ? const _EmptyProducts()
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 260,
                    mainAxisExtent: 148,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: products.length,
                  itemBuilder: (context, index) {
                    final item = products[index];
                    final remaining = item.quantity - (_reserved[item.id] ?? 0);
                    return _QuickProductCard(
                      item: item,
                      remaining: remaining,
                      price: item.unitPrice > 0
                          ? item.unitPrice
                          : _priceCache[item.barcode],
                      onTap: () => _addBatch(item),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildReceiptPane(int cartCount, double cartTotal) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReceiptHeader(
            cartCount: cartCount,
            cartTotal: cartTotal,
            onClear: _cart.isEmpty ? null : () => setState(_cart.clear),
          ),
          const Divider(height: 1),
          Expanded(
            child: _cart.isEmpty
                ? const _EmptyCart()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 22),
                    itemBuilder: (context, index) {
                      final line = _cart[index];
                      return _CartLineTile(
                        line: line,
                        onIncrement: () => _increment(line),
                        onDecrement: () => _decrement(line),
                        onRemove: () => _removeLine(line),
                        onEditPrice: () => _editPrice(line),
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          _TotalsFooter(cartCount: cartCount, cartTotal: cartTotal),
        ],
      ),
    );
  }

  Widget _buildMobileBody(
    InventoryState inventoryState,
    int cartCount,
    double cartTotal,
  ) {
    final products = _quickProducts(inventoryState);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      children: [
        _ScanHero(onScan: _openScanner, onPick: _openInventoryPicker),
        const SizedBox(height: 14),
        _SearchField(
          controller: _searchController,
          onChanged: (value) => setState(() => _searchQuery = value),
          onSubmitted: (value) => _handleBarcode(value),
          onClear: () {
            _searchController.clear();
            setState(() => _searchQuery = '');
          },
        ),
        const SizedBox(height: 16),
        _SectionLabel(
          title: 'Quick add',
          trailing: '${products.length} in stock',
        ),
        const SizedBox(height: 10),
        if (products.isEmpty)
          const _EmptyProducts()
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: 148,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            itemCount: products.length,
            itemBuilder: (context, index) {
              final item = products[index];
              final remaining = item.quantity - (_reserved[item.id] ?? 0);
              return _QuickProductCard(
                item: item,
                remaining: remaining,
                price: item.unitPrice > 0
                    ? item.unitPrice
                    : _priceCache[item.barcode],
                onTap: () => _addBatch(item),
              );
            },
          ),
        const SizedBox(height: 20),
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ReceiptHeader(
                cartCount: cartCount,
                cartTotal: cartTotal,
                onClear: _cart.isEmpty ? null : () => setState(_cart.clear),
              ),
              const Divider(height: 1),
              if (_cart.isEmpty)
                const SizedBox(height: 200, child: _EmptyCart())
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Column(
                    children: [
                      for (var i = 0; i < _cart.length; i++) ...[
                        if (i > 0) const Divider(height: 22),
                        _CartLineTile(
                          line: _cart[i],
                          onIncrement: () => _increment(_cart[i]),
                          onDecrement: () => _decrement(_cart[i]),
                          onRemove: () => _removeLine(_cart[i]),
                          onEditPrice: () => _editPrice(_cart[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              const Divider(height: 1),
              _TotalsFooter(cartCount: cartCount, cartTotal: cartTotal),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Catalogue widgets
// ---------------------------------------------------------------------------

class _ScanHero extends StatelessWidget {
  final VoidCallback onScan;
  final VoidCallback onPick;

  const _ScanHero({required this.onScan, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryWash, AppColors.card],
        ),
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.primarySoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryStrong],
                  ),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: const Icon(
                  Icons.qr_code_scanner_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add products to the bill',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        letterSpacing: -0.1,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Scan a barcode, search, or pick from stock.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: onScan,
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
            label: const Text('Scan Product Barcode'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onPick,
            icon: const Icon(Icons.inventory_2_outlined, size: 18),
            label: const Text('Pick from Inventory'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              backgroundColor: AppColors.card,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search products or scan/enter a barcode…',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String title;
  final String? trailing;

  const _SectionLabel({required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
            color: AppColors.ink,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
      ],
    );
  }
}

class _QuickProductCard extends StatelessWidget {
  final InventoryItem item;
  final int remaining;
  final double? price;
  final VoidCallback onTap;

  const _QuickProductCard({
    required this.item,
    required this.remaining,
    required this.price,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLow = remaining <= 2;
    final accent = isLow ? AppColors.amber : AppColors.primary;
    final metadata = item.category.trim().isNotEmpty
        ? '${item.category} • ${item.barcode}'
        : item.barcode;

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                    ),
                    child: Icon(
                      Icons.inventory_2_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                metadata,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                      child: Text(
                        isLow ? '$remaining left' : '$remaining in stock',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ),
                  ),
                  if (price != null) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '₹${price!.toStringAsFixed(2)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tabularNumberStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyProducts extends StatelessWidget {
  const _EmptyProducts();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 130,
      decoration: BoxDecoration(
        color: AppColors.slateWash,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'No sellable stock matches. Scan a barcode or clear the search.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, fontSize: 12.5),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Receipt widgets
// ---------------------------------------------------------------------------

class _ReceiptHeader extends StatelessWidget {
  final int cartCount;
  final double cartTotal;
  final VoidCallback? onClear;

  const _ReceiptHeader({
    required this.cartCount,
    required this.cartTotal,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      child: Row(
        children: [
          const Icon(
            Icons.receipt_long_rounded,
            size: 18,
            color: AppColors.primary,
          ),
          const SizedBox(width: 8),
          const Text(
            'Current bill',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            child: Text(
              '$cartCount',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryStrong,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
          const Spacer(),
          if (onClear != null)
            IconButton(
              tooltip: 'Clear cart',
              visualDensity: VisualDensity.compact,
              onPressed: onClear,
              icon: const Icon(
                Icons.delete_sweep_outlined,
                size: 20,
                color: AppColors.crimson,
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalsFooter extends StatelessWidget {
  final int cartCount;
  final double cartTotal;

  const _TotalsFooter({required this.cartCount, required this.cartTotal});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'Items',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
              const Spacer(),
              Text(
                '$cartCount',
                style: tabularNumberStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                'Total',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              Text(
                '₹${cartTotal.toStringAsFixed(2)}',
                style: tabularNumberStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryStrong,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: AppColors.slateWash,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shopping_cart_outlined,
                size: 30,
                color: AppColors.faint,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Your bill is empty',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Scan a barcode or tap a product to start.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  final _CartLine line;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;
  final VoidCallback onEditPrice;

  const _CartLineTile({
    required this.line,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    required this.onEditPrice,
  });

  @override
  Widget build(BuildContext context) {
    final expiry = line.batch.expiryDate;
    final status = ExpiryCalculator.getStatus(expiry);
    final statusColor = _statusColor(status);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.primaryWash,
                borderRadius: BorderRadius.circular(AppRadii.sm),
              ),
              child: const Icon(
                Icons.inventory_2_rounded,
                size: 18,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.batch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    line.batch.barcode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove line',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(
                Icons.close_rounded,
                size: 18,
                color: AppColors.faint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Text(
                expiry == null ? 'No expiry' : 'Exp ${_formatDate(expiry)}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: onEditPrice,
              borderRadius: BorderRadius.circular(AppRadii.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '₹${line.unitPrice.toStringAsFixed(2)}',
                      style: tabularNumberStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(width: 3),
                    const Icon(
                      Icons.edit_rounded,
                      size: 12,
                      color: AppColors.faint,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _StepperButton(icon: Icons.remove_rounded, onTap: onDecrement),
            SizedBox(
              width: 40,
              child: Text(
                '${line.quantity}',
                textAlign: TextAlign.center,
                style: tabularNumberStyle(fontSize: 15),
              ),
            ),
            _StepperButton(
              icon: Icons.add_rounded,
              enabled: line.quantity < line.batch.quantity,
              onTap: onIncrement,
            ),
            const Spacer(),
            Text(
              '₹${line.lineTotal.toStringAsFixed(2)}',
              style: tabularNumberStyle(fontSize: 15),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepperButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _StepperButton({
    required this.icon,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? AppColors.primarySoft : AppColors.slateWash,
      borderRadius: BorderRadius.circular(AppRadii.sm),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(
            icon,
            size: 18,
            color: enabled ? AppColors.primaryStrong : AppColors.faint,
          ),
        ),
      ),
    );
  }
}

class _SummaryBar extends StatelessWidget {
  final int itemCount;
  final double total;
  final bool isProcessing;
  final bool enabled;
  final VoidCallback onCheckout;

  const _SummaryBar({
    required this.itemCount,
    required this.total,
    required this.isProcessing,
    required this.enabled,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      elevation: 0,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.center,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '₹${total.toStringAsFixed(2)}',
                          style: tabularNumberStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryStrong,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: enabled ? onCheckout : null,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: isProcessing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_circle_outline_rounded),
                        label: Text(
                          isProcessing
                              ? 'Processing…'
                              : 'Complete sale & deduct stock',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Inventory picker + receipt sheets
// ---------------------------------------------------------------------------

class _InventoryPickerSheet extends StatefulWidget {
  final List<InventoryItem> items;
  final Map<String, int> reserved;

  const _InventoryPickerSheet({required this.items, required this.reserved});

  @override
  State<_InventoryPickerSheet> createState() => _InventoryPickerSheetState();
}

class _InventoryPickerSheetState extends State<_InventoryPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final available = widget.items.where((item) {
      final remaining = item.quantity - (widget.reserved[item.id] ?? 0);
      if (remaining <= 0) return false;
      final status = ExpiryCalculator.getStatus(item.expiryDate);
      return status != ExpiryStatus.expired;
    }).toList();

    final query = _query.toLowerCase();
    final filtered = query.isEmpty
        ? available
        : available
              .where(
                (item) =>
                    item.name.toLowerCase().contains(query) ||
                    item.barcode.toLowerCase().contains(query) ||
                    item.category.toLowerCase().contains(query),
              )
              .toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Pick from inventory',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: true,
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                hintText: 'Search by name, category or barcode…',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No sellable stock matches.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      final remaining =
                          item.quantity - (widget.reserved[item.id] ?? 0);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.primaryWash,
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                          ),
                          child: const Icon(
                            Icons.inventory_2_rounded,
                            size: 18,
                            color: AppColors.primary,
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${item.category.isEmpty ? 'General' : item.category}'
                          ' • $remaining available'
                          '${item.expiryDate == null ? '' : ' • exp ${_formatDate(item.expiryDate!)}'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.add_circle_outline_rounded,
                          color: AppColors.primary,
                        ),
                        onTap: () => Navigator.pop(context, item),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptSheet extends StatelessWidget {
  final BillRecord bill;

  const _ReceiptSheet({required this.bill});

  @override
  Widget build(BuildContext context) {
    final shortId = bill.id.length > 8
        ? bill.id.substring(bill.id.length - 8)
        : bill.id;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 60,
              height: 60,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.successSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_rounded,
                color: AppColors.success,
                size: 32,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Sale complete',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Bill #$shortId • ${_formatTimestamp(bill.createdAt)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            for (final item in bill.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.productName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            '${item.quantity} × ₹${item.unitPrice.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.muted,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '₹${item.lineTotal.toStringAsFixed(2)}',
                      style: tabularNumberStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
            const Divider(height: 20),
            Row(
              children: [
                Text(
                  '${bill.itemCount} items',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12.5,
                  ),
                ),
                const Spacer(),
                const Text(
                  'Total ',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                Text(
                  '₹${bill.totalAmount.toStringAsFixed(2)}',
                  style: tabularNumberStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryStrong,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

Color _statusColor(ExpiryStatus status) {
  return switch (status) {
    ExpiryStatus.expired => AppColors.crimson,
    ExpiryStatus.expiringSoon => AppColors.amber,
    ExpiryStatus.safe => AppColors.success,
    ExpiryStatus.noExpiry => AppColors.muted,
  };
}

String _two(int value) => value.toString().padLeft(2, '0');

String _formatDate(DateTime date) {
  return '${_two(date.day)}/${_two(date.month)}/${date.year}';
}

String _formatTimestamp(DateTime date) {
  return '${_formatDate(date)} ${_two(date.hour)}:${_two(date.minute)}';
}

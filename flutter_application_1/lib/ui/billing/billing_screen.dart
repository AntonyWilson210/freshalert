import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/repositories/product_repository.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/scanner_screen.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';
import 'package:flutter_application_1/utils/fefo_selector.dart';
import 'package:flutter_application_1/utils/stock_calculator.dart';

import 'bill_history_sheet.dart';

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
  final ProductRepository _productRepository = ProductRepository();
  final Map<String, double> _priceCache = {};
  final List<_CartLine> _cart = [];

  bool _isProcessing = false;
  bool _isAdding = false;

  Map<String, int> get _reserved {
    return {
      for (final line in _cart) line.batch.id: line.quantity,
    };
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
      final product = await _productRepository.findByBarcode(barcode);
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

    final batch = _pickFefoBatch(trimmed);
    if (batch == null) {
      _showMessage('Barcode $trimmed not found in stock', isError: true);
      return;
    }

    await _addBatch(batch);
  }

  Future<void> _addBatch(InventoryItem batch) async {
    if (_isProcessing || _isAdding) return;

    setState(() => _isAdding = true);
    try {
      final price = await _resolvePrice(batch.barcode);
      if (!mounted) return;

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
      } else {
        final alreadyInOtherBatch = _cart.any(
          (line) => line.batch.barcode == batch.barcode,
        );
        setState(() {
          _cart.add(
            _CartLine(batch: batch, quantity: 1, unitPrice: price),
          );
        });
        if (alreadyInOtherBatch) {
          _showMessage('Adding from next FEFO batch: ${batch.name}');
        }
      }

      await HapticFeedback.lightImpact();
      _showMessage('Added +1 ${batch.name}');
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
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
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
    final bill = await inventoryState.processCheckout(
      widget.uid,
      _billItems,
    );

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
        duration: const Duration(milliseconds: 1400),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartCount = StockCalculator.itemCount(_billItems);

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Bill / Checkout'),
        actions: [
          IconButton(
            tooltip: 'Recent Bills',
            onPressed: _openHistory,
            icon: const Icon(Icons.receipt_long),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;

            final left = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: (_isProcessing || _isAdding) ? null : _openScanner,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan Product Barcode'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openInventoryPicker,
                        icon: const Icon(Icons.search),
                        label: const Text('Pick from Inventory'),
                      ),
                    ),
                    if (_cart.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () => setState(_cart.clear),
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: const Text('Clear'),
                      ),
                    ],
                  ],
                ),
              ],
            );

            final cartList = _cart.isEmpty
                ? const _EmptyCart()
                : ListView.separated(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final line = _cart[index];
                      return _CartTile(
                        line: line,
                        onIncrement: () => _increment(line),
                        onDecrement: () => _decrement(line),
                        onRemove: () => _removeLine(line),
                        onEditPrice: () => _editPrice(line),
                      );
                    },
                  );

            if (wide) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 420, child: left),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cart ($cartCount)',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Expanded(child: cartList),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  left,
                  const SizedBox(height: 12),
                  Text(
                    'Cart ($cartCount)',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.36,
                    child: cartList,
                  ),
                ],
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: _SummaryBar(
        itemCount: cartCount,
        total: StockCalculator.total(_billItems),
        isProcessing: _isProcessing,
        enabled: _cart.isNotEmpty && !_isProcessing && !_isAdding,
        onCheckout: _completeSale,
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shopping_cart_outlined, size: 52, color: Colors.grey),
            SizedBox(height: 8),
            Text(
              'Scan a barcode or pick an item to start a bill.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartTile extends StatelessWidget {
  final _CartLine line;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;
  final VoidCallback onEditPrice;

  const _CartTile({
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
    final statusColor = switch (status) {
      ExpiryStatus.expired => Colors.red,
      ExpiryStatus.expiringSoon => Colors.orange,
      ExpiryStatus.safe => Colors.green,
      ExpiryStatus.noExpiry => Colors.grey,
    };

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.batch.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        line.batch.barcode,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    expiry == null
                        ? 'No expiry'
                        : 'Exp ${_formatDate(expiry)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: onEditPrice,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '₹${line.unitPrice.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.edit, size: 13, color: Colors.grey),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _StepperButton(
                  icon: Icons.remove,
                  onTap: onDecrement,
                ),
                Container(
                  width: 40,
                  alignment: Alignment.center,
                  child: Text(
                    '${line.quantity}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                _StepperButton(
                  icon: Icons.add,
                  enabled: line.quantity < line.batch.quantity,
                  onTap: onIncrement,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${line.batch.quantity} in batch',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
                Text(
                  '₹${line.lineTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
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
    return IconButton.filledTonal(
      visualDensity: VisualDensity.compact,
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 18),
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
      elevation: 10,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    '$itemCount items',
                    style: const TextStyle(color: Colors.grey),
                  ),
                  const Spacer(),
                  const Text('Total '),
                  Text(
                    '₹${total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: enabled ? onCheckout : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 14),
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
                      : const Icon(Icons.check_circle_outline),
                  label: Text(
                    isProcessing
                        ? 'Processing...'
                        : 'Complete Sale & Deduct Stock',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InventoryPickerSheet extends StatefulWidget {
  final List<InventoryItem> items;
  final Map<String, int> reserved;

  const _InventoryPickerSheet({
    required this.items,
    required this.reserved,
  });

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
                  item.barcode.toLowerCase().contains(query),
            )
            .toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Pick from Inventory',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true,
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                hintText: 'Search by name or barcode...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No sellable stock matches.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      final remaining =
                          item.quantity - (widget.reserved[item.id] ?? 0);
                      return ListTile(
                        title: Text(item.name),
                        subtitle: Text(
                          '$item.barcode • $remaining available'
                          '${item.expiryDate == null ? '' : ' • exp ${_formatDate(item.expiryDate!)}'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.add_circle_outline),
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
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 52),
            const SizedBox(height: 6),
            const Text(
              'Sale Complete',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Bill #$shortId • ${_formatTimestamp(bill.createdAt)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const Divider(height: 24),
            for (final item in bill.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.productName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${item.quantity} × ₹${item.unitPrice.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '₹${item.lineTotal.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            const Divider(height: 20),
            Row(
              children: [
                Text(
                  '${bill.itemCount} items',
                  style: const TextStyle(color: Colors.grey),
                ),
                const Spacer(),
                const Text('Total '),
                Text(
                  '₹${bill.totalAmount.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.green,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

String _two(int value) => value.toString().padLeft(2, '0');

String _formatDate(DateTime date) {
  return '${_two(date.day)}/${_two(date.month)}/${date.year}';
}

String _formatTimestamp(DateTime date) {
  return '${_formatDate(date)} ${_two(date.hour)}:${_two(date.minute)}';
}

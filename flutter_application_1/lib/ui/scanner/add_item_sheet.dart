import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/models/product.dart';
import 'package:flutter_application_1/state/scan_state.dart';

class AddItemSheet extends StatefulWidget {
  final String uid;
  final String initialBarcode;
  final Product? existingProduct;
  final ScanState scanState;

  const AddItemSheet({
    super.key,
    required this.uid,
    required this.initialBarcode,
    this.existingProduct,
    required this.scanState,
  });

  @override
  State<AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<AddItemSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _barcodeController;
  late final TextEditingController _nameController;
  late final TextEditingController _categoryController;
  late final TextEditingController _brandController;
  late final TextEditingController _priceController;
  late final TextEditingController _expiryDaysController;
  late final TextEditingController _expiryDateController;
  late final TextEditingController _quantityController;

  final DateTime _manufactureDate = DateTime.now();
  DateTime? _explicitExpiryDate;
  bool _isSaving = false;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    final p = widget.existingProduct;
    _barcodeController = TextEditingController(
      text: widget.initialBarcode.isNotEmpty ? widget.initialBarcode : (p?.barcode ?? ''),
    );
    _nameController = TextEditingController(text: p?.name ?? '');
    _categoryController = TextEditingController(text: p?.category ?? 'General');
    _brandController = TextEditingController(text: p?.brand ?? '');
    _priceController = TextEditingController(text: p != null && p.price > 0 ? p.price.toString() : '0.0');
    _expiryDaysController = TextEditingController(text: p?.expiryDays != null ? p!.expiryDays.toString() : '');
    _quantityController = TextEditingController(text: '1');

    // Seed the DD/MM/YYYY field from an existing expiry-days value so the user
    // immediately sees the exact date their days translate to.
    final existingDays = int.tryParse(_expiryDaysController.text.trim());
    if (existingDays != null) {
      final date = _today.add(Duration(days: existingDays));
      _explicitExpiryDate = date;
      _expiryDateController = TextEditingController(text: _formatDate(date));
    } else {
      _expiryDateController = TextEditingController();
    }

    _expiryDateController.addListener(_onExpiryDateChanged);
    _expiryDaysController.addListener(_onExpiryDaysChanged);

    // If this sheet was opened directly from a scan, look the barcode up in the
    // shared product catalog and auto-fill the remaining fields.
    if (p == null && widget.initialBarcode.trim().isNotEmpty) {
      _autoFillFromCatalog(widget.initialBarcode.trim());
    }
  }

  Future<void> _autoFillFromCatalog(String barcode) async {
    final product = await widget.scanState.handleBarcodeScanned(barcode);
    if (!mounted || product == null) return;

    setState(() {
      if (_nameController.text.trim().isEmpty) {
        _nameController.text = product.name;
      }
      if (_brandController.text.trim().isEmpty) {
        _brandController.text = product.brand;
      }
      final category = _categoryController.text.trim();
      if ((category.isEmpty || category == 'General') && product.category.trim().isNotEmpty) {
        _categoryController.text = product.category;
      }
      final price = double.tryParse(_priceController.text.trim()) ?? 0;
      if (price == 0 && product.price > 0) {
        _priceController.text = product.price.toString();
      }
      if (_expiryDaysController.text.trim().isEmpty && product.expiryDays != null) {
        _expiryDaysController.text = product.expiryDays.toString();
      }
    });
  }

  @override
  void dispose() {
    _barcodeController.dispose();
    _nameController.dispose();
    _categoryController.dispose();
    _brandController.dispose();
    _priceController.dispose();
    _expiryDaysController.dispose();
    _expiryDateController.dispose();
    _quantityController.dispose();
    super.dispose();
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  String _formatDate(DateTime date) =>
      '${_two(date.day)}/${_two(date.month)}/${date.year}';

  int _daysUntil(DateTime date) {
    final target = DateTime(date.year, date.month, date.day);
    return target.difference(_today).inDays;
  }

  DateTime? _parseDate(String text) {
    final parts = text.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    if (year < 100) return null;
    if (month < 1 || month > 12) return null;
    if (day < 1 || day > 31) return null;
    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  DateTime? _parseMonthYear(String text) {
    final input = text.trim();
    int? month;
    int? year;
    if (input.contains('/')) {
      final parts = input.split('/');
      if (parts.length != 2) return null;
      month = int.tryParse(parts[0]);
      year = int.tryParse(parts[1]);
    } else {
      final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length == 6) {
        month = int.tryParse(digits.substring(0, 2));
        year = int.tryParse(digits.substring(2));
      } else if (digits.length == 5) {
        month = int.tryParse(digits.substring(0, 1));
        year = int.tryParse(digits.substring(1));
      }
    }
    if (month == null || year == null) return null;
    if (month < 1 || month > 12) return null;
    if (year < 100) year += 2000;
    // Labels that only print MM/YYYY expire at the end of that month.
    return DateTime(year, month + 1, 0);
  }

  DateTime _addMonths(DateTime base, int months) {
    final targetMonth = base.month + months;
    final targetYear = base.year + (targetMonth - 1) ~/ 12;
    final normalizedMonth = (targetMonth - 1) % 12 + 1;
    final lastDay = DateTime(targetYear, normalizedMonth + 1, 0).day;
    final day = base.day <= lastDay ? base.day : lastDay;
    return DateTime(targetYear, normalizedMonth, day);
  }

  void _onExpiryDateChanged() {
    if (_syncing) return;
    final parsed = _parseDate(_expiryDateController.text);
    if (parsed == null) return;
    _syncing = true;
    setState(() {
      _explicitExpiryDate = parsed;
      _expiryDaysController.text = _daysUntil(parsed).toString();
    });
    _syncing = false;
  }

  void _onExpiryDaysChanged() {
    if (_syncing) return;
    final days = int.tryParse(_expiryDaysController.text.trim());
    if (days == null) return;
    final date = _today.add(Duration(days: days));
    _syncing = true;
    setState(() {
      _explicitExpiryDate = date;
      _expiryDateController.text = _formatDate(date);
    });
    _syncing = false;
  }

  void _applyExpiryDate(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    _syncing = true;
    setState(() {
      _explicitExpiryDate = normalized;
      _expiryDateController.text = _formatDate(normalized);
      _expiryDaysController.text = _daysUntil(normalized).toString();
    });
    _syncing = false;
  }

  void _clearExpiryDate() {
    _syncing = true;
    setState(() {
      _explicitExpiryDate = null;
      _expiryDateController.clear();
    });
    _syncing = false;
  }

  Future<void> _pickExpiryDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _explicitExpiryDate ?? _today.add(const Duration(days: 7)),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) _applyExpiryDate(picked);
  }

  Future<void> _pickMonthYear() async {
    final controller = TextEditingController(
      text: _explicitExpiryDate == null
          ? ''
          : '${_two(_explicitExpiryDate!.month)}/${_explicitExpiryDate!.year}',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Month / Year (MM/YYYY)'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: const [_MonthYearInputFormatter()],
          decoration: const InputDecoration(
            labelText: 'Month / Year',
            hintText: '11/2027',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Set'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || result == null) return;
    final parsed = _parseMonthYear(result);
    if (parsed != null) _applyExpiryDate(parsed);
  }

  Widget _quickChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final scanState = widget.scanState;
      final barcode = _barcodeController.text.trim();
      final name = _nameController.text.trim();
      final category = _categoryController.text.trim();
      final brand = _brandController.text.trim();
      final price = double.tryParse(_priceController.text.trim()) ?? 0.0;
      final expiryDays = int.tryParse(_expiryDaysController.text.trim());
      final quantity = int.tryParse(_quantityController.text.trim()) ?? 1;

      await scanState.saveScannedItem(
        uid: widget.uid,
        barcode: barcode,
        name: name,
        category: category.isEmpty ? 'General' : category,
        brand: brand,
        price: price,
        expiryDays: expiryDays,
        quantity: quantity,
        explicitExpiryDate: _explicitExpiryDate,
        manufactureDate: _manufactureDate,
      );

      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context, true);
        messenger.showSnackBar(
          SnackBar(content: Text('Successfully added "$name" to inventory!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving item: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isExisting = widget.existingProduct != null;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isExisting ? 'Product Found (Auto-filled)' : 'Add New Item',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const Divider(),
                const SizedBox(height: 8),

                // Barcode
                TextFormField(
                  controller: _barcodeController,
                  decoration: const InputDecoration(
                    labelText: 'Barcode / SKU',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.qr_code),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty ? 'Barcode is required' : null,
                ),
                const SizedBox(height: 12),

                // Product Name
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Product Name *',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.shopping_bag),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty ? 'Product name is required' : null,
                ),
                const SizedBox(height: 12),

                // Category & Brand Row
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _categoryController,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _brandController,
                        decoration: const InputDecoration(
                          labelText: 'Brand',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Price & Expiry Days & Quantity
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _priceController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Price (₹)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _expiryDaysController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Expiry Days',
                          border: OutlineInputBorder(),
                          hintText: 'e.g. 7',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _quantityController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Quantity *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (val) {
                          final n = int.tryParse(val ?? '');
                          if (n == null || n <= 0) return 'Invalid qty';
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Expiry Date Selection (Explicit vs Calculated)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Expiry & Date Settings',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 10),

                      // Direct DD/MM/YYYY entry with auto-slash formatter +
                      // calendar picker shortcut.
                      TextFormField(
                        controller: _expiryDateController,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [_DateInputFormatter()],
                        decoration: InputDecoration(
                          labelText: 'Expiry Date (DD/MM/YYYY)',
                          hintText: 'DD/MM/YYYY',
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.event),
                          suffixIcon: IconButton(
                            tooltip: 'Pick Expiry Date',
                            icon: const Icon(Icons.calendar_month),
                            onPressed: _pickExpiryDate,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // MM/YYYY shortcut for Indian labels that only print a
                      // month and year (ends on the last day of that month).
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pickMonthYear,
                            icon: const Icon(Icons.calendar_view_month, size: 18),
                            label: const Text('Month/Year (MM/YYYY)'),
                          ),
                          if (_explicitExpiryDate != null)
                            TextButton.icon(
                              onPressed: _clearExpiryDate,
                              icon: const Icon(Icons.clear, size: 18, color: Colors.red),
                              label: const Text(
                                'Clear',
                                style: TextStyle(color: Colors.red),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // One-tap expiry presets.
                      Text(
                        'Quick select',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _quickChip(
                            '+7 Days',
                            () => _applyExpiryDate(_today.add(const Duration(days: 7))),
                          ),
                          _quickChip(
                            '+1 Month',
                            () => _applyExpiryDate(_addMonths(_today, 1)),
                          ),
                          _quickChip(
                            '+6 Months',
                            () => _applyExpiryDate(_addMonths(_today, 6)),
                          ),
                          _quickChip(
                            '+1 Year',
                            () => _applyExpiryDate(_addMonths(_today, 12)),
                          ),
                          _quickChip(
                            '+18 Months',
                            () => _applyExpiryDate(_addMonths(_today, 18)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _explicitExpiryDate == null
                            ? 'Explicit expiry: Not set (uses Expiry Days)'
                            : 'Explicit expiry: ${_formatDate(_explicitExpiryDate!)} '
                                '(${_daysUntil(_explicitExpiryDate!)} days)',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Save Button
                ElevatedButton.icon(
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save),
                  label: Text(_isSaving ? 'Saving...' : 'Save to Inventory'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Formats raw digits into `DD/MM/YYYY`, inserting `/` after the day and month
/// (e.g. typing `30112027` becomes `30/11/2027`).
class _DateInputFormatter extends TextInputFormatter {
  const _DateInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 8) digits = digits.substring(0, 8);

    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 2 || i == 4) buffer.write('/');
      buffer.write(digits[i]);
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Formats raw digits into `MM/YYYY`, inserting `/` after the month
/// (e.g. typing `112027` becomes `11/2027`).
class _MonthYearInputFormatter extends TextInputFormatter {
  const _MonthYearInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 6) digits = digits.substring(0, 6);

    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 2) buffer.write('/');
      buffer.write(digits[i]);
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

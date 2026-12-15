import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/services/remote_scan_bridge.dart';
import 'package:flutter_application_1/state/auth_state.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/billing/bill_history_sheet.dart';
import 'package:flutter_application_1/ui/billing/billing_screen.dart';
import 'package:flutter_application_1/ui/scanner/add_item_sheet.dart';
import 'package:flutter_application_1/ui/scanner/remote_gun_screen.dart';
import 'package:flutter_application_1/ui/scanner/scanner_screen.dart';
import 'package:flutter_application_1/ui/theme/app_theme.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const double _desktopBreakpoint = 900;
  static const double _contentMaxWidth = 1120;

  final TextEditingController _searchController = TextEditingController();
  bool _alertBannerDismissed = false;

  final RemoteScanBridge _remoteBridge = RemoteScanBridge();
  StreamSubscription<RemoteScanEvent?>? _remoteScanSub;
  ValueNotifier<String>? _addSheetBarcode;
  bool _addSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _subscribeToRemoteScans();
  }

  @override
  void dispose() {
    _remoteScanSub?.cancel();
    _searchController.dispose();
    _addSheetBarcode?.dispose();
    super.dispose();
  }

  /// Listens for barcodes pushed by a phone "scanner gun". The bridge skips the
  /// current (cached) snapshot, so only genuinely new scans are handled.
  void _subscribeToRemoteScans() {
    final uid = context.read<AuthState>().currentUser?.uid ?? '';
    if (uid.isEmpty) return;

    _remoteScanSub = _remoteBridge.watchScans(uid).listen(
      _onRemoteScan,
      onError: (Object error) {
        debugPrint('DASHBOARD: remote scan listener error: $error');
      },
    );
  }

  void _onRemoteScan(RemoteScanEvent? event) {
    if (event == null || !mounted) return;
    final barcode = event.barcode.trim();
    if (barcode.isEmpty) return;

    // When our own add-item sheet is open we keep feeding it new barcodes even
    // though the sheet route is on top. Otherwise only act while the dashboard
    // itself is the current route, so a scan is never stolen from POS billing,
    // the scanner gun or a history sheet.
    if (!_addSheetOpen) {
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
    }

    _openRemoteAddItemSheet(barcode);
  }

  /// Opens the add-item sheet for a remote scan, or refreshes the barcode in
  /// place when the sheet is already open so rapid scanning keeps flowing.
  void _openRemoteAddItemSheet(String barcode) {
    final uid = context.read<AuthState>().currentUser?.uid ?? '';
    if (uid.isEmpty) return;

    if (_addSheetOpen && _addSheetBarcode != null) {
      _addSheetBarcode!.value = barcode;
      unawaited(HapticFeedback.selectionClick());
      return;
    }

    final notifier = ValueNotifier<String>(barcode);
    _addSheetBarcode = notifier;
    _addSheetOpen = true;

    final scanState = context.read<ScanState>();
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ValueListenableBuilder<String>(
        valueListenable: notifier,
        builder: (context, value, _) => AddItemSheet(
          uid: uid,
          initialBarcode: value,
          scanState: scanState,
        ),
      ),
    ).whenComplete(() {
      _addSheetOpen = false;
      if (identical(_addSheetBarcode, notifier)) _addSheetBarcode = null;
      notifier.dispose();
    });
  }

  Color _statusColor(ExpiryStatus status) {
    return switch (status) {
      ExpiryStatus.expired => AppColors.crimson,
      ExpiryStatus.expiringSoon => AppColors.amber,
      ExpiryStatus.safe => AppColors.success,
      ExpiryStatus.noExpiry => AppColors.muted,
    };
  }

  IconData _statusIcon(ExpiryStatus status) {
    return switch (status) {
      ExpiryStatus.expired => Icons.error_outline_rounded,
      ExpiryStatus.expiringSoon => Icons.schedule_rounded,
      ExpiryStatus.safe => Icons.verified_rounded,
      ExpiryStatus.noExpiry => Icons.event_busy_rounded,
    };
  }

  String _statusLabel(ExpiryStatus status, DateTime? expiryDate) {
    if (expiryDate == null || status == ExpiryStatus.noExpiry) {
      return 'No expiry';
    }
    final days = ExpiryCalculator.getDaysRemaining(expiryDate);
    if (days == null) return 'No expiry';
    if (status == ExpiryStatus.expired || days < 0) return 'Expired';
    if (days == 0) return 'Expires today';
    if (days == 1) return 'Expires tomorrow';
    if (days <= 7) return 'Expires in ${days}d';
    return 'Safe';
  }

  void _openScanner(String uid) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ScannerScreen(uid: uid, scanState: context.read<ScanState>()),
      ),
    );
  }

  void _openBilling(String uid) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => BillingScreen(uid: uid)));
  }

  void _openRemoteGun(String uid) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RemoteGunScreen(
          uid: uid,
          scanState: context.read<ScanState>(),
        ),
      ),
    );
  }

  void _openHistory() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const BillHistorySheet(),
    );
  }

  void _showAddManualItemDialog(BuildContext context, String uid) {
    final nameController = TextEditingController();
    final barcodeController = TextEditingController();
    final categoryController = TextEditingController();
    final priceController = TextEditingController();
    final quantityController = TextEditingController(text: '1');
    final inventoryState = context.read<InventoryState>();
    DateTime? explicitExpiryDate;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.add_box_outlined, color: AppColors.primary),
                  SizedBox(width: 10),
                  Text('Add inventory item'),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Item name',
                        prefixIcon: Icon(Icons.shopping_bag_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: barcodeController,
                      decoration: const InputDecoration(
                        labelText: 'Barcode / SKU',
                        prefixIcon: Icon(Icons.qr_code_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: categoryController,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        prefixIcon: Icon(Icons.category_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Price (₹)',
                        prefixIcon: Icon(Icons.currency_rupee_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: quantityController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Quantity',
                        prefixIcon: Icon(Icons.inventory_2_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryWash,
                        borderRadius: BorderRadius.circular(AppRadii.md),
                        border: Border.all(color: AppColors.primarySoft),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.event_available_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              explicitExpiryDate == null
                                  ? 'No expiry date selected'
                                  : 'Expiry: ${_formatDate(explicitExpiryDate!)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: DateTime.now().add(
                                  const Duration(days: 7),
                                ),
                                firstDate: DateTime.now(),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365 * 5),
                                ),
                              );
                              if (picked != null) {
                                setStateDialog(() {
                                  explicitExpiryDate = picked;
                                });
                              }
                            },
                            child: const Text('Pick date'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final name = nameController.text.trim();
                    final barcode = barcodeController.text.trim();
                    final category = categoryController.text.trim();
                    final quantity =
                        int.tryParse(quantityController.text.trim()) ?? 1;
                    final parsedPrice =
                        double.tryParse(priceController.text.trim()) ?? 0.0;
                    final unitPrice = parsedPrice < 0 ? 0.0 : parsedPrice;

                    if (name.isEmpty) return;

                    final newItem = InventoryItem(
                      id: '',
                      barcode: barcode.isEmpty
                          ? 'BARCODE-${DateTime.now().millisecondsSinceEpoch}'
                          : barcode,
                      name: name,
                      category: category.isEmpty ? 'General' : category,
                      quantity: quantity <= 0 ? 1 : quantity,
                      unitPrice: unitPrice,
                      addedDate: DateTime.now(),
                      expiryDate: explicitExpiryDate,
                      createdAt: DateTime.now(),
                    );

                    await inventoryState.addItem(
                      uid,
                      newItem,
                      unitPrice: unitPrice,
                    );
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                  child: const Text('Add item'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthState>();
    final inventoryState = context.watch<InventoryState>();
    final profile = authState.userProfile;
    final user = authState.currentUser;
    final uid = user?.uid ?? '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= _desktopBreakpoint;

        return Scaffold(
          appBar: isDesktop
              ? null
              : AppBar(
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(profile?.shopName ?? 'FreshAlert'),
                      Text(
                        'Inventory & expiry overview',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.phone_android_rounded),
                      tooltip: 'Phone Scanner Gun',
                      onPressed: () => _openRemoteGun(uid),
                    ),
                    IconButton(
                      icon: const Icon(Icons.receipt_long_rounded),
                      tooltip: 'Sales history',
                      onPressed: _openHistory,
                    ),
                    IconButton(
                      icon: const Icon(Icons.logout_rounded),
                      tooltip: 'Sign out',
                      onPressed: () => authState.signOut(),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
          body: Column(
            children: [
              if (isDesktop)
                _DesktopHeader(
                  shopName: profile?.shopName ?? 'FreshAlert',
                  onAdd: () => _showAddManualItemDialog(context, uid),
                  onScan: () => _openScanner(uid),
                  onGun: () => _openRemoteGun(uid),
                  onBilling: () => _openBilling(uid),
                  onHistory: _openHistory,
                  onSignOut: () => authState.signOut(),
                ),
              Expanded(
                child: inventoryState.isLoading && inventoryState.items.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : SafeArea(
                        top: false,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: _contentMaxWidth,
                            ),
                            child: _buildContent(
                              context,
                              inventoryState,
                              uid,
                              isDesktop: isDesktop,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
          bottomNavigationBar: isDesktop
              ? null
              : _MobileActionBar(
                  onAdd: () => _showAddManualItemDialog(context, uid),
                  onScan: () => _openScanner(uid),
                  onBilling: () => _openBilling(uid),
                ),
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    InventoryState inventoryState,
    String uid, {
    required bool isDesktop,
  }) {
    final horizontal = isDesktop ? 24.0 : 16.0;

    return Column(
      children: [
        if (!_alertBannerDismissed &&
            (inventoryState.expiringSoonCount > 0 ||
                inventoryState.expiredCount > 0))
          Padding(
            padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 0),
            child: _ExpiryAlertBanner(
              expired: inventoryState.expiredCount,
              expiring: inventoryState.expiringSoonCount,
              isActive: inventoryState.expiryAlertsOnly,
              onTap: inventoryState.toggleExpiryAlertsFilter,
              onDismiss: () {
                if (inventoryState.expiryAlertsOnly) {
                  inventoryState.toggleExpiryAlertsFilter();
                }
                setState(() => _alertBannerDismissed = true);
              },
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 0),
          child: _buildSummaryCards(inventoryState),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 10),
          child: _buildSearchRow(inventoryState),
        ),
        Expanded(
          child: inventoryState.filteredItems.isEmpty
              ? _buildEmptyState(context, inventoryState, uid)
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 24),
                  itemCount: inventoryState.filteredItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = inventoryState.filteredItems[index];
                    return _InventoryCard(
                      item: item,
                      status: ExpiryCalculator.getStatus(item.expiryDate),
                      statusColor: _statusColor(
                        ExpiryCalculator.getStatus(item.expiryDate),
                      ),
                      statusIcon: _statusIcon(
                        ExpiryCalculator.getStatus(item.expiryDate),
                      ),
                      statusLabel: _statusLabel(
                        ExpiryCalculator.getStatus(item.expiryDate),
                        item.expiryDate,
                      ),
                      onDecrement: item.quantity > 0
                          ? () => inventoryState.updateQuantity(
                              uid,
                              item.id,
                              item.quantity - 1,
                            )
                          : null,
                      onIncrement: () => inventoryState.updateQuantity(
                        uid,
                        item.id,
                        item.quantity + 1,
                      ),
                      onDelete: () => inventoryState.deleteItem(uid, item.id),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSummaryCards(InventoryState inventoryState) {
    final cards = <Widget>[
      _KpiCard(
        title: 'Total items',
        count: inventoryState.totalCount,
        icon: Icons.inventory_2_rounded,
        color: AppColors.primary,
        isSelected:
            inventoryState.statusFilter == null &&
            !inventoryState.expiryAlertsOnly,
        onTap: () => inventoryState.setStatusFilter(null),
      ),
      _KpiCard(
        title: 'Expiring soon',
        count: inventoryState.expiringSoonCount,
        icon: Icons.schedule_rounded,
        color: AppColors.amber,
        isSelected: inventoryState.statusFilter == ExpiryStatus.expiringSoon,
        onTap: () => inventoryState.setStatusFilter(ExpiryStatus.expiringSoon),
      ),
      _KpiCard(
        title: 'Expired',
        count: inventoryState.expiredCount,
        icon: Icons.error_rounded,
        color: AppColors.crimson,
        isSelected: inventoryState.statusFilter == ExpiryStatus.expired,
        onTap: () => inventoryState.setStatusFilter(ExpiryStatus.expired),
      ),
      _KpiCard(
        title: 'Safe stock',
        count: inventoryState.safeCount,
        icon: Icons.verified_rounded,
        color: AppColors.success,
        isSelected: inventoryState.statusFilter == ExpiryStatus.safe,
        onTap: () => inventoryState.setStatusFilter(ExpiryStatus.safe),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 620) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[1]),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[3]),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSearchRow(InventoryState inventoryState) {
    final hasFilter =
        inventoryState.statusFilter != null || inventoryState.expiryAlertsOnly;

    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            onChanged: (val) => inventoryState.setSearchQuery(val),
            decoration: InputDecoration(
              hintText: 'Search inventory by name, category or barcode…',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchController.clear();
                        inventoryState.setSearchQuery('');
                      },
                    )
                  : null,
            ),
          ),
        ),
        if (hasFilter) ...[
          const SizedBox(width: 10),
          IconButton.filledTonal(
            tooltip: 'Clear filters',
            onPressed: () => inventoryState.setStatusFilter(null),
            icon: const Icon(Icons.filter_alt_off_rounded),
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    InventoryState inventoryState,
    String uid,
  ) {
    final hasAnyItems = inventoryState.items.isNotEmpty;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(
                color: AppColors.primaryWash,
                shape: BoxShape.circle,
              ),
              child: Icon(
                hasAnyItems
                    ? Icons.filter_alt_off_outlined
                    : Icons.inventory_2_outlined,
                size: 34,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              hasAnyItems ? 'No items match your filters' : 'No inventory yet',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              hasAnyItems
                  ? 'Try clearing the search or expiry filter.'
                  : 'Scan a barcode or add your first product manually.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 18),
            if (hasAnyItems)
              OutlinedButton.icon(
                onPressed: () {
                  _searchController.clear();
                  inventoryState.setSearchQuery('');
                  inventoryState.setStatusFilter(null);
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Clear filters'),
              )
            else
              FilledButton.icon(
                onPressed: () => _showAddManualItemDialog(context, uid),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add first item'),
              ),
          ],
        ),
      ),
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _formatDate(DateTime date) {
    return '${_two(date.day)}/${_two(date.month)}/${date.year}';
  }
}

// ---------------------------------------------------------------------------
// Navigation shell
// ---------------------------------------------------------------------------

class _DesktopHeader extends StatelessWidget {
  final String shopName;
  final VoidCallback onAdd;
  final VoidCallback onScan;
  final VoidCallback onGun;
  final VoidCallback onBilling;
  final VoidCallback onHistory;
  final VoidCallback onSignOut;

  const _DesktopHeader({
    required this.shopName,
    required this.onAdd,
    required this.onScan,
    required this.onGun,
    required this.onBilling,
    required this.onHistory,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryStrong],
                  ),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: const Icon(
                  Icons.eco_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    shopName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: AppColors.ink,
                    ),
                  ),
                  const Text(
                    'FreshAlert retail console',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _PillButton(
                          icon: Icons.add_rounded,
                          label: 'Add item',
                          onPressed: onAdd,
                        ),
                        const SizedBox(width: 8),
                        _PillButton(
                          icon: Icons.qr_code_scanner_rounded,
                          label: 'Scan item',
                          onPressed: onScan,
                          primary: true,
                        ),
                        const SizedBox(width: 8),
                        _PillButton(
                          icon: Icons.phone_android_rounded,
                          label: 'Phone gun',
                          onPressed: onGun,
                        ),
                        const SizedBox(width: 8),
                        _PillButton(
                          icon: Icons.point_of_sale_rounded,
                          label: 'POS billing',
                          onPressed: onBilling,
                        ),
                        const SizedBox(width: 8),
                        _PillButton(
                          icon: Icons.receipt_long_rounded,
                          label: 'Sales history',
                          onPressed: onHistory,
                        ),
                        const SizedBox(width: 8),
                        _PillButton(
                          icon: Icons.logout_rounded,
                          label: 'Sign out',
                          onPressed: onSignOut,
                          danger: true,
                        ),
                      ],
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

class _PillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool primary;
  final bool danger;

  const _PillButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = primary
        ? Colors.white
        : (danger ? AppColors.crimson : AppColors.ink);
    final background = primary ? AppColors.primary : AppColors.card;
    final border = primary
        ? AppColors.primary
        : (danger ? AppColors.crimsonSoft : AppColors.border);

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: foreground),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileActionBar extends StatelessWidget {
  final VoidCallback onAdd;
  final VoidCallback onScan;
  final VoidCallback onBilling;

  const _MobileActionBar({
    required this.onAdd,
    required this.onScan,
    required this.onBilling,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text('Add'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onScan,
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
                    label: const Text('Scan'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: onBilling,
                    icon: const Icon(Icons.point_of_sale_rounded, size: 19),
                    label: const Text('Billing'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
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

// ---------------------------------------------------------------------------
// Overview widgets
// ---------------------------------------------------------------------------

class _KpiCard extends StatelessWidget {
  final String title;
  final int count;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _KpiCard({
    required this.title,
    required this.count,
    required this.icon,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isSelected
                  ? [
                      color.withValues(alpha: 0.18),
                      color.withValues(alpha: 0.06),
                    ]
                  : [AppColors.card, color.withValues(alpha: 0.05)],
            ),
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(
              color: isSelected ? color : AppColors.border,
              width: isSelected ? 1.6 : 1,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                    ),
                    child: Icon(icon, size: 16, color: color),
                  ),
                  const Spacer(),
                  if (isSelected)
                    Icon(Icons.check_circle_rounded, size: 16, color: color),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '$count',
                style: tabularNumberStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  height: 1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpiryAlertBanner extends StatelessWidget {
  final int expired;
  final int expiring;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  const _ExpiryAlertBanner({
    required this.expired,
    required this.expiring,
    required this.isActive,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final accent = expired > 0 ? AppColors.crimson : AppColors.amber;
    final wash = expired > 0 ? AppColors.crimsonWash : AppColors.amberWash;

    final parts = <String>[];
    if (expired > 0) parts.add('$expired expired');
    if (expiring > 0) parts.add('$expiring expiring within 7 days');
    final message = parts.join(' and ');

    final foreground = isActive ? Colors.white : AppColors.ink;

    return Material(
      color: isActive ? accent : wash,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(
              color: isActive ? accent : accent.withValues(alpha: 0.35),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isActive
                      ? Colors.white.withValues(alpha: 0.2)
                      : accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: isActive ? Colors.white : accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isActive ? 'Showing expiry alerts' : 'Expiry alert',
                      style: TextStyle(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isActive
                          ? 'Tap to clear the expiry filter'
                          : '$message — tap to review',
                      style: TextStyle(
                        color: foreground.withValues(alpha: 0.82),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: foreground.withValues(alpha: 0.9),
              ),
              IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 17,
                  color: foreground.withValues(alpha: 0.9),
                ),
                tooltip: 'Dismiss',
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InventoryCard extends StatelessWidget {
  final InventoryItem item;
  final ExpiryStatus status;
  final Color statusColor;
  final IconData statusIcon;
  final String statusLabel;
  final VoidCallback? onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onDelete;

  const _InventoryCard({
    required this.item,
    required this.status,
    required this.statusColor,
    required this.statusIcon,
    required this.statusLabel,
    required this.onDecrement,
    required this.onIncrement,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isOutOfStock = item.quantity == 0;
    final isLowStock = item.quantity > 0 && item.quantity <= 2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  child: Icon(statusIcon, color: statusColor, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.category.trim().isEmpty ? 'General' : item.category}'
                        ' • ${item.barcode}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Delete item',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.crimson,
                    size: 19,
                  ),
                  onPressed: onDelete,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _Pill(label: statusLabel, icon: statusIcon, color: statusColor),
                if (item.unitPrice > 0)
                  _Pill(
                    label: '₹${item.unitPrice.toStringAsFixed(2)}',
                    icon: Icons.currency_rupee_rounded,
                    color: AppColors.primary,
                  ),
                if (isOutOfStock)
                  const _Pill(
                    label: 'Out of stock',
                    icon: Icons.remove_shopping_cart_rounded,
                    color: AppColors.crimson,
                  )
                else if (isLowStock)
                  const _Pill(
                    label: 'Low stock',
                    icon: Icons.inventory_2_outlined,
                    color: AppColors.amber,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Text(
                  'Stock quantity',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                _StockStepper(
                  quantity: item.quantity,
                  onDecrement: onDecrement,
                  onIncrement: onIncrement,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  const _Pill({required this.label, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 11,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _StockStepper extends StatelessWidget {
  final int quantity;
  final VoidCallback? onDecrement;
  final VoidCallback onIncrement;

  const _StockStepper({
    required this.quantity,
    required this.onDecrement,
    required this.onIncrement,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepButton(icon: Icons.remove_rounded, onTap: onDecrement),
        SizedBox(
          width: 48,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: animation, child: child),
            ),
            child: Text(
              '$quantity',
              key: ValueKey<int>(quantity),
              textAlign: TextAlign.center,
              style: tabularNumberStyle(fontSize: 16),
            ),
          ),
        ),
        _StepButton(icon: Icons.add_rounded, onTap: onIncrement),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _StepButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: enabled ? AppColors.primarySoft : AppColors.slateWash,
      borderRadius: BorderRadius.circular(AppRadii.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: SizedBox(
          width: 36,
          height: 36,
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

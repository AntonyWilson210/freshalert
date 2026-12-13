import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_application_1/state/auth_state.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';
import 'package:flutter_application_1/ui/billing/billing_screen.dart';
import 'package:flutter_application_1/ui/scanner/scanner_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _alertBannerDismissed = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Color _getStatusColor(ExpiryStatus status) {
    switch (status) {
      case ExpiryStatus.expired:
        return Colors.red;
      case ExpiryStatus.expiringSoon:
        return Colors.orange;
      case ExpiryStatus.safe:
        return Colors.green;
      case ExpiryStatus.noExpiry:
        return Colors.grey;
    }
  }

  String _getStatusLabel(ExpiryStatus status, DateTime? expiryDate) {
    if (expiryDate == null) return 'No Expiry';
    final days = ExpiryCalculator.getDaysRemaining(expiryDate);
    if (days == null) return 'No Expiry';
    if (days < 0) return 'Expired (${days.abs()}d ago)';
    if (days == 0) return 'Expires Today!';
    if (days == 1) return 'Expires Tomorrow';
    return 'Expires in ${days}d';
  }

  void _showAddManualItemDialog(BuildContext context, String uid) {
    final nameController = TextEditingController();
    final barcodeController = TextEditingController();
    final quantityController = TextEditingController(text: '1');
    DateTime? explicitExpiryDate;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: const Text('Add Inventory Item'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: 'Item Name'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: barcodeController,
                      decoration: const InputDecoration(labelText: 'Barcode / SKU'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: quantityController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Quantity'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            explicitExpiryDate == null
                                ? 'No explicit expiry date selected'
                                : 'Expiry: ${explicitExpiryDate.toString().split(' ').first}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(const Duration(days: 7)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                            );
                            if (picked != null) {
                              setStateDialog(() {
                                explicitExpiryDate = picked;
                              });
                            }
                          },
                          child: const Text('Pick Date'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final name = nameController.text.trim();
                    final barcode = barcodeController.text.trim();
                    final quantity = int.tryParse(quantityController.text.trim()) ?? 1;

                    if (name.isEmpty) return;

                    final newItem = InventoryItem(
                      id: '',
                      barcode: barcode.isEmpty ? 'BARCODE-${DateTime.now().millisecondsSinceEpoch}' : barcode,
                      name: name,
                      quantity: quantity,
                      addedDate: DateTime.now(),
                      expiryDate: explicitExpiryDate,
                      createdAt: DateTime.now(),
                    );

                    await Provider.of<InventoryState>(context, listen: false).addItem(uid, newItem);
                    if (context.mounted) Navigator.pop(dialogContext);
                  },
                  child: const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildExpiryAlertBanner(InventoryState inventoryState) {
    final expiring = inventoryState.expiringSoonCount;
    final expired = inventoryState.expiredCount;
    final isActive = inventoryState.expiryAlertsOnly;

    final parts = <String>[];
    if (expired > 0) parts.add('$expired expired');
    if (expiring > 0) parts.add('$expiring expiring soon');
    final message = parts.join(' · ');

    final accent = expired > 0 ? Colors.red.shade700 : Colors.orange.shade800;
    final background = expired > 0 ? Colors.red.shade50 : Colors.orange.shade50;
    final foreground = isActive ? Colors.white : accent;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Material(
        color: isActive ? accent : background,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => inventoryState.toggleExpiryAlertsFilter(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.notifications_active, color: foreground),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isActive
                        ? 'Showing expiring & expired items — tap to clear'
                        : '$message — tap to review',
                    style: TextStyle(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: isActive ? Colors.white70 : accent,
                  ),
                  tooltip: 'Dismiss',
                  onPressed: () {
                    if (inventoryState.expiryAlertsOnly) {
                      inventoryState.toggleExpiryAlertsFilter();
                    }
                    setState(() => _alertBannerDismissed = true);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthState>();
    final inventoryState = context.watch<InventoryState>();
    final profile = authState.userProfile;
    final user = authState.currentUser;
    final uid = user?.uid ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(profile?.shopName ?? 'FreshAlert Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: () => authState.signOut(),
          ),
        ],
      ),
      body: inventoryState.isLoading && inventoryState.items.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (!_alertBannerDismissed &&
                    (inventoryState.expiringSoonCount > 0 ||
                        inventoryState.expiredCount > 0))
                  _buildExpiryAlertBanner(inventoryState),

                // Summary Cards
                Padding(
                  padding: const EdgeInsets.all(12.0),
                    child: GridView.count(
                      crossAxisCount: 4,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      childAspectRatio: 1.1,
                    children: [
                      _SummaryCard(
                        title: 'Total',
                        count: inventoryState.totalCount,
                        color: Colors.blue,
                        isSelected: inventoryState.statusFilter == null,
                        onTap: () => inventoryState.setStatusFilter(null),
                      ),
                      _SummaryCard(
                        title: 'Expiring',
                        count: inventoryState.expiringSoonCount,
                        color: Colors.orange,
                        isSelected: inventoryState.statusFilter == ExpiryStatus.expiringSoon,
                        onTap: () => inventoryState.setStatusFilter(ExpiryStatus.expiringSoon),
                      ),
                      _SummaryCard(
                        title: 'Expired',
                        count: inventoryState.expiredCount,
                        color: Colors.red,
                        isSelected: inventoryState.statusFilter == ExpiryStatus.expired,
                        onTap: () => inventoryState.setStatusFilter(ExpiryStatus.expired),
                      ),
                      _SummaryCard(
                        title: 'Safe',
                        count: inventoryState.safeCount,
                        color: Colors.green,
                        isSelected: inventoryState.statusFilter == ExpiryStatus.safe,
                        onTap: () => inventoryState.setStatusFilter(ExpiryStatus.safe),
                      ),
                    ],
                  ),
                ),

                // Search & Filter Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (val) => inventoryState.setSearchQuery(val),
                          decoration: InputDecoration(
                            hintText: 'Search inventory by name or barcode...',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear),
                                    onPressed: () {
                                      _searchController.clear();
                                      inventoryState.setSearchQuery('');
                                    },
                                  )
                                : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                          ),
                        ),
                      ),
                      if (inventoryState.statusFilter != null) ...[
                        const SizedBox(width: 8),
                        ActionChip(
                          label: const Text('Clear Filter'),
                          onPressed: () => inventoryState.setStatusFilter(null),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Items List
                Expanded(
                  child: inventoryState.filteredItems.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey),
                              const SizedBox(height: 12),
                              Text(
                                inventoryState.items.isEmpty
                                    ? 'No inventory items yet.'
                                    : 'No items match filter.',
                                style: const TextStyle(color: Colors.grey, fontSize: 16),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: () => _showAddManualItemDialog(context, uid),
                                icon: const Icon(Icons.add),
                                label: const Text('Add First Item'),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: inventoryState.filteredItems.length,
                          itemBuilder: (context, index) {
                            final item = inventoryState.filteredItems[index];
                            final status = ExpiryCalculator.getStatus(item.expiryDate);
                            final color = _getStatusColor(status);
                            final statusLabel = _getStatusLabel(status, item.expiryDate);
                            final isOutOfStock = item.quantity == 0;
                            final isLowStock = item.quantity > 0 && item.quantity <= 2;

                            return Card(
                              elevation: 2,
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: color.withValues(alpha: 0.4), width: 1.5),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                title: Text(
                                  item.name,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 4),
                                    Text('Barcode: ${item.barcode}', style: const TextStyle(fontSize: 12)),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: color.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            statusLabel,
                                            style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11),
                                          ),
                                        ),
                                        if (isOutOfStock || isLowStock)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: (isOutOfStock ? Colors.red : Colors.orange)
                                                  .withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  isOutOfStock
                                                      ? Icons.remove_shopping_cart
                                                      : Icons.inventory_2_outlined,
                                                  size: 12,
                                                  color: isOutOfStock ? Colors.red : Colors.orange.shade800,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  isOutOfStock ? 'Out of Stock' : 'Low Stock',
                                                  style: TextStyle(
                                                    color: isOutOfStock ? Colors.red : Colors.orange.shade800,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                                      onPressed: () => inventoryState.updateQuantity(uid, item.id, item.quantity - 1),
                                    ),
                                    Text(
                                      '${item.quantity}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline, size: 20),
                                      onPressed: () => inventoryState.updateQuantity(uid, item.id, item.quantity + 1),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                      onPressed: () => inventoryState.deleteItem(uid, item.id),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
      bottomNavigationBar: BottomAppBar(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              ElevatedButton.icon(
                onPressed: () => _showAddManualItemDialog(context, uid),
                icon: const Icon(Icons.add),
                label: const Text('Add Item'),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ScannerScreen(
                        uid: uid,
                        scanState: context.read<ScanState>(),
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan Item'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade50, foregroundColor: Colors.blue.shade800),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => BillingScreen(uid: uid)),
                  );
                },
                icon: const Icon(Icons.point_of_sale),
                label: const Text('Billing'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade50, foregroundColor: Colors.green.shade800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final int count;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _SummaryCard({
    required this.title,
    required this.count,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.2) : color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? color : color.withValues(alpha: 0.3),
            width: isSelected ? 2.0 : 1.0,
          ),
        ),
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color.withValues(alpha: 0.9),
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

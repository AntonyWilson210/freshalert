import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/state/inventory_state.dart';

class BillHistorySheet extends StatelessWidget {
  const BillHistorySheet({super.key});

  @override
  Widget build(BuildContext context) {
    final bills = context.watch<InventoryState>().bills;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.82,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.receipt_long),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Recent Bills',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: bills.isEmpty
                ? const _EmptyBills()
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: bills.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) =>
                        _BillTile(bill: bills[index]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmptyBills extends StatelessWidget {
  const _EmptyBills();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_outlined, size: 56, color: Colors.grey),
          SizedBox(height: 8),
          Text(
            'No completed bills yet.',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

class _BillTile extends StatelessWidget {
  final BillRecord bill;

  const _BillTile({required this.bill});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        key: PageStorageKey<String>(bill.id),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        title: Text(
          '₹${bill.totalAmount.toStringAsFixed(2)}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${bill.itemCount} items • ${_formatTimestamp(bill.createdAt)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.expand_more),
        children: [
          const Divider(height: 1),
          for (final item in bill.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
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
                          '${item.quantity} × ₹${item.unitPrice.toStringAsFixed(2)}'
                          '${item.expiryDate == null ? '' : ' • exp ${_formatDate(item.expiryDate!)}'}',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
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
        ],
      ),
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _formatDate(DateTime date) {
    return '${_two(date.day)}/${_two(date.month)}/${date.year}';
  }

  static String _formatTimestamp(DateTime date) {
    return '${_formatDate(date)} ${_two(date.hour)}:${_two(date.minute)}';
  }
}

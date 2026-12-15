import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/models/bill_record.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/ui/theme/app_theme.dart';

class BillHistorySheet extends StatelessWidget {
  const BillHistorySheet({super.key});

  @override
  Widget build(BuildContext context) {
    final bills = context.watch<InventoryState>().bills;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.84,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primaryWash,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  child: const Icon(
                    Icons.receipt_long_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Sales history',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${bills.length} completed ${bills.length == 1 ? 'sale' : 'sales'}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: bills.isEmpty
                ? const _EmptyBills()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                    itemCount: bills.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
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
    return Center(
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
              Icons.receipt_long_outlined,
              size: 30,
              color: AppColors.faint,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'No completed sales yet',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Finished bills will appear here.',
            style: TextStyle(fontSize: 12.5, color: AppColors.muted),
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
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>(bill.id),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.successWash,
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
            child: const Icon(
              Icons.check_circle_rounded,
              color: AppColors.success,
              size: 20,
            ),
          ),
          title: Text(
            '₹${bill.totalAmount.toStringAsFixed(2)}',
            style: tabularNumberStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          subtitle: Text(
            '${bill.itemCount} ${bill.itemCount == 1 ? 'item' : 'items'} • '
            '${_formatTimestamp(bill.createdAt)}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          trailing: const Icon(
            Icons.expand_more_rounded,
            color: AppColors.muted,
          ),
          children: [
            const Divider(height: 1),
            for (final item in bill.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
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
                            '${item.quantity} × ₹${item.unitPrice.toStringAsFixed(2)}'
                            '${item.expiryDate == null ? '' : ' • exp ${_formatDate(item.expiryDate!)}'}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.muted,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '₹${item.lineTotal.toStringAsFixed(2)}',
                      style: tabularNumberStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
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

  static String _formatTimestamp(DateTime date) {
    return '${_formatDate(date)} ${_two(date.hour)}:${_two(date.minute)}';
  }
}

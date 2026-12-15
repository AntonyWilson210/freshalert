import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_application_1/models/bill_record.dart';

class CheckoutException implements Exception {
  final String message;

  CheckoutException(this.message);

  @override
  String toString() => message;
}

class BillRepository {
  final FirebaseFirestore _firestore;

  BillRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _itemsCollection(String uid) {
    return _firestore.collection('items').doc(uid).collection('items');
  }

  CollectionReference<Map<String, dynamic>> _billsCollection(String uid) {
    return _firestore.collection('users').doc(uid).collection('bills');
  }

  Stream<List<BillRecord>> streamBills(String uid) {
    if (uid.isEmpty) return Stream.value(const <BillRecord>[]);

    return _billsCollection(uid).snapshots().map((snapshot) {
      final bills = snapshot.docs
          .map((doc) => BillRecord.fromMap(doc.data(), docId: doc.id))
          .toList();
      bills.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return bills;
    });
  }

  Future<List<BillRecord>> fetchBills(String uid) async {
    if (uid.isEmpty) return const <BillRecord>[];
    final snapshot = await _billsCollection(uid).get();
    final bills = snapshot.docs
        .map((doc) => BillRecord.fromMap(doc.data(), docId: doc.id))
        .toList();
    bills.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return bills;
  }

  Future<BillRecord> processCheckout({
    required String uid,
    required List<BillItem> items,
  }) async {
    if (uid.isEmpty) {
      throw CheckoutException('You must be signed in to complete a sale.');
    }
    if (items.isEmpty) {
      throw CheckoutException('Cart is empty.');
    }

    final billRef = _billsCollection(uid).doc();
    final totalAmount = items.fold<double>(
      0.0,
      (acc, item) => acc + item.lineTotal,
    );
    final bill = BillRecord(
      id: billRef.id,
      userId: uid,
      items: items,
      totalAmount: totalAmount,
      createdAt: DateTime.now(),
    );

    final aggregated = <String, int>{};
    final names = <String, String>{};
    for (final item in items) {
      if (item.itemId.isEmpty) {
        throw CheckoutException(
          '"${item.productName}" is missing its item id.',
        );
      }
      if (item.quantity <= 0) {
        throw CheckoutException('Invalid quantity for "${item.productName}".');
      }
      aggregated.update(
        item.itemId,
        (value) => value + item.quantity,
        ifAbsent: () => item.quantity,
      );
      names[item.itemId] = item.productName;
    }

    await _firestore.runTransaction((transaction) async {
      final remainingById = <String, int>{};
      for (final entry in aggregated.entries) {
        final docRef = _itemsCollection(uid).doc(entry.key);
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) {
          throw CheckoutException(
            '"${names[entry.key] ?? 'An item'}" is no longer in stock.',
          );
        }

        final data = snapshot.data() ?? const <String, dynamic>{};
        final current = (data['quantity'] as num?)?.toInt() ?? 0;
        final remaining = current - entry.value;
        if (remaining < 0) {
          throw CheckoutException(
            'Not enough stock for "${names[entry.key] ?? 'item'}". '
            'Only $current left.',
          );
        }
        remainingById[entry.key] = remaining;
      }

      for (final entry in remainingById.entries) {
        final docRef = _itemsCollection(uid).doc(entry.key);
        if (entry.value <= 0) {
          transaction.delete(docRef);
        } else {
          transaction.update(docRef, {'quantity': entry.value});
        }
      }

      transaction.set(billRef, bill.toMap());
    });

    return bill;
  }
}

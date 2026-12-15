import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_application_1/models/inventory_item.dart';

class InventoryRepository {
  final FirebaseFirestore _firestore;

  InventoryRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _itemsCollection(String uid) {
    return _firestore.collection('items').doc(uid).collection('items');
  }

  /// Stream inventory items from items/{uid}/items.
  /// Ordered safely in Dart so items missing `createdAt` from legacy manual entries
  /// still appear instead of vanishing.
  Stream<List<InventoryItem>> streamItems(String uid) {
    if (uid.isEmpty) {
      return Stream.value([]);
    }

    return _itemsCollection(uid).snapshots().map((snapshot) {
      final items = snapshot.docs.map((doc) {
        return InventoryItem.fromMap(doc.data(), docId: doc.id);
      }).toList();

      // Sort safely in Dart (newest createdAt first)
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      return items;
    });
  }

  /// Fetch inventory items once
  Future<List<InventoryItem>> fetchItems(String uid) async {
    if (uid.isEmpty) return [];

    try {
      final snapshot = await _itemsCollection(uid).get();
      final items = snapshot.docs.map((doc) {
        return InventoryItem.fromMap(doc.data(), docId: doc.id);
      }).toList();

      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return items;
    } catch (_) {
      return [];
    }
  }

  /// Add an inventory item.
  ///
  /// [unitPrice] defaults to `0.0`. When a positive price is supplied it
  /// overrides the item's own price, so callers can pass the freshly parsed
  /// value without rebuilding the whole item.
  Future<String> addItem(
    String uid,
    InventoryItem item, {
    double unitPrice = 0.0,
  }) async {
    final docRef = item.id.isNotEmpty
        ? _itemsCollection(uid).doc(item.id)
        : _itemsCollection(uid).doc();

    final pricedItem = unitPrice > 0
        ? item.copyWith(unitPrice: unitPrice)
        : item;
    final data = pricedItem.copyWith(id: docRef.id).toMap();
    await docRef.set(data, SetOptions(merge: true));
    return docRef.id;
  }

  /// Update item quantity
  Future<void> updateQuantity(
    String uid,
    String itemId,
    int newQuantity,
  ) async {
    await _itemsCollection(uid).doc(itemId).update({'quantity': newQuantity});
  }

  /// Delete an inventory item
  Future<void> deleteItem(String uid, String itemId) async {
    await _itemsCollection(uid).doc(itemId).delete();
  }
}

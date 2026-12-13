import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_application_1/models/product.dart';

class ProductRepository {
  final FirebaseFirestore _firestore;

  ProductRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Alias for getProduct as requested by Step 7 requirements
  Future<Product?> findByBarcode(String barcode) async {
    return getProduct(barcode);
  }

  /// Query products/{barcode} directly by document ID first,
  /// with a fallback query where('barcode', isEqualTo: barcode)
  /// so both seeded products and legacy scanner-added products are found
  /// without downloading the whole collection.
  Future<Product?> getProduct(String barcode) async {
    if (barcode.trim().isEmpty) return null;

    try {
      final trimmed = barcode.trim();
      // 1. Direct doc ID lookup
      final docRef = _firestore.collection('products').doc(trimmed);
      final docSnap = await docRef.get();
      if (docSnap.exists && docSnap.data() != null) {
        return Product.fromMap(docSnap.data()!);
      }

      // 2. Fallback query by 'barcode' field
      final querySnap = await _firestore
          .collection('products')
          .where('barcode', isEqualTo: trimmed)
          .limit(1)
          .get();

      if (querySnap.docs.isNotEmpty) {
        return Product.fromMap(querySnap.docs.first.data());
      }
    } catch (_) {}
    return null;
  }

  /// Add or update a product in products/{barcode}
  Future<void> saveProduct(Product product) async {
    final docId = product.barcode.isNotEmpty
        ? product.barcode
        : _firestore.collection('products').doc().id;
    await _firestore
        .collection('products')
        .doc(docId)
        .set(product.toMap(), SetOptions(merge: true));
  }
}

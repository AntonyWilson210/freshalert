import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_application_1/models/product.dart';
import 'package:http/http.dart' as http;

/// Resolves product metadata for a scanned barcode in a strict, cache-first
/// order:
///
/// 1. The shared Firestore catalogue at `products/{barcode}` (also queried by
///    the legacy `barcode` field so old seeded data keeps working).
/// 2. The Open Food Facts REST API when the SKU has never been seen before.
///    Successful lookups are saved back into `products/{barcode}` so every
///    later scan is instant and works offline.
///
/// Tier 1 (the signed-in shop's own inventory) is applied by [ScanState] before
/// this repository is consulted.
class ProductRepository {
  static const String _openFoodFactsBase =
      'https://world.openfoodfacts.org/api/v2/product';
  static const Duration _remoteTimeout = Duration(seconds: 5);

  final FirebaseFirestore _firestore;
  final http.Client _httpClient;

  ProductRepository({FirebaseFirestore? firestore, http.Client? httpClient})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _httpClient = httpClient ?? http.Client();

  /// Alias for getProduct as requested by Step 7 requirements.
  Future<Product?> findByBarcode(String barcode) {
    return getProduct(barcode);
  }

  /// Cache-first lookup: Firestore catalogue, then Open Food Facts.
  Future<Product?> getProduct(String barcode) async {
    final trimmed = barcode.trim();
    if (trimmed.isEmpty) return null;

    final cached = await _findInFirestore(trimmed);
    if (cached != null) return cached;

    final remote = await _fetchFromOpenFoodFacts(trimmed);
    if (remote == null) return null;

    // Cache the API result so future scans resolve locally and instantly.
    try {
      await saveProduct(remote);
    } catch (error) {
      debugPrint('PRODUCT: failed to cache $trimmed: $error');
    }
    return remote;
  }

  Future<Product?> _findInFirestore(String barcode) async {
    try {
      // 1. Direct doc ID lookup.
      final docRef = _firestore.collection('products').doc(barcode);
      final docSnap = await docRef.get();
      if (docSnap.exists && docSnap.data() != null) {
        final product = Product.fromMap(docSnap.data()!);
        if (product.name.trim().isNotEmpty) return product;
      }

      // 2. Fallback query by the legacy `barcode` field.
      final querySnap = await _firestore
          .collection('products')
          .where('barcode', isEqualTo: barcode)
          .limit(1)
          .get();

      if (querySnap.docs.isNotEmpty) {
        final product = Product.fromMap(querySnap.docs.first.data());
        if (product.name.trim().isNotEmpty) return product;
      }
    } catch (error) {
      debugPrint('PRODUCT: Firestore lookup failed for $barcode: $error');
    }
    return null;
  }

  /// Tier 3: Open Food Facts. Returns null when the barcode is not found, the
  /// request times out, or the payload has no usable name.
  Future<Product?> _fetchFromOpenFoodFacts(String barcode) async {
    final uri = Uri.parse('$_openFoodFactsBase/$barcode.json');
    try {
      final response = await _httpClient
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(_remoteTimeout);

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final rawProduct = decoded['product'];
      if (rawProduct is! Map) return null;
      final data = Map<String, dynamic>.from(rawProduct);

      final brand = _readText(data['brands']);
      final name = _readText(data['product_name']) != ''
          ? _readText(data['product_name'])
          : (_readText(data['product_name_en']) != ''
                ? _readText(data['product_name_en'])
                : (_readText(data['generic_name']) != ''
                      ? _readText(data['generic_name'])
                      : brand));

      if (name.trim().isEmpty) return null;

      final category = _firstCategory(data['categories']);
      final imageUrl = _readText(data['image_front_small_url']) != ''
          ? _readText(data['image_front_small_url'])
          : (_readText(data['image_front_url']) != ''
                ? _readText(data['image_front_url'])
                : _readText(data['image_url']));

      return Product(
        barcode: barcode,
        name: name,
        category: category.isEmpty ? 'General' : category,
        brand: brand,
        price: 0,
        imageUrl: imageUrl,
      );
    } catch (error) {
      debugPrint('PRODUCT: Open Food Facts lookup failed for $barcode: $error');
      return null;
    }
  }

  static String _readText(dynamic value) {
    if (value == null) return '';
    if (value is String) return value.trim();
    if (value is Iterable) {
      for (final entry in value) {
        final text = _readText(entry);
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }

  static String _firstCategory(dynamic value) {
    final raw = _readText(value);
    if (raw.isEmpty) return '';
    return raw.split(',').first.trim();
  }

  /// Add or update a product in products/{barcode}.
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

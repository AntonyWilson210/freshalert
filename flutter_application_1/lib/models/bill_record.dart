class BillItem {
  final String itemId;
  final String barcode;
  final String productName;
  final double unitPrice;
  final int quantity;
  final double lineTotal;
  final DateTime? expiryDate;

  BillItem({
    required this.itemId,
    required this.barcode,
    required this.productName,
    required this.unitPrice,
    required this.quantity,
    double? lineTotal,
    this.expiryDate,
  }) : lineTotal = lineTotal ?? unitPrice * quantity;

  factory BillItem.fromMap(Map<String, dynamic> map) {
    final unitPrice = (map['unitPrice'] as num?)?.toDouble() ?? 0.0;
    final quantity = (map['quantity'] as num?)?.toInt() ?? 0;
    return BillItem(
      itemId: map['itemId']?.toString() ?? '',
      barcode: map['barcode']?.toString() ?? '',
      productName: map['productName']?.toString() ?? '',
      unitPrice: unitPrice,
      quantity: quantity,
      lineTotal: (map['lineTotal'] as num?)?.toDouble() ?? unitPrice * quantity,
      expiryDate: _parseDate(map['expiryDate']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'itemId': itemId,
      'barcode': barcode,
      'productName': productName,
      'unitPrice': unitPrice,
      'quantity': quantity,
      'lineTotal': lineTotal,
      'expiryDate': expiryDate?.toIso8601String(),
    };
  }

  BillItem copyWith({
    String? itemId,
    String? barcode,
    String? productName,
    double? unitPrice,
    int? quantity,
    double? lineTotal,
    DateTime? expiryDate,
  }) {
    return BillItem(
      itemId: itemId ?? this.itemId,
      barcode: barcode ?? this.barcode,
      productName: productName ?? this.productName,
      unitPrice: unitPrice ?? this.unitPrice,
      quantity: quantity ?? this.quantity,
      lineTotal: lineTotal ?? this.lineTotal,
      expiryDate: expiryDate ?? this.expiryDate,
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    try {
      if (value.runtimeType.toString() == 'Timestamp' ||
          value.toString().contains('Timestamp')) {
        return (value as dynamic).toDate() as DateTime;
      }
    } catch (_) {}
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }
}

class BillRecord {
  final String id;
  final String userId;
  final List<BillItem> items;
  final double totalAmount;
  final DateTime createdAt;

  const BillRecord({
    required this.id,
    required this.userId,
    required this.items,
    required this.totalAmount,
    required this.createdAt,
  });

  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);

  factory BillRecord.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawItems = map['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((item) => BillItem.fromMap(Map<String, dynamic>.from(item)))
              .toList()
        : <BillItem>[];

    final computedTotal = items.fold<double>(
      0,
      (sum, item) => sum + item.lineTotal,
    );

    return BillRecord(
      id: docId ?? map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      items: items,
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? computedTotal,
      createdAt: _parseDate(map['createdAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id.isNotEmpty) 'id': id,
      'userId': userId,
      'items': items.map((item) => item.toMap()).toList(),
      'totalAmount': totalAmount,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  BillRecord copyWith({
    String? id,
    String? userId,
    List<BillItem>? items,
    double? totalAmount,
    DateTime? createdAt,
  }) {
    return BillRecord(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      items: items ?? this.items,
      totalAmount: totalAmount ?? this.totalAmount,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    try {
      if (value.runtimeType.toString() == 'Timestamp' ||
          value.toString().contains('Timestamp')) {
        return (value as dynamic).toDate() as DateTime;
      }
    } catch (_) {}
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }
}

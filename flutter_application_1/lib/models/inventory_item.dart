class InventoryItem {
  final String id;
  final String barcode;
  final String name;
  final String category;
  final int quantity;
  final double unitPrice;
  final DateTime addedDate;
  final DateTime? expiryDate;
  final DateTime createdAt;

  const InventoryItem({
    required this.id,
    required this.barcode,
    required this.name,
    this.category = '',
    required this.quantity,
    this.unitPrice = 0,
    required this.addedDate,
    this.expiryDate,
    required this.createdAt,
  });

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    try {
      if (value.runtimeType.toString() == 'Timestamp' ||
          value.toString().contains('Timestamp')) {
        return (value as dynamic).toDate();
      }
    } catch (_) {}
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }

  factory InventoryItem.fromMap(Map<String, dynamic> map, {String? docId}) {
    final parsedCreatedAt = _parseDate(map['createdAt']);
    return InventoryItem(
      id: docId ?? map['id']?.toString() ?? '',
      barcode: map['barcode']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      category: map['category']?.toString() ?? '',
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
      unitPrice:
          (map['unitPrice'] as num?)?.toDouble() ??
          (map['price'] as num?)?.toDouble() ??
          0,
      addedDate: _parseDate(map['addedDate']) ?? DateTime.now(),
      expiryDate: _parseDate(map['expiryDate']),
      createdAt: parsedCreatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'barcode': barcode,
      'name': name,
      'category': category,
      'quantity': quantity,
      'unitPrice': unitPrice,
      'addedDate': addedDate.toIso8601String(),
      'expiryDate': expiryDate?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
    };
  }

  InventoryItem copyWith({
    String? id,
    String? barcode,
    String? name,
    String? category,
    int? quantity,
    double? unitPrice,
    DateTime? addedDate,
    DateTime? expiryDate,
    DateTime? createdAt,
  }) {
    return InventoryItem(
      id: id ?? this.id,
      barcode: barcode ?? this.barcode,
      name: name ?? this.name,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      addedDate: addedDate ?? this.addedDate,
      expiryDate: expiryDate ?? this.expiryDate,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is InventoryItem &&
        other.id == id &&
        other.barcode == barcode &&
        other.name == name &&
        other.category == category &&
        other.quantity == quantity &&
        other.unitPrice == unitPrice &&
        other.addedDate == addedDate &&
        other.expiryDate == expiryDate &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode {
    return Object.hash(
      id,
      barcode,
      name,
      category,
      quantity,
      unitPrice,
      addedDate,
      expiryDate,
      createdAt,
    );
  }
}

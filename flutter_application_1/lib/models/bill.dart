class BillItem {
  final String barcode;
  final String name;
  final double price;
  final int quantity;

  const BillItem({
    required this.barcode,
    required this.name,
    required this.price,
    required this.quantity,
  });

  factory BillItem.fromMap(Map<String, dynamic> map) {
    return BillItem(
      barcode: map['barcode']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'barcode': barcode,
      'name': name,
      'price': price,
      'quantity': quantity,
    };
  }

  BillItem copyWith({
    String? barcode,
    String? name,
    double? price,
    int? quantity,
  }) {
    return BillItem(
      barcode: barcode ?? this.barcode,
      name: name ?? this.name,
      price: price ?? this.price,
      quantity: quantity ?? this.quantity,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BillItem &&
        other.barcode == barcode &&
        other.name == name &&
        other.price == price &&
        other.quantity == quantity;
  }

  @override
  int get hashCode {
    return Object.hash(barcode, name, price, quantity);
  }
}

class Bill {
  final String? id;
  final String customerEmail;
  final List<BillItem> items;
  final double totalAmount;
  final DateTime purchasedAt;

  const Bill({
    this.id,
    required this.customerEmail,
    required this.items,
    required this.totalAmount,
    required this.purchasedAt,
  });

  static DateTime _parseDate(dynamic value) {
    if (value is DateTime) return value;
    try {
      if (value != null &&
          (value.runtimeType.toString() == 'Timestamp' ||
              value.toString().contains('Timestamp'))) {
        return (value as dynamic).toDate();
      }
    } catch (_) {}
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return DateTime.now();
  }

  factory Bill.fromMap(Map<String, dynamic> map, {String? docId}) {
    var rawItems = map['items'];
    List<BillItem> parsedItems = [];
    if (rawItems is List) {
      parsedItems = rawItems
          .whereType<Map<String, dynamic>>()
          .map((item) => BillItem.fromMap(item))
          .toList();
    }

    return Bill(
      id: docId ?? map['id']?.toString(),
      customerEmail: map['customerEmail']?.toString() ?? '',
      items: parsedItems,
      totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0.0,
      purchasedAt: _parseDate(map['purchasedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'customerEmail': customerEmail,
      'items': items.map((item) => item.toMap()).toList(),
      'totalAmount': totalAmount,
      'purchasedAt': purchasedAt.toIso8601String(),
    };
  }

  Bill copyWith({
    String? id,
    String? customerEmail,
    List<BillItem>? items,
    double? totalAmount,
    DateTime? purchasedAt,
  }) {
    return Bill(
      id: id ?? this.id,
      customerEmail: customerEmail ?? this.customerEmail,
      items: items ?? this.items,
      totalAmount: totalAmount ?? this.totalAmount,
      purchasedAt: purchasedAt ?? this.purchasedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Bill &&
        other.id == id &&
        other.customerEmail == customerEmail &&
        other.items.length == items.length &&
        other.totalAmount == totalAmount &&
        other.purchasedAt == purchasedAt;
  }

  @override
  int get hashCode {
    return Object.hash(
      id,
      customerEmail,
      totalAmount,
      purchasedAt,
      Object.hashAll(items),
    );
  }
}

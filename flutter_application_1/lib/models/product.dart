class Product {
  final String barcode;
  final String name;
  final String category;
  final String brand;
  final double price;
  final int? expiryDays;
  final String imageUrl;

  const Product({
    required this.barcode,
    required this.name,
    required this.category,
    required this.brand,
    required this.price,
    this.expiryDays,
    this.imageUrl = '',
  });

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      barcode: map['barcode']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      category: map['category']?.toString() ?? '',
      brand: map['brand']?.toString() ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      expiryDays: map['expiryDays'] as int?,
      imageUrl: map['imageUrl']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'barcode': barcode,
      'name': name,
      'category': category,
      'brand': brand,
      'price': price,
      'expiryDays': expiryDays,
      if (imageUrl.isNotEmpty) 'imageUrl': imageUrl,
    };
  }

  Product copyWith({
    String? barcode,
    String? name,
    String? category,
    String? brand,
    double? price,
    int? expiryDays,
    String? imageUrl,
  }) {
    return Product(
      barcode: barcode ?? this.barcode,
      name: name ?? this.name,
      category: category ?? this.category,
      brand: brand ?? this.brand,
      price: price ?? this.price,
      expiryDays: expiryDays ?? this.expiryDays,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Product &&
        other.barcode == barcode &&
        other.name == name &&
        other.category == category &&
        other.brand == brand &&
        other.price == price &&
        other.expiryDays == expiryDays &&
        other.imageUrl == imageUrl;
  }

  @override
  int get hashCode {
    return Object.hash(
      barcode,
      name,
      category,
      brand,
      price,
      expiryDays,
      imageUrl,
    );
  }
}

class UserProfile {
  final String uid;
  final String email;
  final String name;
  final String shopName;
  final DateTime createdAt;

  const UserProfile({
    required this.uid,
    required this.email,
    required this.name,
    required this.shopName,
    required this.createdAt,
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

  factory UserProfile.fromMap(Map<String, dynamic> map, {String? docId}) {
    return UserProfile(
      uid: docId ?? map['uid']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      shopName: map['shopName']?.toString() ?? '',
      createdAt: _parseDate(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'name': name,
      'shopName': shopName,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  UserProfile copyWith({
    String? uid,
    String? email,
    String? name,
    String? shopName,
    DateTime? createdAt,
  }) {
    return UserProfile(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      name: name ?? this.name,
      shopName: shopName ?? this.shopName,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UserProfile &&
        other.uid == uid &&
        other.email == email &&
        other.name == name &&
        other.shopName == shopName &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode {
    return Object.hash(uid, email, name, shopName, createdAt);
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';

/// Destination a phone "scanner gun" scan should be routed to on the laptop
/// console. Stored alongside the barcode so future listeners can decide where
/// a scan belongs without changing the wire format.
abstract final class RemoteScanTarget {
  static const String billing = 'billing';
  static const String inventory = 'inventory';
}

/// A single barcode that a phone pushed to the laptop console.
class RemoteScanEvent {
  const RemoteScanEvent({
    required this.barcode,
    required this.targetMode,
    required this.scanId,
    this.updatedAt,
  });

  final String barcode;
  final String targetMode;
  final String scanId;
  final DateTime? updatedAt;

  /// Parses a `users/{uid}/pos_bridge/latest` document. Returns null for an
  /// empty/malformed payload so listeners can safely ignore it.
  static RemoteScanEvent? fromMap(Map<String, dynamic>? map) {
    if (map == null) return null;

    final barcode = map['barcode']?.toString().trim() ?? '';
    final scanId = map['scanId']?.toString().trim() ?? '';
    if (barcode.isEmpty || scanId.isEmpty) return null;

    final rawMode = map['targetMode']?.toString().trim() ?? '';
    return RemoteScanEvent(
      barcode: barcode,
      targetMode: rawMode.isEmpty ? RemoteScanTarget.billing : rawMode,
      scanId: scanId,
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    try {
      if (value is Timestamp) return value.toDate();
    } catch (_) {
      // Ignore malformed timestamp values.
    }
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}

/// Real-time phone-to-laptop scanner bridge backed by a single Firestore
/// document: `users/{uid}/pos_bridge/latest`.
///
/// The phone calls [pushScan] for every confirmed barcode. The laptop calls
/// [watchScans] and receives only *new* [RemoteScanEvent]s — the initial
/// (cached) snapshot is skipped and duplicate `scanId`s are suppressed so a
/// stale scan can never re-trigger a cart line or an add-item sheet.
class RemoteScanBridge {
  RemoteScanBridge({FirebaseFirestore? firestore}) : _firestore = firestore;

  /// Optional injection for tests. When null we look up the platform instance
  /// lazily so merely constructing the bridge never touches Firebase (which
  /// keeps widget tests that are not Firebase-aware working).
  final FirebaseFirestore? _firestore;

  FirebaseFirestore? _db() {
    if (_firestore != null) return _firestore;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      // Firebase has not been initialized (e.g. a lightweight widget test).
      return null;
    }
  }

  DocumentReference<Map<String, dynamic>>? _latestDoc(String uid) {
    if (uid.isEmpty) return null;
    final db = _db();
    if (db == null) return null;
    return db
        .collection('users')
        .doc(uid)
        .collection('pos_bridge')
        .doc('latest');
  }

  /// Pushes a freshly scanned barcode so every laptop console watching the
  /// same shop sees it instantly.
  Future<void> pushScan({
    required String uid,
    required String barcode,
    required String targetMode,
  }) async {
    final trimmed = barcode.trim();
    if (trimmed.isEmpty) return;

    final doc = _latestDoc(uid);
    if (doc == null) {
      throw StateError('RemoteScanBridge is not connected to Firestore.');
    }

    await doc.set({
      'barcode': trimmed,
      'targetMode': targetMode,
      'scanId': DateTime.now().millisecondsSinceEpoch.toString(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Emits only newly arrived scans for [uid].
  ///
  /// Cached/optimistic snapshots are ignored so a scan that already existed
  /// before subscribing (e.g. left over from the phone's last shift) can never
  /// fire again. The first server-confirmed snapshot represents the state at
  /// subscribe time and is recorded but not emitted; every later snapshot is
  /// emitted only when its `scanId` differs from the last one seen.
  Stream<RemoteScanEvent?> watchScans(String uid) {
    final doc = _latestDoc(uid);
    if (doc == null) return Stream<RemoteScanEvent?>.empty();

    String? lastScanId;
    var primed = false;

    return doc.snapshots(includeMetadataChanges: true).map((snapshot) {
      // Only a server-confirmed document can represent a scan that actually
      // happened. Skip cached/optimistic values entirely.
      if (snapshot.metadata.isFromCache) return null;

      if (!primed) {
        primed = true;
        lastScanId = _scanIdOf(snapshot);
        return null;
      }

      if (!snapshot.exists) return null;
      final event = RemoteScanEvent.fromMap(snapshot.data());
      if (event == null) return null;
      if (event.scanId == lastScanId) return null;

      lastScanId = event.scanId;
      return event;
    });
  }

  String? _scanIdOf(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    if (data == null) return null;
    return data['scanId']?.toString();
  }
}

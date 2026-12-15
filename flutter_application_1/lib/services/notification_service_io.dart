import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/utils/expiry_calculator.dart';

/// Native (mobile/desktop) implementation of the expiry notification service.
///
/// All public methods swallow plugin/platform errors so notification setup can
/// never crash the app.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const int _summaryId = 9001;
  static const String _channelId = 'expiry_alerts';
  static const String _channelName = 'Expiry Alerts';
  static const String _channelDescription =
      'Reminders for products expiring soon or already expired.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _permissionRequested = false;
  bool _permissionGranted = false;

  /// Signature of the last summary we displayed. Used to avoid spamming the
  /// user on every inventory stream tick.
  String? _lastSignature;
  bool _summaryVisible = false;

  /// Initializes the plugin. Safe to call multiple times.
  Future<void> initialize() async {
    if (kIsWeb || _initialized) return;
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      // Permission is requested explicitly later via [requestPermission], so
      // initialization itself stays silent.
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestSoundPermission: false,
        requestBadgePermission: false,
      );
      const settings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
      );
      await _plugin.initialize(settings: settings);
      await _createAndroidChannel();
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  Future<void> _createAndroidChannel() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: _channelDescription,
      importance: Importance.high,
    );
    await android.createNotificationChannel(channel);
  }

  /// Requests notification permission once per app session. Returns whether
  /// notifications are allowed.
  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    if (_permissionRequested) return _permissionGranted;

    _permissionRequested = true;
    await initialize();
    if (!_initialized) return false;

    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        _permissionGranted =
            await android.requestNotificationsPermission() ?? false;
        return _permissionGranted;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        _permissionGranted =
            await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
        return _permissionGranted;
      }

      final macos = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      if (macos != null) {
        _permissionGranted =
            await macos.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
        return _permissionGranted;
      }
    } catch (_) {
      _permissionGranted = false;
    }
    return _permissionGranted;
  }

  /// Shows (or replaces) a single summary notification when any in-stock item
  /// is expiring within 7 days or already expired. Deduplicated by content.
  Future<void> syncExpiryAlerts(List<InventoryItem> items) async {
    if (kIsWeb) return;

    try {
      final alert = _ExpiryAlertSummary.fromItems(items);

      if (alert.total == 0) {
        await _clearSummary();
        return;
      }

      if (alert.signature == _lastSignature) return;

      await initialize();
      if (!_initialized) return;

      if (!_permissionGranted) {
        final granted = await requestPermission();
        if (!granted) {
          // Remember what we already attempted so we don't re-prompt (or
          // re-evaluate) on every tick while permission stays denied.
          _lastSignature = alert.signature;
          return;
        }
      }

      await _plugin.show(
        id: _summaryId,
        title: 'FreshAlert',
        body: alert.body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            onlyAlertOnce: true,
          ),
          iOS: DarwinNotificationDetails(),
          macOS: DarwinNotificationDetails(),
        ),
      );
      _lastSignature = alert.signature;
      _summaryVisible = true;
    } catch (_) {
      // Notifications are best-effort; never surface a failure to the user.
    }
  }

  Future<void> _clearSummary() async {
    _lastSignature = null;
    if (!_summaryVisible || kIsWeb) return;
    try {
      await _plugin.cancel(id: _summaryId);
    } catch (_) {}
    _summaryVisible = false;
  }
}

class _ExpiryAlertSummary {
  const _ExpiryAlertSummary({
    required this.expiringCount,
    required this.expiredCount,
    required this.signature,
  });

  final int expiringCount;
  final int expiredCount;
  final String signature;

  int get total => expiringCount + expiredCount;

  factory _ExpiryAlertSummary.fromItems(List<InventoryItem> items) {
    final expiringIds = <String>[];
    final expiredIds = <String>[];

    for (final item in items) {
      if (item.quantity <= 0) continue;
      switch (ExpiryCalculator.getStatus(item.expiryDate)) {
        case ExpiryStatus.expiringSoon:
          expiringIds.add(item.id.isEmpty ? item.barcode : item.id);
          break;
        case ExpiryStatus.expired:
          expiredIds.add(item.id.isEmpty ? item.barcode : item.id);
          break;
        case ExpiryStatus.safe:
        case ExpiryStatus.noExpiry:
          break;
      }
    }

    expiringIds.sort();
    expiredIds.sort();

    return _ExpiryAlertSummary(
      expiringCount: expiringIds.length,
      expiredCount: expiredIds.length,
      signature: 'e:${expiringIds.join(",")}|x:${expiredIds.join(",")}',
    );
  }

  String get body {
    final parts = <String>[];
    if (expiringCount > 0) {
      parts.add(
        '$expiringCount ${expiringCount == 1 ? "item" : "items"} expiring soon',
      );
    }
    if (expiredCount > 0) {
      parts.add(
        '$expiredCount ${expiredCount == 1 ? "item" : "items"} expired',
      );
    }
    return '${parts.join(" & ")} — check My Shop';
  }
}

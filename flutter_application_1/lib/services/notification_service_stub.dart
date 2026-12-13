import 'package:flutter_application_1/models/inventory_item.dart';

/// Web/no-op implementation of the expiry notification service.
///
/// Local notifications are not supported on web, so every method is a safe
/// no-op. This keeps `dart:io` (pulled in by the notification plugin) out of
/// web builds.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  Future<void> initialize() async {}

  Future<bool> requestPermission() async => false;

  Future<void> syncExpiryAlerts(List<InventoryItem> items) async {}
}

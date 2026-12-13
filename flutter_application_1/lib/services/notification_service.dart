/// Platform-aware entry point for local expiry notifications.
///
/// Native builds use `flutter_local_notifications`; web builds compile against
/// a no-op stub so `dart:io` (transitively imported by the plugin) is never
/// pulled into the web bundle.
export 'notification_service_stub.dart'
    if (dart.library.io) 'notification_service_io.dart';

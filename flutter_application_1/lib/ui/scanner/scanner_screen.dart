/// Unified barcode scanner entry point.
///
/// The public `ScannerScreen(uid:, scanState:, returnBarcodeOnly:)` API is
/// identical on every platform. Conditional imports pick the correct engine at
/// compile time:
///
/// * Web (`dart.library.html`) -> `scanner_web.dart`, a `getUserMedia` `<video>`
///   feed decoded by the browser's native `BarcodeDetector` (no ZXing).
/// * Native (`dart.library.io`) -> `scanner_engine_io.dart`, which uses
///   `camera` + `google_mlkit_barcode_scanning` on Android/iOS and falls back to
///   `mobile_scanner` on macOS/Windows/Linux.
library;

export 'scanner_engine_io.dart' if (dart.library.html) 'scanner_web.dart';

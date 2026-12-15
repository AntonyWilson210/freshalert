import 'dart:typed_data';

/// Non-web placeholder. Native platforms decode picked photos through
/// `MobileScannerController.analyzeImage` instead of this helper.
Future<String?> decodeBarcodeFromImageBytes(Uint8List bytes) async => null;

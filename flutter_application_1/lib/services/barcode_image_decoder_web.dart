import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Decodes a barcode from an uploaded photo on the web using the browser's
/// native Shape Detection `BarcodeDetector` API.
///
/// mobile_scanner 7.x does not support `analyzeImage` on web, so this gives
/// laptop users without an autofocus webcam a reliable fallback. Supported in
/// Chrome/Edge and Safari 17+; returns `null` when the browser cannot decode.
Future<String?> decodeBarcodeFromImageBytes(Uint8List bytes) async {
  try {
    final formats = await _NativeBarcodeDetector.getSupportedFormats().toDart;
    if (formats.toDart.isEmpty) return null;
  } catch (_) {
    return null;
  }

  try {
    final parts = <JSAny>[bytes.toJS].toJS;
    final blob = web.Blob(parts, web.BlobPropertyBag(type: 'image/png'));
    final bitmap = await web.window.createImageBitmap(blob).toDart;

    final detector = _NativeBarcodeDetector();
    final results = await detector.detect(bitmap).toDart;
    for (final result in results.toDart) {
      final value = result.rawValue.trim();
      if (value.isNotEmpty) return value;
    }
  } catch (_) {
    return null;
  }

  return null;
}

@JS('BarcodeDetector')
extension type _NativeBarcodeDetector._(JSObject _) implements JSObject {
  external factory _NativeBarcodeDetector();

  external static JSPromise<JSArray<JSString>> getSupportedFormats();

  external JSPromise<JSArray<_DetectedBarcode>> detect(
    web.ImageBitmapSource image,
  );
}

@JS()
extension type _DetectedBarcode._(JSObject _) implements JSObject {
  external String get rawValue;
}

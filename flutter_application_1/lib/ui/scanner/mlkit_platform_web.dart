// Web stub of the small subset of the ML Kit barcode API used by
// scanner_screen.dart. The camera image stream is mobile-only (kIsWeb guards
// it), so this stub is never actually executed on web; it only needs to satisfy
// the analyzer / dart2js so Chrome builds keep compiling.
import 'dart:typed_data';
import 'dart:ui' show Size;

enum InputImageFormat { nv21, bgra8888 }

enum InputImageRotation {
  rotation0deg,
  rotation90deg,
  rotation180deg,
  rotation270deg,
}

extension InputImageRotationValue on InputImageRotation {
  int get rawValue {
    switch (this) {
      case InputImageRotation.rotation0deg:
        return 0;
      case InputImageRotation.rotation90deg:
        return 90;
      case InputImageRotation.rotation180deg:
        return 180;
      case InputImageRotation.rotation270deg:
        return 270;
    }
  }

  static InputImageRotation? fromRawValue(int rawValue) {
    for (final rotation in InputImageRotation.values) {
      if (rotation.rawValue == rawValue) return rotation;
    }
    return null;
  }
}

class InputImageMetadata {
  final Size size;
  final InputImageRotation rotation;
  final InputImageFormat format;
  final int bytesPerRow;

  InputImageMetadata({
    required this.size,
    required this.rotation,
    required this.format,
    required this.bytesPerRow,
  });
}

class InputImage {
  const InputImage._();

  static InputImage fromBytes({
    required Uint8List bytes,
    required InputImageMetadata metadata,
  }) {
    return const InputImage._();
  }
}

enum BarcodeFormat { all }

class Barcode {
  final String? rawValue;

  const Barcode(this.rawValue);
}

class BarcodeScanner {
  BarcodeScanner({List<BarcodeFormat> formats = const [BarcodeFormat.all]});

  Future<List<Barcode>> processImage(InputImage inputImage) async {
    return const <Barcode>[];
  }

  Future<void> close() async {}
}

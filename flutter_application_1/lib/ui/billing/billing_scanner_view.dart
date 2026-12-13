import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../scanner/mlkit_platform_web.dart'
    if (dart.library.io) '../scanner/mlkit_platform_io.dart';

class BillingScannerView extends StatefulWidget {
  final ValueChanged<String> onBarcode;

  const BillingScannerView({super.key, required this.onBarcode});

  @override
  State<BillingScannerView> createState() => _BillingScannerViewState();
}

class _BillingScannerViewState extends State<BillingScannerView> {
  final BarcodeScanner _barcodeScanner = BarcodeScanner(
    formats: [BarcodeFormat.all],
  );
  final TextEditingController _webBarcodeController = TextEditingController();

  CameraController? _cameraController;
  bool _isInitializing = true;
  bool _isProcessingFrame = false;
  bool _isPaused = false;
  bool _isTorchOn = false;
  String? _errorMessage;

  String? _lastBarcode;
  DateTime? _lastBarcodeAt;

  // Same 1.5s per-barcode cooldown for every scan so one physical scan adds a
  // single unit without freezing the stream, while a different barcode (or the
  // same one after the cooldown) still registers immediately.
  static const Duration _barcodeCooldown = Duration(milliseconds: 1500);

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      // camera.startImageStream is mobile-only; show the web fallback instead.
      _isInitializing = false;
    } else {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera({
    CameraLensDirection lensDirection = CameraLensDirection.back,
  }) async {
    if (kIsWeb) return;

    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('no_cameras', 'No cameras were found.');
      }

      final description = cameras.firstWhere(
        (camera) => camera.lensDirection == lensDirection,
        orElse: () => cameras.first,
      );

      controller = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      final previous = _cameraController;
      final newController = controller;
      controller = null;
      _cameraController = newController;

      if (previous != null && !identical(previous, newController)) {
        try {
          await previous.stopImageStream();
        } catch (_) {
          // The previous controller may not have been streaming.
        }
        await previous.dispose();
      }

      setState(() {
        _isInitializing = false;
        _isPaused = false;
        _isTorchOn = false;
        _errorMessage = null;
      });

      await newController.startImageStream(_processCameraImage);
    } catch (error, stackTrace) {
      debugPrint('BILLING SCANNER: init failed: $error\n$stackTrace');
      await controller?.dispose();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Unable to start the camera.\n$error';
      });
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (kIsWeb || _isProcessingFrame || _isPaused) return;

    final controller = _cameraController;
    if (controller == null || image.planes.isEmpty) return;

    _isProcessingFrame = true;
    try {
      final plane = image.planes.first;
      final inputImage = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: InputImageRotationValue.fromRawValue(
                controller.description.sensorOrientation,
              ) ??
              InputImageRotation.rotation90deg,
          format: InputImageFormat.nv21,
          bytesPerRow: plane.bytesPerRow,
        ),
      );

      final barcodes = await _barcodeScanner.processImage(inputImage);
      if (barcodes.isEmpty) return;

      final code = barcodes.first.rawValue?.trim();
      if (code == null || code.isEmpty) return;

      final now = DateTime.now();
      if (_lastBarcode == code &&
          _lastBarcodeAt != null &&
          now.difference(_lastBarcodeAt!) < _barcodeCooldown) {
        return;
      }
      _lastBarcode = code;
      _lastBarcodeAt = now;

      await HapticFeedback.mediumImpact();
      widget.onBarcode(code);
    } catch (error, stackTrace) {
      debugPrint('BILLING SCANNER: processing failed: $error\n$stackTrace');
    } finally {
      _isProcessingFrame = false;
    }
  }

  Future<void> _toggleTorch() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    try {
      final enableTorch = !_isTorchOn;
      await controller.setFlashMode(
        enableTorch ? FlashMode.torch : FlashMode.off,
      );
      if (!mounted) return;
      setState(() => _isTorchOn = enableTorch);
    } catch (error) {
      debugPrint('BILLING SCANNER: failed to toggle torch: $error');
    }
  }

  Future<void> _togglePause() async {
    if (_isPaused) {
      final controller = _cameraController;
      if (controller == null) return;
      setState(() => _isPaused = false);
      try {
        await controller.resumePreview();
        await controller.startImageStream(_processCameraImage);
      } catch (error) {
        debugPrint('BILLING SCANNER: resume failed: $error');
      }
    } else {
      final controller = _cameraController;
      setState(() => _isPaused = true);
      if (controller == null) return;
      try {
        await controller.stopImageStream();
        await controller.pausePreview();
      } catch (error) {
        debugPrint('BILLING SCANNER: pause failed: $error');
      }
    }
  }

  Future<void> _retry() async {
    await _disposeCamera();
    if (!mounted) return;
    await _initializeCamera();
  }

  Future<void> _disposeCamera() async {
    final controller = _cameraController;
    _cameraController = null;
    if (controller == null) return;
    try {
      await controller.stopImageStream();
    } catch (_) {
      // Not streaming.
    }
    await controller.dispose();
  }

  @override
  void dispose() {
    _disposeCamera();
    _barcodeScanner.close();
    _webBarcodeController.dispose();
    super.dispose();
  }

  void _submitWebBarcode() {
    final value = _webBarcodeController.text.trim();
    if (value.isEmpty) return;
    _webBarcodeController.clear();
    widget.onBarcode(value);
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return _buildWebFallback();
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(color: Colors.black, child: _buildCameraBody()),
      ),
    );
  }

  Widget _buildCameraBody() {
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off, color: Colors.white70),
              const SizedBox(height: 6),
              Text(
                _errorMessage!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _retry,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // CameraPreview already renders upright in portrait (it applies the
        // device's native rotation). FittedBox cover fills the viewfinder
        // without any manual RotatedBox/orientation hacks.
        Positioned.fill(child: _buildPreview(controller)),
        Center(
          child: Container(
            width: 220,
            height: 110,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.greenAccent, width: 2.5),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.qr_code_scanner, color: Colors.white, size: 14),
                SizedBox(width: 4),
                Text(
                  'Scan to bill',
                  style: TextStyle(color: Colors.white, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 8,
          top: 8,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton.filledTonal(
                tooltip: _isTorchOn ? 'Turn torch off' : 'Turn torch on',
                onPressed: _isInitializing ? null : _toggleTorch,
                icon: Icon(_isTorchOn ? Icons.flash_on : Icons.flash_off),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: _isPaused ? 'Resume scanner' : 'Pause scanner',
                onPressed: _togglePause,
                icon: Icon(_isPaused ? Icons.play_arrow : Icons.pause),
              ),
            ],
          ),
        ),
        if (_isPaused)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.65),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.pause_circle, color: Colors.white, size: 36),
                    const SizedBox(height: 6),
                    const Text(
                      'Scanner paused',
                      style: TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton(
                      onPressed: _togglePause,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                      ),
                      child: const Text('Resume'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPreview(CameraController controller) {
    final previewSize = controller.value.previewSize;
    final width = previewSize?.height ?? 720.0;
    final height = previewSize?.width ?? 1280.0;

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: width,
          height: height,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildWebFallback() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.blue.shade100),
      ),
      child: Row(
        children: [
          Icon(Icons.qr_code, color: Colors.blue.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _webBarcodeController,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submitWebBarcode(),
              decoration: const InputDecoration(
                labelText: 'Type barcode to bill',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _submitWebBarcode,
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}

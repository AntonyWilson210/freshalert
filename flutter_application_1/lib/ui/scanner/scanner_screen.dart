import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/add_item_sheet.dart';

// On mobile this resolves to the real ML Kit barcode API; on web it resolves to
// a tiny stub so `flutter build web` keeps compiling (image streaming is
// mobile-only and the web UI never touches these classes).
import 'mlkit_platform_web.dart' if (dart.library.io) 'mlkit_platform_io.dart';

class ScannerScreen extends StatefulWidget {
  final String uid;
  final ScanState scanState;

  /// When true the screen acts as a pure barcode picker for billing: the first
  /// valid code is returned via `Navigator.pop<String>(code)` instead of opening
  /// the add-item sheet, and the manual-entry action is replaced by a cancel.
  final bool returnBarcodeOnly;

  const ScannerScreen({
    super.key,
    required this.uid,
    required this.scanState,
    this.returnBarcodeOnly = false,
  });

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final BarcodeScanner _barcodeScanner =
      BarcodeScanner(formats: [BarcodeFormat.all]);
  final TextEditingController _webBarcodeController = TextEditingController();

  CameraController? _cameraController;
  bool _isInitializing = true;
  bool _isProcessingFrame = false;
  bool _isSheetOpen = false;
  bool _isTorchOn = false;
  String? _errorMessage;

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
        throw CameraException('no_cameras', 'No cameras were found on this device.');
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
      controller = null; // Ownership transferred to the state field.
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
        _isTorchOn = false;
        _errorMessage = null;
      });

      await newController.startImageStream(_processCameraImage);
    } catch (error, stackTrace) {
      debugPrint('SCANNER: camera initialization failed: $error\n$stackTrace');
      await controller?.dispose();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Unable to start the camera.\n$error';
      });
    }
  }

  Future<void> _releaseCamera() async {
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

  Future<void> _switchCamera() async {
    if (kIsWeb || _isInitializing) return;

    setState(() => _isInitializing = true);

    final currentLens = _cameraController?.description.lensDirection;
    final desiredLens = currentLens == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;

    await _releaseCamera();
    if (!mounted) return;

    await _initializeCamera(lensDirection: desiredLens);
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
      debugPrint('SCANNER: failed to toggle torch: $error');
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (kIsWeb || _isProcessingFrame || _isSheetOpen) return;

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
      if (code == null || code.isEmpty || _isSheetOpen) return;

      debugPrint('SCANNER: detected barcode=$code');

      if (widget.returnBarcodeOnly) {
        // Guard so this fires exactly once even if another frame is in flight.
        _isSheetOpen = true;
        await HapticFeedback.mediumImpact();
        await _cameraController?.stopImageStream();
        if (mounted) {
          Navigator.of(context).pop<String>(code);
        }
        return;
      }

      await _openAddItemSheet(initialBarcode: code, pauseCamera: true);
    } catch (error, stackTrace) {
      debugPrint('SCANNER: barcode processing failed: $error\n$stackTrace');
    } finally {
      _isProcessingFrame = false;
    }
  }

  /// Pauses the camera hardware, opens the add-item sheet, and resumes the
  /// preview + image stream once the sheet is dismissed. Used by both barcode
  /// detection and manual entry so there is a single pause/resume path.
  Future<void> _openAddItemSheet({
    required String initialBarcode,
    bool pauseCamera = false,
  }) async {
    if (_isSheetOpen || !mounted) return;

    setState(() => _isSheetOpen = true);

    final controller = _cameraController;
    if (pauseCamera && !kIsWeb && controller != null) {
      try {
        await controller.stopImageStream();
        await controller.pausePreview();
      } catch (error) {
        debugPrint('SCANNER: failed to pause camera: $error');
      }
    }

    if (!mounted) return;

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddItemSheet(
        uid: widget.uid,
        initialBarcode: initialBarcode,
        scanState: widget.scanState,
      ),
    ).whenComplete(() async {
      widget.scanState.resetScanLock();
      _isProcessingFrame = false;

      if (!mounted) return;
      setState(() => _isSheetOpen = false);

      final currentController = _cameraController;
      if (pauseCamera && !kIsWeb && currentController != null) {
        try {
          await currentController.resumePreview();
          await currentController.startImageStream(_processCameraImage);
        } catch (error) {
          debugPrint('SCANNER: failed to resume camera: $error');
        }
      }
    });
  }

  Future<void> _openManualEntry() {
    return _openAddItemSheet(initialBarcode: '', pauseCamera: true);
  }

  Future<void> _openWebManualEntry() async {
    final code = _webBarcodeController.text.trim();
    if (widget.returnBarcodeOnly) {
      if (code.isEmpty) return;
      await HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop<String>(code);
      return;
    }
    return _openAddItemSheet(initialBarcode: code);
  }

  @override
  void dispose() {
    final controller = _cameraController;
    if (controller != null) {
      controller.stopImageStream().catchError((_) {});
      controller.dispose();
    }
    _barcodeScanner.close();
    _webBarcodeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan Product Barcode'),
        actions: [
          if (!kIsWeb) ...[
            IconButton(
              icon: Icon(_isTorchOn ? Icons.flash_on : Icons.flash_off),
              tooltip: 'Toggle Torch',
              onPressed: _cameraController == null ? null : _toggleTorch,
            ),
            IconButton(
              icon: const Icon(Icons.cameraswitch),
              tooltip: 'Switch Camera',
              onPressed: (_cameraController == null || _isInitializing)
                  ? null
                  : _switchCamera,
            ),
          ],
        ],
      ),
      body: kIsWeb ? _buildWebBody() : _buildCameraBody(),
    );
  }

  Widget _buildCameraBody() {
    if (_errorMessage != null) {
      return _buildErrorBody();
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
        Positioned.fill(child: _buildPreview(controller)),
        // Scan target overlay.
        Center(
          child: Container(
            width: 280,
            height: 180,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.blueAccent, width: 3),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        // Instructions.
        Positioned(
          top: 24,
          left: 24,
          right: 24,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Align barcode within the frame to scan',
              style: TextStyle(color: Colors.white, fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        // Manual entry fallback (or cancel back to the bill in scan-to-bill mode).
        Positioned(
          bottom: 32,
          left: 24,
          right: 24,
          child: widget.returnBarcodeOnly
              ? ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pop<String>(),
                  icon: const Icon(Icons.close),
                  label: const Text('Cancel / Back to Bill'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    elevation: 4,
                  ),
                )
              : ElevatedButton.icon(
                  onPressed: _openManualEntry,
                  icon: const Icon(Icons.edit_note),
                  label: const Text('Manual Entry (No Barcode)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    elevation: 4,
                  ),
                ),
        ),
        // Hide the stopped camera texture while the sheet is open.
        if (_isSheetOpen)
          const Positioned.fill(child: ColoredBox(color: Colors.black)),
      ],
    );
  }

  Widget _buildPreview(CameraController controller) {
    final previewSize = controller.value.previewSize;
    // CameraPreview already renders upright in portrait (CameraPreview applies
    // Android's native rotation). FittedBox cover fills the screen without any
    // manual RotatedBox/orientation hacks.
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

  Widget _buildWebBody() {
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.qr_code_scanner,
                size: 72,
                color: Colors.blueAccent,
              ),
              const SizedBox(height: 16),
              const Text(
                'Camera scanning is available on mobile',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Type the barcode below or add the item manually.',
                style: TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _webBarcodeController,
                style: const TextStyle(color: Colors.white),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _openWebManualEntry(),
                decoration: const InputDecoration(
                  labelText: 'Barcode / SKU',
                  labelStyle: TextStyle(color: Colors.white70),
                  prefixIcon: Icon(Icons.qr_code, color: Colors.white70),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white38),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.blueAccent),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _openWebManualEntry,
                icon: Icon(widget.returnBarcodeOnly
                    ? Icons.check
                    : Icons.edit_note),
                label: Text(widget.returnBarcodeOnly
                    ? 'Use This Barcode'
                    : 'Manual Entry (No Barcode)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBody() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off, color: Colors.white70, size: 56),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Unknown camera error.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _initializeCamera(),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
            const SizedBox(height: 8),
            if (widget.returnBarcodeOnly)
              TextButton.icon(
                onPressed: () => Navigator.of(context).pop<String>(),
                icon: const Icon(Icons.close),
                label: const Text('Cancel / Back to Bill'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
              )
            else
              TextButton.icon(
                onPressed: _openManualEntry,
                icon: const Icon(Icons.edit_note),
                label: const Text('Manual Entry (No Barcode)'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
              ),
          ],
        ),
      ),
    );
  }
}

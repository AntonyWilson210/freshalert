import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';

import 'package:flutter_application_1/services/remote_scan_bridge.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/add_item_sheet.dart';
import 'package:flutter_application_1/ui/scanner/scanner_shared.dart';
import 'package:flutter_application_1/utils/barcode_validator.dart';

class ScannerScreen extends StatelessWidget {
  final String uid;
  final ScanState scanState;
  final bool returnBarcodeOnly;
  final bool remoteGunMode;
  final String targetMode;

  const ScannerScreen({
    super.key,
    required this.uid,
    required this.scanState,
    this.returnBarcodeOnly = false,
    this.remoteGunMode = false,
    this.targetMode = RemoteScanTarget.billing,
  });

  @override
  Widget build(BuildContext context) {
    return CameraMlKitScanner(
      uid: uid,
      scanState: scanState,
      returnBarcodeOnly: returnBarcodeOnly,
      remoteGunMode: remoteGunMode,
      targetMode: targetMode,
    );
  }
}

/// Engine A — Android & iOS using `camera` + `google_mlkit_barcode_scanning`.
///
/// Frames stream directly from the native camera through ML Kit with the exact
/// sensor rotation, so there is no portrait/rotation hack and no memory leak.
class CameraMlKitScanner extends StatefulWidget {
  final String uid;
  final ScanState scanState;
  final bool returnBarcodeOnly;
  final bool remoteGunMode;
  final String targetMode;

  const CameraMlKitScanner({
    super.key,
    required this.uid,
    required this.scanState,
    this.returnBarcodeOnly = false,
    this.remoteGunMode = false,
    this.targetMode = RemoteScanTarget.billing,
  });

  @override
  State<CameraMlKitScanner> createState() => _CameraMlKitScannerState();
}

class _CameraMlKitScannerState extends State<CameraMlKitScanner>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final BarcodeScanner _barcodeScanner = BarcodeScanner(
    formats: const [BarcodeFormat.all],
  );
  final TextEditingController _manualController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  late final AnimationController _laserController;

  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;

  bool _initializing = true;
  bool _streaming = false;
  bool _isProcessingFrame = false;
  bool _isHandlingDetection = false;
  bool _isPopping = false;
  bool _sheetOpen = false;
  bool _scanningImage = false;
  bool _torchOn = false;

  final RemoteScanBridge _remoteBridge = RemoteScanBridge();

  /// Wireless POS gun: suppress the same barcode for 900 ms so a single
  /// physical item is not pushed dozens of times while the camera keeps
  /// streaming frames. Different barcodes fire immediately.
  static const Duration _remoteDebounce = Duration(milliseconds: 900);
  String? _lastRemoteCode;
  DateTime? _lastRemoteAt;

  String? _detectedCode;
  String? _initError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _initialize();
  }

  @override
  void dispose() {
    // Guard against in-flight async work touching this State after it is gone.
    // Never call setState / context.read / context.watch here.
    _isPopping = true;
    WidgetsBinding.instance.removeObserver(this);
    _laserController.dispose();
    _manualController.dispose();
    _disposeCamera();
    unawaited(_barcodeScanner.close().catchError((_) {}));
    super.dispose();
  }

  /// Pop this route exactly once, after stopping the image stream.
  Future<void> _popOnce({String? result}) async {
    if (_isPopping || !mounted) return;
    _isPopping = true;

    await _stopStream();

    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop<String>(result);
      return;
    }

    // Nothing to pop (e.g. this was the root route); allow reuse.
    _isPopping = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopStream();
    } else if (state == AppLifecycleState.resumed) {
      if (_controller == null || !(_controller?.value.isInitialized ?? false)) {
        _initialize();
      } else {
        _startStream();
      }
    }
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    setState(() {
      _initializing = true;
      _initError = null;
    });

    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        throw CameraException('noCamera', 'No camera is available.');
      }
      if (_cameraIndex >= _cameras.length) _cameraIndex = 0;
      await _startCameraAt(_cameraIndex);
    } catch (error) {
      debugPrint('SCANNER: camera initialization failed: $error');
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _initError = error is CameraException
            ? (error.description ?? error.code)
            : error.toString();
      });
    }
  }

  Future<void> _startCameraAt(int index) async {
    await _stopStream();

    final previous = _controller;
    _controller = null;
    try {
      await previous?.dispose();
    } catch (_) {
      // Ignore disposal races.
    }

    final description = _cameras[index];
    final controller = CameraController(
      description,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );

    await controller.initialize();
    if (!mounted) {
      await controller.dispose();
      return;
    }

    // Continuous autofocus + auto exposure keep moving or slightly soft
    // barcodes sharp so the very first frame usually decodes.
    try {
      await controller.setFocusMode(FocusMode.auto);
    } catch (error) {
      debugPrint('SCANNER: auto focus unavailable: $error');
    }
    try {
      await controller.setExposureMode(ExposureMode.auto);
    } catch (error) {
      debugPrint('SCANNER: auto exposure unavailable: $error');
    }

    setState(() {
      _controller = controller;
      _cameraIndex = index;
      _initializing = false;
      _initError = null;
      _torchOn = false;
    });

    await _startStream();
  }

  Future<void> _startStream() async {
    final controller = _controller;
    if (_isPopping ||
        controller == null ||
        !controller.value.isInitialized ||
        _streaming ||
        _sheetOpen) {
      return;
    }

    try {
      await controller.startImageStream(_processCameraImage);
      _streaming = true;
    } catch (error) {
      debugPrint('SCANNER: failed to start image stream: $error');
    }
  }

  Future<void> _stopStream() async {
    final controller = _controller;
    _streaming = false;
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (error) {
      debugPrint('SCANNER: failed to stop image stream: $error');
    }
  }

  Future<void> _disposeCamera() async {
    final controller = _controller;
    _controller = null;
    _streaming = false;
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      await controller.dispose();
    } catch (_) {
      // Ignore shutdown races.
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (!mounted ||
        _isPopping ||
        _isProcessingFrame ||
        _isHandlingDetection ||
        _sheetOpen ||
        image.planes.isEmpty) {
      return;
    }

    final controller = _controller;
    if (controller == null) return;

    _isProcessingFrame = true;
    try {
      final plane = image.planes.first;
      final rawFormat = image.format.raw;
      final format =
          (rawFormat is int
              ? InputImageFormatValue.fromRawValue(rawFormat)
              : null) ??
          (Platform.isAndroid
              ? InputImageFormat.nv21
              : InputImageFormat.bgra8888);
      final rotation =
          InputImageRotationValue.fromRawValue(
            controller.description.sensorOrientation,
          ) ??
          InputImageRotation.rotation0deg;

      final inputImage = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: plane.bytesPerRow,
        ),
      );

      final barcodes = await _barcodeScanner.processImage(inputImage);
      if (!mounted || _isHandlingDetection || _sheetOpen) return;

      for (final barcode in barcodes) {
        final code = barcode.rawValue?.trim();
        if (code != null && code.isNotEmpty) {
          await _handleCode(code, format: barcode.format.name);
          return;
        }
      }
    } catch (error) {
      debugPrint('SCANNER: ML Kit frame decode failed: $error');
    } finally {
      _isProcessingFrame = false;
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  Future<void> _handleCode(String code, {String? format}) async {
    if (_isPopping || _isHandlingDetection || _sheetOpen || !mounted) return;

    // Wireless POS gun mode never opens a modal sheet: the barcode is validated
    // and forwarded to the laptop console, then the camera keeps streaming.
    if (widget.remoteGunMode) {
      await _handleRemoteScan(code, format: format);
      return;
    }

    setState(() {
      _isHandlingDetection = true;
      _detectedCode = code;
    });
    await HapticFeedback.mediumImpact();

    // Stop the stream immediately so the same frame never double-fires.
    await _stopStream();
    _isProcessingFrame = false;

    // The `finally` below runs for every exit path — save, cancel, tap outside
    // the sheet, or the return-barcode-only pop — so the scanner is always
    // ready for the next item.
    try {
      if (widget.returnBarcodeOnly) {
        await _popOnce(result: code);
        return;
      }

      await _openAddItemSheet(code);
    } finally {
      widget.scanState.resetScanLock();
      _isProcessingFrame = false;
      _isHandlingDetection = false;
      _sheetOpen = false;

      if (mounted && !_isPopping && !_streaming) {
        await _startStream();
      }
    }
  }

  /// Validates a detected barcode and pushes it to the laptop over Firestore.
  ///
  /// The stream is intentionally left running: the next item can be scanned
  /// 900 ms after the previous one with no sheet, no camera restart and no
  /// visible interruption other than the confirmation toast.
  Future<void> _handleRemoteScan(String code, {String? format}) async {
    if (_isPopping || !mounted) return;

    final validated = BarcodeValidator.validate(code, format: format);
    if (validated == null) return;

    final now = DateTime.now();
    final lastAt = _lastRemoteAt;
    if (_lastRemoteCode == validated &&
        lastAt != null &&
        now.difference(lastAt) < _remoteDebounce) {
      return;
    }
    _lastRemoteCode = validated;
    _lastRemoteAt = now;

    if (mounted) setState(() => _detectedCode = validated);
    await HapticFeedback.mediumImpact();
    _showMessage('Sent to POS: $validated');

    try {
      await _remoteBridge.pushScan(
        uid: widget.uid,
        barcode: validated,
        targetMode: widget.targetMode,
      );
    } catch (error) {
      debugPrint('SCANNER: failed to push remote scan: $error');
      if (mounted) _showMessage('Could not reach POS: $validated');
    }
  }

  Future<void> _openAddItemSheet(String initialBarcode) async {
    if (_sheetOpen || !mounted) return;

    setState(() => _sheetOpen = true);
    await _stopStream();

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
      // Always clear every guard, then restart the stream so staff can scan
      // item after item without reopening the scanner.
      widget.scanState.resetScanLock();
      _isProcessingFrame = false;
      _isHandlingDetection = false;
      _sheetOpen = false;

      if (!mounted) return;
      setState(() => _detectedCode = null);
      await _startStream();
    });
  }

  Future<void> _toggleTorch() async {
    final controller = _controller;
    if (controller == null) return;

    final next = !_torchOn;
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
    } catch (error) {
      debugPrint('SCANNER: torch unavailable: $error');
      _showMessage('Torch is not available on this camera.');
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) {
      _showMessage('No other camera is available.');
      return;
    }

    final next = (_cameraIndex + 1) % _cameras.length;
    setState(() {
      _initializing = true;
      _detectedCode = null;
      _initError = null;
    });

    try {
      await _startCameraAt(next);
    } catch (error) {
      debugPrint('SCANNER: switch camera failed: $error');
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _initError = error.toString();
      });
    }
  }

  Future<void> _scanFromImage() async {
    if (_isHandlingDetection || _sheetOpen || _scanningImage || !mounted) {
      return;
    }

    setState(() => _scanningImage = true);
    await _stopStream();

    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2200,
      );
      if (image == null || !mounted) return;

      final barcodes = await _barcodeScanner.processImage(
        InputImage.fromFilePath(image.path),
      );
      String? code;
      String? format;
      for (final barcode in barcodes) {
        final value = barcode.rawValue?.trim();
        if (value != null && value.isNotEmpty) {
          code = value;
          format = barcode.format.name;
          break;
        }
      }

      if (code == null) {
        _showMessage('No barcode found. Try a sharper, closer photo.');
        return;
      }

      if (mounted) setState(() => _detectedCode = code);
      await _handleCode(code, format: format);
    } catch (error) {
      debugPrint('SCANNER: image scan failed: $error');
      _showMessage('Could not read that image. Try a different photo.');
    } finally {
      if (mounted) setState(() => _scanningImage = false);
      if (mounted && !_sheetOpen && !_isHandlingDetection) {
        await _startStream();
      }
    }
  }

  Future<void> _submitManualEntry({bool allowEmpty = false}) async {
    final code = _manualController.text.trim();
    if (code.isEmpty && !allowEmpty) return;

    FocusScope.of(context).unfocus();
    await HapticFeedback.mediumImpact();

    if (widget.returnBarcodeOnly) {
      if (code.isEmpty) return;
      await _popOnce(result: code);
      return;
    }

    await _openAddItemSheet(code);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final cameraReady =
        controller != null &&
        controller.value.isInitialized &&
        _initError == null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final frame = scannerFrameFor(constraints.biggest);
          return Stack(
            fit: StackFit.expand,
            children: [
              _buildBackground(controller),

              if (cameraReady) ...[
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: ScannerOverlayPainter(frame: frame),
                    ),
                  ),
                ),
                ScannerLaser(frame: frame, animation: _laserController),
                ScannerStatusPill(frame: frame, detectedCode: _detectedCode),
              ],

              ScannerTopBar(
                onBack: () => _popOnce(),
                showControls: cameraReady,
                torchOn: _torchOn,
                torchAvailable: cameraReady,
                onToggleTorch: _toggleTorch,
                onSwitchCamera: _switchCamera,
              ),

              ScannerManualPanel(
                controller: _manualController,
                returnBarcodeOnly: widget.returnBarcodeOnly,
                busyImage: _scanningImage,
                autofocus: false,
                imageLabel: 'Scan from Gallery Image',
                onScanImage: _scanFromImage,
                onSubmit: _submitManualEntry,
                onSkip: widget.returnBarcodeOnly
                    ? () => _popOnce()
                    : () => _submitManualEntry(allowEmpty: true),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBackground(CameraController? controller) {
    if (_initError != null) {
      return ScannerCameraErrorView(
        message: _initError!,
        busy: _initializing,
        onRetry: _initialize,
        onScanImage: _scanFromImage,
        imageLabel: 'Scan from Gallery Image',
      );
    }

    if (controller == null ||
        !controller.value.isInitialized ||
        _initializing) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    final previewSize = controller.value.previewSize;
    if (previewSize == null) {
      return CameraPreview(controller);
    }

    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}
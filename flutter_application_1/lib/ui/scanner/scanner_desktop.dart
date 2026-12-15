import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:flutter_application_1/services/barcode_image_decoder.dart';
import 'package:flutter_application_1/services/remote_scan_bridge.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/add_item_sheet.dart';
import 'package:flutter_application_1/ui/scanner/scanner_shared.dart';
import 'package:flutter_application_1/utils/barcode_validator.dart';

/// Public entry point for the web (and desktop-native fallback) engine.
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
    return WebScannerView(
      uid: uid,
      scanState: scanState,
      returnBarcodeOnly: returnBarcodeOnly,
      remoteGunMode: remoteGunMode,
      targetMode: targetMode,
    );
  }
}

/// Engine C — native desktop (macOS/Windows/Linux) via `mobile_scanner`.
///
/// ML Kit only ships Android/iOS binaries, so native desktop uses this engine.
/// It is never compiled into the web build; the web uses the browser
/// `BarcodeDetector` engine in `scanner_web.dart` instead.
class WebScannerView extends StatefulWidget {
  final String uid;
  final ScanState scanState;
  final bool returnBarcodeOnly;
  final bool remoteGunMode;
  final String targetMode;

  const WebScannerView({
    super.key,
    required this.uid,
    required this.scanState,
    this.returnBarcodeOnly = false,
    this.remoteGunMode = false,
    this.targetMode = RemoteScanTarget.billing,
  });

  @override
  State<WebScannerView> createState() => _WebScannerViewState();
}

class _WebScannerViewState extends State<WebScannerView>
    with SingleTickerProviderStateMixin {
  static const Duration _scanCooldown = Duration(milliseconds: 1500);

  late final MobileScannerController _controller;
  late final AnimationController _laserController;
  final TextEditingController _manualController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  bool _isHandlingDetection = false;
  bool _isPopping = false;
  bool _sheetOpen = false;
  bool _starting = false;
  bool _scanningImage = false;

  /// User override for the mirrored preview. `null` means "auto": mirror only
  /// when the web pipeline itself mirrors a front-facing / built-in webcam.
  bool? _mirrorOverride;

  final RemoteScanBridge _remoteBridge = RemoteScanBridge();
  static const Duration _remoteDebounce = Duration(milliseconds: 900);
  String? _lastRemoteCode;
  DateTime? _lastRemoteAt;

  String? _detectedCode;
  String? _lastLoggedCode;
  String? _lastHandledCode;
  DateTime? _lastHandledAt;

  bool get _autofocusManual {
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.macOS &&
        defaultTargetPlatform != TargetPlatform.windows &&
        defaultTargetPlatform != TargetPlatform.linux) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
  }

  /// mobile_scanner applies a CSS `scaleX(-1)` to the web `<video>` element
  /// when the browser reports `facingMode: 'user'` (front camera) or `null`
  /// (macOS/desktop cameras such as the built-in FaceTime webcam). Flipping
  /// the Flutter view cancels that mirror so text and 1D barcodes read
  /// left-to-right.
  bool _autoMirrorFor(CameraFacing direction) {
    return kIsWeb &&
        (direction == CameraFacing.front || direction == CameraFacing.unknown);
  }

  bool _mirrorFor(CameraFacing direction) {
    return _mirrorOverride ?? _autoMirrorFor(direction);
  }

  void _toggleMirror() {
    final direction = _controller.value.cameraDirection;
    final current = _mirrorFor(direction);
    setState(() => _mirrorOverride = !current);
  }

  @override
  void initState() {
    super.initState();

    _controller = MobileScannerController(
      facing: CameraFacing.back,
      autoStart: true,
      cameraResolution: const Size(1920, 1080),
      detectionSpeed: DetectionSpeed.unrestricted,
      formats: const [
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.qrCode,
      ],
      torchEnabled: false,
    );
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    // Guard against any in-flight async work touching this State after it is
    // gone. Do not call setState / context.read / context.watch here.
    _isPopping = true;
    _laserController.dispose();
    _manualController.dispose();
    _controller.dispose();
    super.dispose();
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

  Future<void> _startCamera() async {
    if (_starting || _isPopping) return;
    setState(() {
      _starting = true;
      _detectedCode = null;
    });
    try {
      await _controller.start();
    } catch (error) {
      debugPrint('SCANNER: failed to start camera: $error');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _stopCamera() async {
    try {
      await _controller.stop();
    } catch (_) {
      // The camera may already be stopped.
    }
  }

  /// Pop this route exactly once, after stopping the camera.
  ///
  /// Popping used to race the web `<video>` platform view: the route was
  /// removed while the controller was still delivering frames, which tripped
  /// Flutter's MouseTracker (`mouse_tracker.dart:199`) and the
  /// `_dependents.isEmpty` assertion for inherited widgets. Setting
  /// [_isPopping] first makes `onDetect`/`_startCamera` no-ops immediately,
  /// then the controller is stopped before the single `Navigator.pop`.
  Future<void> _popOnce({String? result}) async {
    if (_isPopping || !mounted) return;
    _isPopping = true;

    await _stopCamera();

    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop<String>(result);
      return;
    }

    // Nothing to pop (e.g. this was the root route); allow reuse.
    _isPopping = false;
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
    } catch (error) {
      debugPrint('SCANNER: torch unavailable: $error');
      _showMessage('Torch is not available on this camera.');
    }
  }

  Future<void> _switchCamera() async {
    // Let the new camera use its own facing-based mirror default.
    if (_mirrorOverride != null) setState(() => _mirrorOverride = null);
    try {
      await _controller.switchCamera();
    } catch (error) {
      debugPrint('SCANNER: switch camera failed: $error');
      _showMessage('No other camera is available.');
    }
  }

  /// Guard against the same code firing dozens of times per second while the
  /// unrestricted web pipeline runs.
  bool _isCoolingDown(String code) {
    final lastAt = _lastHandledAt;
    if (lastAt == null || _lastHandledCode != code) return false;
    return DateTime.now().difference(lastAt) < _scanCooldown;
  }

  void _markHandled(String code) {
    _lastHandledCode = code;
    _lastHandledAt = DateTime.now();
  }

  void _onDetect(BarcodeCapture capture) {
    if (!mounted || _isPopping) return;

    debugPrint(
      'SCANNER onDetect: ${capture.barcodes.map((b) => b.rawValue).toList()}',
    );

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty || raw == _lastLoggedCode) continue;
      _lastLoggedCode = raw;
      debugPrint('SCANNER DETECTED: $raw (${barcode.format})');
    }

    if (_isHandlingDetection || _sheetOpen) return;

    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue?.trim();
      if (code == null || code.isEmpty) continue;

      if (_detectedCode != code) {
        setState(() => _detectedCode = code);
      }
      if (_isCoolingDown(code)) return;
      _markHandled(code);
      _handleCode(code);
      return;
    }
  }

  Future<void> _handleCode(String code) async {
    if (_isHandlingDetection || _sheetOpen || !mounted) return;

    // Wireless POS gun mode: forward to Firestore, keep the camera running.
    if (widget.remoteGunMode) {
      await _handleRemoteScan(code);
      return;
    }

    setState(() => _isHandlingDetection = true);
    await HapticFeedback.mediumImpact();

    if (widget.returnBarcodeOnly) {
      await _popOnce(result: code);
      return;
    }

    await _openAddItemSheet(initialBarcode: code, pauseCamera: true);
  }

  /// Validates and pushes a barcode to the laptop console without interrupting
  /// the camera. Same-code repeats within 900 ms are collapsed into one push.
  Future<void> _handleRemoteScan(String code) async {
    if (_isPopping || !mounted) return;

    final validated = BarcodeValidator.validate(code);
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

  /// Desktop / web fallback: decode a photo when the webcam cannot autofocus
  /// close enough. Web uses the browser BarcodeDetector API, native desktop
  /// uses mobile_scanner's image analyser.
  Future<void> _scanFromImage() async {
    if (_isHandlingDetection || _sheetOpen || _scanningImage || !mounted) {
      return;
    }

    setState(() => _scanningImage = true);
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2200,
      );
      if (image == null || !mounted) return;

      String? code;
      if (kIsWeb) {
        final bytes = await image.readAsBytes();
        code = await decodeBarcodeFromImageBytes(bytes);
      } else {
        final BarcodeCapture? capture = await _controller.analyzeImage(
          image.path,
        );
        for (final barcode in capture?.barcodes ?? const <Barcode>[]) {
          final value = barcode.rawValue?.trim();
          if (value != null && value.isNotEmpty) {
            code = value;
            break;
          }
        }
      }

      if (code == null) {
        _showMessage(
          kIsWeb
              ? 'No barcode found. Try a sharper photo, or use Chrome/Safari 17+.'
              : 'No barcode found. Try a sharper, closer photo.',
        );
        return;
      }

      _markHandled(code);
      if (mounted) setState(() => _detectedCode = code);
      await _handleCode(code);
    } catch (error) {
      debugPrint('SCANNER: image scan failed: $error');
      _showMessage('Could not read that image. Try a different photo.');
    } finally {
      if (mounted) setState(() => _scanningImage = false);
    }
  }

  Future<void> _openAddItemSheet({
    required String initialBarcode,
    required bool pauseCamera,
  }) async {
    if (_sheetOpen || !mounted) return;

    setState(() => _sheetOpen = true);

    if (pauseCamera) {
      await _stopCamera();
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
      if (!mounted) return;

      setState(() {
        _sheetOpen = false;
        _isHandlingDetection = false;
        _detectedCode = null;
      });

      if (pauseCamera) {
        await _startCamera();
      }
    });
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

    await _openAddItemSheet(initialBarcode: code, pauseCamera: true);
  }

  Widget _buildScannerPreview() {
    return MobileScanner(
      controller: _controller,
      fit: BoxFit.cover,
      onDetect: _onDetect,
      onDetectError: (error, stackTrace) {
        debugPrint('SCANNER: detection error: $error');
      },
      placeholderBuilder: (_) => const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      ),
      errorBuilder: (context, error) => ScannerCameraErrorView(
        message:
            error.errorDetails?.message ??
            'Allow camera access for this site and try again.',
        busy: _starting,
        onRetry: _startCamera,
        onScanImage: _scanFromImage,
        imageLabel: 'Scan from Image File',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            child: _buildScannerPreview(),
            builder: (context, state, child) {
              Widget preview = child!;
              // The web preview is an HtmlElementView backed by a browser
              // <video>. Without this barrier, pointer/hover events from the
              // raw video element reach Flutter's MouseTracker during route
              // transitions and trip the `mouse_tracker.dart:199` /
              // `_dependents.isEmpty` assertions. Keep the barrier off while
              // an error is shown so the retry/image buttons stay tappable.
              if (kIsWeb && state.error == null) {
                preview = IgnorePointer(child: preview);
              }
              if (!_mirrorFor(state.cameraDirection)) return preview;
              return Transform.flip(flipX: true, child: preview);
            },
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final frame = scannerFrameFor(constraints.biggest);
              return Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: ScannerOverlayPainter(frame: frame),
                      ),
                    ),
                  ),
                  ScannerLaser(frame: frame, animation: _laserController),
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _controller,
                    builder: (context, state, _) {
                      return ScannerTopBar(
                        onBack: () => _popOnce(),
                        showControls: true,
                        torchOn: state.torchState == TorchState.on,
                        torchAvailable: true,
                        onToggleTorch: _toggleTorch,
                        onSwitchCamera: _switchCamera,
                        showMirrorToggle: true,
                        mirrorOn: _mirrorFor(state.cameraDirection),
                        onToggleMirror: _toggleMirror,
                      );
                    },
                  ),
                  ScannerStatusPill(frame: frame, detectedCode: _detectedCode),
                  ScannerManualPanel(
                    controller: _manualController,
                    returnBarcodeOnly: widget.returnBarcodeOnly,
                    busyImage: _scanningImage,
                    autofocus: _autofocusManual,
                    imageLabel: 'Scan from Image File',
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
        ],
      ),
    );
  }
}

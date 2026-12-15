import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:web/web.dart' as web;

import 'package:flutter_application_1/services/barcode_image_decoder.dart';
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
    return WebScannerView(
      uid: uid,
      scanState: scanState,
      returnBarcodeOnly: returnBarcodeOnly,
      remoteGunMode: remoteGunMode,
      targetMode: targetMode,
    );
  }
}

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
  static const String _viewType = 'freshalert-web-camera';
  static bool _factoryRegistered = false;
  static web.HTMLVideoElement? _activeVideo;

  static const Duration _frameGap = Duration(milliseconds: 30);
  static const Duration _rearmCooldown = Duration(milliseconds: 1200);
  static const Duration _remoteDebounce = Duration(milliseconds: 900);
  static const int _maxCanvasWidth = 1280;

  static const List<String> _nativeFormats = [
    'ean_13',
    'ean_8',
    'upc_a',
    'upc_e',
    'code_128',
    'qr_code',
  ];
  static const List<String> _zxingFormatNames = [
    'EAN_13',
    'EAN_8',
    'UPC_A',
    'UPC_E',
    'CODE_128',
    'QR_CODE',
  ];

  late final web.HTMLVideoElement _videoElement;
  late final AnimationController _laserController;

  final TextEditingController _manualController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();
  final BarcodeConsensus _consensus = BarcodeConsensus();
  final RemoteScanBridge _remoteBridge = RemoteScanBridge();

  JSObject? _nativeDetector;
  JSObject? _zxingReader;
  JSObject? _zxingNamespace;
  JSObject? _zxingFormatEnum;
  web.MediaStream? _stream;

  web.HTMLCanvasElement? _canvas;
  web.CanvasRenderingContext2D? _ctx;

  List<web.MediaDeviceInfo> _devices = const [];
  int _deviceIndex = 0;
  int _framesChecked = 0;
  int _frameCounter = 0;
  int _lastFrameMs = 0;
  int _nativeErrors = 0;

  bool _isDisposed = false;
  bool _loopRunning = false;
  bool _starting = false;
  bool _cameraReady = false;
  bool _torchOn = false;
  bool _isHandlingDetection = false;
  bool _isPopping = false;
  bool _sheetOpen = false;
  bool _scanningImage = false;

  String? _ignoredCode;
  DateTime _ignoreUntil = DateTime.fromMillisecondsSinceEpoch(0);

  String? _detectedCode;
  String? _lastRawCandidate;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();

    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _videoElement = web.HTMLVideoElement()
      ..autoplay = true
      ..muted = true
      ..playsInline = true;
    _videoElement.style
      ..objectFit = 'cover'
      ..width = '100%'
      ..height = '100%';

    _activeVideo = _videoElement;
    if (!_factoryRegistered) {
      _factoryRegistered = true;
      ui_web.platformViewRegistry.registerViewFactory(
        _viewType,
        (int viewId) => _activeVideo ?? web.HTMLVideoElement(),
      );
    }

    _initDecoders();
    unawaited(_startCamera());
    unawaited(_scanLoop());
  }

  // ---------------------------------------------------------------------
  // Decoder setup
  // ---------------------------------------------------------------------

  void _initDecoders() {
    try {
      final ctor = globalContext.getProperty<JSFunction?>(
        'BarcodeDetector'.toJS,
      );
      if (ctor != null) {
        try {
          final options = <String, Object>{'formats': _nativeFormats}.jsify();
          _nativeDetector = ctor.callAsConstructor<JSObject>(options);
        } catch (_) {
          _nativeDetector = ctor.callAsConstructor<JSObject>();
        }
      }
    } catch (_) {
      _nativeDetector = null;
    }

    try {
      final zxing = globalContext.getProperty<JSObject?>('ZXing'.toJS);
      if (zxing != null) {
        _zxingNamespace = zxing;
        _zxingReader = _buildZxingReader(zxing);
      }
    } catch (_) {
      _zxingReader = null;
      _zxingNamespace = null;
    }
  }

  JSObject? _buildZxingReader(JSObject zxing) {
    final readerCtor = zxing.getProperty<JSFunction?>(
      'MultiFormatReader'.toJS,
    );
    final mapCtor = globalContext.getProperty<JSFunction?>('Map'.toJS);
    final hintEnum = zxing.getProperty<JSObject?>('DecodeHintType'.toJS);
    final formatEnum = zxing.getProperty<JSObject?>('BarcodeFormat'.toJS);
    if (readerCtor == null ||
        mapCtor == null ||
        hintEnum == null ||
        formatEnum == null) {
      return null;
    }

    final formats = <JSAny?>[];
    for (final name in _zxingFormatNames) {
      final value = formatEnum.getProperty<JSAny?>(name.toJS);
      if (value != null) formats.add(value);
    }

    final hints = mapCtor.callAsConstructor<JSObject>();
    hints.callMethod<JSAny?>(
      'set'.toJS,
      hintEnum.getProperty<JSAny?>('POSSIBLE_FORMATS'.toJS),
      formats.toJS,
    );
    hints.callMethod<JSAny?>(
      'set'.toJS,
      hintEnum.getProperty<JSAny?>('TRY_HARDER'.toJS),
      true.toJS,
    );

    _zxingFormatEnum = formatEnum;
    final reader = readerCtor.callAsConstructor<JSObject>();
    reader.callMethod<JSAny?>('setHints'.toJS, hints);
    return reader;
  }

  void _resetZxing() {
    try {
      _zxingReader?.callMethod<JSAny?>('reset'.toJS);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------

  @override
  void dispose() {
    _isDisposed = true;
    _isPopping = true;
    _stopCameraSync();
    _resetZxing();
    _zxingReader = null;
    _zxingNamespace = null;
    _nativeDetector = null;
    _zxingFormatEnum = null;
    _ctx = null;
    _canvas?.width = 0;
    _canvas?.height = 0;
    _canvas = null;
    if (identical(_activeVideo, _videoElement)) _activeVideo = null;
    _laserController.dispose();
    _manualController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Camera
  // ---------------------------------------------------------------------

  Future<void> _startCamera() async {
    if (_isPopping || _starting) return;

    final old = _stream;
    if (old != null) {
      _stopTracks(old);
      _stream = null;
    }

    setState(() {
      _starting = true;
      _errorMessage = null;
      _framesChecked = 0;
    });

    try {
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(_constraintsFor(_deviceIndex))
          .toDart;

      if (!mounted || _isPopping) {
        _stopTracks(stream);
        return;
      }

      _stream = stream;
      _videoElement.srcObject = stream;
      try {
        await _videoElement.play().toDart;
      } catch (_) {}

      await _loadDevices();

      if (!mounted || _isPopping) return;

      setState(() {
        _starting = false;
        _cameraReady = true;
        _torchOn = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _cameraReady = false;
        _errorMessage =
            'Allow camera access for this site and try again. ($error)';
      });
    }
  }

  web.MediaStreamConstraints _constraintsFor(int index) {
    final deviceId = index < _devices.length ? _devices[index].deviceId : null;

    final video = <String, Object>{
      if (deviceId != null && deviceId.isNotEmpty)
        'deviceId': <String, String>{'exact': deviceId}
      else
        'facingMode': 'environment',
      'width': <String, int>{'ideal': 1920},
      'height': <String, int>{'ideal': 1080},
    };

    return web.MediaStreamConstraints(video: video.jsify()!, audio: false.toJS);
  }

  Future<void> _loadDevices() async {
    try {
      final list = await web.window.navigator.mediaDevices
          .enumerateDevices()
          .toDart;
      _devices = list.toDart
          .where((device) => device.kind == 'videoinput')
          .toList(growable: false);
    } catch (_) {
      _devices = const [];
    }
  }

  bool _streamIsLive() {
    final stream = _stream;
    if (stream == null) return false;
    final tracks = stream.getVideoTracks().toDart;
    return tracks.isNotEmpty && tracks.every((t) => t.readyState == 'live');
  }

  void _stopCameraSync({bool detach = true}) {
    final stream = _stream;
    _stream = null;
    if (stream != null) {
      _stopTracks(stream);
    }

    if (detach) {
      _videoElement.srcObject = null;
      try {
        _videoElement.pause();
      } catch (_) {}
      _cameraReady = false;
    }

    _torchOn = false;
  }

  void _stopTracks(web.MediaStream stream) {
    final tracks = stream.getTracks().toDart;
    for (final track in tracks) {
      track.stop();
    }
  }

  // ---------------------------------------------------------------------
  // Detection loop
  // ---------------------------------------------------------------------

  Future<void> _scanLoop() async {
    if (_loopRunning) return;
    _loopRunning = true;
    while (!_isDisposed) {
      final watch = Stopwatch()..start();
      try {
        await _processSingleFrame();
      } catch (error) {
        debugPrint('SCANNER: frame failed: $error');
      }
      _lastFrameMs = watch.elapsedMilliseconds;
      await Future<void>.delayed(_frameGap);
    }
    _loopRunning = false;
  }

  Future<void> _processSingleFrame() async {
    if (!_cameraReady ||
        _isHandlingDetection ||
        _sheetOpen ||
        _isPopping ||
        _isDisposed) {
      return;
    }

    final vw = _videoElement.videoWidth;
    final vh = _videoElement.videoHeight;
    if (vw == 0 || vh == 0 || _videoElement.readyState < 2) return;

    final now = DateTime.now();
    _frameCounter++;
    final pass = _frameCounter % 5;

    // Stage 1: Hardware-accelerated native BarcodeDetector directly on <video>.
    String? code = await _tryNativeOnVideo();

    // Stage 2: 5-pass multi-channel & multi-angle canvas decoding.
    if (code == null) {
      final canvas = _drawPass(vw, vh, pass);
      code = await _tryNativeOnCanvas(canvas);
      code ??= _tryZxing(canvas, useGlobalBinarizer: _frameCounter.isOdd);
    }

    _framesChecked++;
    if (_framesChecked % 8 == 0 && mounted && _detectedCode == null) {
      setState(() {});
    }

    if (code == null || _isDisposed) return;
    if (_ignoredCode == code && now.isBefore(_ignoreUntil)) return;

    _consensus.reset();
    if (mounted && !_isPopping) {
      await _handleCode(code);
    }
  }

  /// 5-pass extraction tailored for laptop webcams & colored cans:
  /// - Pass 0: Unfiltered center band (clean boxes/labels)
  /// - Pass 1: Red-channel contrast stretch (separates dark ink on green/blue cans)
  /// - Pass 2: Full-frame view (barcodes held outside the center frame)
  /// - Pass 3: 90°-rotated center crop (vertical barcodes on sideways cans)
  /// - Pass 4: Tight flat-center strip with adaptive contrast (curved cylinders)
  web.HTMLCanvasElement _drawPass(int vw, int vh, int pass) {
    final bool redChannelBoost = pass == 1;
    final bool fullFrame = pass == 2;
    final bool rotate90 = pass == 3;
    final bool flatCenterStrip = pass == 4;

    final double srcW = fullFrame
        ? vw.toDouble()
        : vw * (rotate90 ? 0.65 : (flatCenterStrip ? 0.72 : 0.85));
    final double srcH = fullFrame
        ? vh.toDouble()
        : vh * (rotate90 ? 0.85 : (flatCenterStrip ? 0.28 : 0.55));
    final double srcX = (vw - srcW) / 2;
    final double srcY = (vh - srcH) / 2;

    final int rawOutW =
        srcW > _maxCanvasWidth ? _maxCanvasWidth : srcW.round();
    final int rawOutH = (srcH * rawOutW / srcW).round();

    final int outW = rotate90 ? rawOutH : rawOutW;
    final int outH = rotate90 ? rawOutW : rawOutH;

    final canvas = _canvas ??= web.HTMLCanvasElement();
    if (canvas.width != outW) canvas.width = outW;
    if (canvas.height != outH) canvas.height = outH;

    final ctx = _ctx ??=
        canvas.getContext('2d', {'willReadFrequently': true}.jsify())
            as web.CanvasRenderingContext2D;

    ctx.save();
    try {
      ctx.filter = flatCenterStrip
          ? 'contrast(160%) brightness(115%)'
          : 'none';
      if (rotate90) {
        ctx.translate(outW / 2, outH / 2);
        ctx.rotate(math.pi / 2);
        ctx.drawImage(
          _videoElement,
          srcX,
          srcY,
          srcW,
          srcH,
          -rawOutW / 2,
          -rawOutH / 2,
          rawOutW,
          rawOutH,
        );
      } else {
        ctx.drawImage(_videoElement, srcX, srcY, srcW, srcH, 0, 0, outW, outH);
      }
    } finally {
      ctx.restore();
    }

    if (redChannelBoost) {
      _applyRedChannelStretch(ctx, outW, outH);
    }

    return canvas;
  }

  /// Extracts the Red channel (or max contrast channel) and stretches its
  /// histogram to 0..255 so dark ink printed on green/cyan cans turns crisp
  /// black-on-white instead of muddy grey.
  void _applyRedChannelStretch(
    web.CanvasRenderingContext2D ctx,
    int w,
    int h,
  ) {
    try {
      final imgData = ctx.getImageData(0, 0, w, h);
      final Uint8ClampedList data = imgData.data.toDart;
      int minV = 255;
      int maxV = 0;

      // Sample every 4th pixel to find min/max red luminance fast (< 1 ms).
      for (int i = 0; i < data.length; i += 16) {
        final r = data[i];
        if (r < minV) minV = r;
        if (r > maxV) maxV = r;
      }

      final span = maxV - minV;
      if (span < 18) return;

      final double scale = 255.0 / span;
      for (int i = 0; i < data.length; i += 4) {
        final int v = ((data[i] - minV) * scale).round().clamp(0, 255);
        data[i] = v;
        data[i + 1] = v;
        data[i + 2] = v;
      }
      ctx.putImageData(imgData, 0, 0);
    } catch (_) {}
  }

  Future<String?> _tryNativeOnVideo() async {
    final detector = _nativeDetector;
    if (detector == null) return null;
    try {
      final promise = detector.callMethod<JSPromise<JSArray<JSObject>>>(
        'detect'.toJS,
        _videoElement,
      );
      final results = (await promise.toDart).toDart;
      _nativeErrors = 0;
      for (final item in results) {
        final raw = item.getProperty<JSString?>('rawValue'.toJS)?.toDart;
        final format = item.getProperty<JSString?>('format'.toJS)?.toDart;
        if (raw != null && raw.isNotEmpty) {
          _lastRawCandidate = raw;
        }
        final valid = BarcodeValidator.validate(raw, format: format);
        if (valid != null) return valid;
      }
    } catch (_) {
      _nativeErrors++;
      if (_nativeErrors >= 8) _nativeDetector = null;
    }
    return null;
  }

  Future<String?> _tryNativeOnCanvas(web.HTMLCanvasElement canvas) async {
    final detector = _nativeDetector;
    if (detector == null) return null;
    try {
      final promise = detector.callMethod<JSPromise<JSArray<JSObject>>>(
        'detect'.toJS,
        canvas,
      );
      final results = (await promise.toDart).toDart;
      for (final item in results) {
        final raw = item.getProperty<JSString?>('rawValue'.toJS)?.toDart;
        final format = item.getProperty<JSString?>('format'.toJS)?.toDart;
        if (raw != null && raw.isNotEmpty) {
          _lastRawCandidate = raw;
        }
        final valid = BarcodeValidator.validate(raw, format: format);
        if (valid != null) return valid;
      }
    } catch (_) {}
    return null;
  }

  String? _tryZxing(
    web.HTMLCanvasElement canvas, {
    bool useGlobalBinarizer = false,
  }) {
    final reader = _zxingReader;
    final zxing = _zxingNamespace;
    if (reader == null || zxing == null) return null;
    try {
      final sourceCtor = zxing.getProperty<JSFunction?>(
        'HTMLCanvasElementLuminanceSource'.toJS,
      );
      final binarizerName = useGlobalBinarizer
          ? 'GlobalHistogramBinarizer'
          : 'HybridBinarizer';
      final binarizerCtor =
          zxing.getProperty<JSFunction?>(binarizerName.toJS) ??
          zxing.getProperty<JSFunction?>('HybridBinarizer'.toJS);
      final bitmapCtor = zxing.getProperty<JSFunction?>('BinaryBitmap'.toJS);
      if (sourceCtor == null || binarizerCtor == null || bitmapCtor == null) {
        return null;
      }

      final source = sourceCtor.callAsConstructor<JSObject>(canvas);
      final binarizer = binarizerCtor.callAsConstructor<JSObject>(source);
      final bitmap = bitmapCtor.callAsConstructor<JSObject>(binarizer);

      final result = reader.callMethod<JSObject?>('decode'.toJS, bitmap);
      if (result == null) return null;

      final text = result.callMethod<JSString?>('getText'.toJS)?.toDart;
      final formatId = result.callMethod<JSAny?>('getBarcodeFormat'.toJS);
      final formatName = formatId == null
          ? null
          : _zxingFormatEnum?.getProperty<JSString?>(formatId)?.toDart;

      if (text != null && text.isNotEmpty) {
        _lastRawCandidate = text;
      }
      return BarcodeValidator.validate(text, format: formatName);
    } catch (_) {
      return null;
    } finally {
      _resetZxing();
    }
  }

  // ---------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------

  Future<void> _toggleTorch() async {
    final stream = _stream;
    if (stream == null) return;
    final tracks = stream.getVideoTracks().toDart;
    if (tracks.isEmpty) return;

    final next = !_torchOn;
    try {
      final constraints = web.MediaTrackConstraints(
        advanced: <web.MediaTrackConstraintSet>[
          web.MediaTrackConstraintSet(torch: next.toJS),
        ].toJS,
      );
      await tracks.first.applyConstraints(constraints).toDart;
      if (mounted) setState(() => _torchOn = next);
    } catch (_) {
      _showMessage('Flash is not available on this camera.');
    }
  }

  Future<void> _switchCamera() async {
    if (_devices.length < 2) {
      _showMessage('No other camera is available.');
      return;
    }
    _stopCameraSync();
    _deviceIndex = (_deviceIndex + 1) % _devices.length;
    _consensus.reset();
    if (mounted) setState(() => _detectedCode = null);
    await _startCamera();
  }

  Future<void> _handleCode(String code) async {
    if (_isHandlingDetection || _sheetOpen || _isPopping || !mounted) return;

    if (widget.remoteGunMode) {
      _isHandlingDetection = true;
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _detectedCode = code);
      _showMessage('Sent to POS: $code');
      try {
        await _remoteBridge.pushScan(
          uid: widget.uid,
          barcode: code,
          targetMode: widget.targetMode,
        );
      } catch (_) {
        _showMessage('Could not reach POS: $code');
      } finally {
        _consensus.reset();
        _resetZxing();
        _ignoredCode = code;
        _ignoreUntil = DateTime.now().add(_remoteDebounce);
        _isHandlingDetection = false;
        if (mounted) {
          Future<void>.delayed(_remoteDebounce, () {
            if (mounted && !_isPopping) setState(() => _detectedCode = null);
          });
        }
      }
      return;
    }

    _isHandlingDetection = true;
    unawaited(HapticFeedback.mediumImpact());

    if (widget.returnBarcodeOnly) {
      _popOnce(result: code);
      return;
    }

    setState(() {
      _detectedCode = code;
      _sheetOpen = true;
    });

    try {
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => AddItemSheet(
          uid: widget.uid,
          initialBarcode: code,
          scanState: widget.scanState,
        ),
      );
    } finally {
      widget.scanState.resetScanLock();
      _consensus.reset();
      _resetZxing();
      _ignoredCode = code;
      _ignoreUntil = DateTime.now().add(_rearmCooldown);
      _isHandlingDetection = false;
      _sheetOpen = false;

      if (mounted && !_isPopping) {
        setState(() => _detectedCode = null);
        if (!_streamIsLive()) {
          await _startCamera();
        }
      }
    }
  }

  void _popOnce({String? result}) {
    if (_isPopping || !mounted) return;
    _isPopping = true;
    _stopCameraSync();
    Navigator.of(context).pop<String>(result);
  }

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

      final bytes = await image.readAsBytes();
      final code = await decodeBarcodeFromImageBytes(bytes);
      if (code == null || code.trim().isEmpty) {
        _showMessage('No barcode found. Try a sharper, closer photo.');
        return;
      }

      await _handleCode(code.trim());
    } catch (_) {
      _showMessage('Could not read that image. Try a different photo.');
    } finally {
      if (mounted) setState(() => _scanningImage = false);
    }
  }

  Future<void> _submitManualEntry({bool allowEmpty = false}) async {
    final code = _manualController.text.trim();
    if (code.isEmpty && !allowEmpty) return;

    FocusScope.of(context).unfocus();
    await HapticFeedback.mediumImpact();

    if (widget.returnBarcodeOnly) {
      if (code.isEmpty) return;
      _popOnce(result: code);
      return;
    }

    if (!mounted) return;
    await _handleCode(code);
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

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  Widget _buildCameraLayer() {
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(child: HtmlElementView(viewType: _viewType)),
        if (!_cameraReady && _errorMessage == null)
          const ColoredBox(
            color: Colors.black,
            child: Center(child: CircularProgressIndicator(color: Colors.white)),
          ),
        if (_errorMessage != null)
          ScannerCameraErrorView(
            message: _errorMessage!,
            busy: _starting,
            onRetry: _startCamera,
            onScanImage: _scanFromImage,
            imageLabel: 'Scan from Image File',
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasNative = _nativeDetector != null;
    final hasZxing = _zxingReader != null;
    final engineName = hasNative && hasZxing
        ? 'Native + ZXing'
        : hasNative
            ? 'Native'
            : hasZxing
                ? 'ZXing'
                : 'Camera Active';
    final rawHint = _lastRawCandidate != null ? ' • $_lastRawCandidate' : '';
    final statusLabel = _detectedCode != null
        ? 'Scanned: $_detectedCode'
        : '$engineName • $_framesChecked • ${_lastFrameMs}ms$rawHint';

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final frame = scannerFrameFor(constraints.biggest);
          return Stack(
            fit: StackFit.expand,
            children: [
              _buildCameraLayer(),
              if (_cameraReady) ...[
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: ScannerOverlayPainter(frame: frame),
                    ),
                  ),
                ),
                ScannerLaser(frame: frame, animation: _laserController),
                Positioned(
                  top: frame.bottom + 18,
                  left: 24,
                  right: 24,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _detectedCode != null
                              ? const Color(0xFF059669)
                              : kScannerGlass,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Text(
                          statusLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              ScannerTopBar(
                onBack: () => _popOnce(),
                showControls: _cameraReady,
                torchOn: _torchOn,
                torchAvailable: _cameraReady,
                onToggleTorch: _toggleTorch,
                onSwitchCamera: _switchCamera,
              ),
              ScannerManualPanel(
                controller: _manualController,
                returnBarcodeOnly: widget.returnBarcodeOnly,
                busyImage: _scanningImage,
                autofocus: false,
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
    );
  }
}
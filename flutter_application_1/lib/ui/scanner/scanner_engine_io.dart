import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:flutter_application_1/services/remote_scan_bridge.dart';
import 'package:flutter_application_1/state/scan_state.dart';

import 'scanner_desktop.dart' as desktop;
import 'scanner_mobile.dart';

/// Native router: ML Kit only ships Android/iOS binaries, so macOS/Windows/Linux
/// use the `mobile_scanner` engine in `scanner_desktop.dart` instead. The web
/// build never imports this library, so `mobile_scanner` is never used on web.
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
    if (Platform.isAndroid || Platform.isIOS) {
      return CameraMlKitScanner(
        uid: uid,
        scanState: scanState,
        returnBarcodeOnly: returnBarcodeOnly,
        remoteGunMode: remoteGunMode,
        targetMode: targetMode,
      );
    }

    return desktop.WebScannerView(
      uid: uid,
      scanState: scanState,
      returnBarcodeOnly: returnBarcodeOnly,
      remoteGunMode: remoteGunMode,
      targetMode: targetMode,
    );
  }
}

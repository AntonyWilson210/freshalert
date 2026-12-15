import 'package:flutter/material.dart';

import 'package:flutter_application_1/services/remote_scan_bridge.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/ui/scanner/scanner_screen.dart';

/// "Phone Scanner Gun" — opens the camera in a continuous, hands-free mode.
///
/// Unlike the normal scanner, every confirmed barcode is pushed straight to
/// Firestore (`users/{uid}/pos_bridge/latest`) and the camera stays ready for
/// the next item. No add-item sheet ever blocks the phone camera.
class RemoteGunScreen extends StatelessWidget {
  final String uid;
  final ScanState scanState;
  final String targetMode;

  const RemoteGunScreen({
    super.key,
    required this.uid,
    required this.scanState,
    this.targetMode = RemoteScanTarget.billing,
  });

  @override
  Widget build(BuildContext context) {
    return ScannerScreen(
      uid: uid,
      scanState: scanState,
      remoteGunMode: true,
      targetMode: targetMode,
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_application_1/ui/theme/app_theme.dart';

/// Shared visual language for both scanner engines so Android/iOS (camera +
/// ML Kit) and web/desktop (mobile_scanner) look and behave identically.
const Color kScannerAccent = Color(0xFF14B8A6);
const Color kScannerGlass = Color(0x99111827);

/// The decorative viewfinder frame. This is purely visual — neither engine
/// crops detection to it, which avoids coordinate mismatches on web.
Rect scannerFrameFor(Size size) {
  // Centered 300 x 190 cutout on normal screens, clamped so it still fits on
  // narrow/short viewports.
  final width = math.min(300.0, math.max(size.width - 48, 200.0));
  final height = math.min(190.0, math.max(size.height * 0.3, 150.0));
  return Rect.fromCenter(
    center: Offset(size.width / 2, size.height * 0.4),
    width: width,
    height: height,
  );
}

class ScannerGlassButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  const ScannerGlassButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? kScannerAccent : Colors.black.withValues(alpha: 0.45),
        shape: const CircleBorder(side: BorderSide(color: Colors.white24)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class ScannerTopBar extends StatelessWidget {
  final VoidCallback onBack;
  final bool showControls;
  final bool torchOn;
  final bool torchAvailable;
  final VoidCallback onToggleTorch;
  final VoidCallback onSwitchCamera;
  final bool showMirrorToggle;
  final bool mirrorOn;
  final VoidCallback? onToggleMirror;

  const ScannerTopBar({
    super.key,
    required this.onBack,
    required this.showControls,
    required this.torchOn,
    required this.torchAvailable,
    required this.onToggleTorch,
    required this.onSwitchCamera,
    this.showMirrorToggle = false,
    this.mirrorOn = false,
    this.onToggleMirror,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              ScannerGlassButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onTap: onBack,
              ),
              const Spacer(),
              if (showControls) ...[
                if (torchAvailable)
                  ScannerGlassButton(
                    icon: torchOn
                        ? Icons.flash_on_rounded
                        : Icons.flash_off_rounded,
                    tooltip: torchOn ? 'Turn torch off' : 'Turn torch on',
                    active: torchOn,
                    onTap: onToggleTorch,
                  ),
                if (torchAvailable) const SizedBox(width: 10),
                ScannerGlassButton(
                  icon: Icons.cameraswitch_rounded,
                  tooltip: 'Switch camera',
                  onTap: onSwitchCamera,
                ),
                if (showMirrorToggle) ...[
                  const SizedBox(width: 10),
                  ScannerGlassButton(
                    icon: Icons.flip_rounded,
                    tooltip: mirrorOn ? 'Flip Mirror (on)' : 'Flip Mirror',
                    active: mirrorOn,
                    onTap: onToggleMirror ?? () {},
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ScannerStatusPill extends StatelessWidget {
  final Rect frame;
  final String? detectedCode;

  const ScannerStatusPill({
    super.key,
    required this.frame,
    required this.detectedCode,
  });

  @override
  Widget build(BuildContext context) {
    final detected = detectedCode;
    final isDetected = detected != null && detected.isNotEmpty;

    return Positioned(
      top: frame.bottom + 18,
      left: 24,
      right: 24,
      child: IgnorePointer(
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Container(
              key: ValueKey<String>(detected ?? 'ready'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: isDetected
                    ? AppColors.success.withValues(alpha: 0.92)
                    : kScannerGlass,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isDetected
                      ? Colors.white.withValues(alpha: 0.5)
                      : Colors.white.withValues(alpha: 0.14),
                ),
                boxShadow: isDetected
                    ? [
                        BoxShadow(
                          color: AppColors.success.withValues(alpha: 0.5),
                          blurRadius: 16,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isDetected)
                    const Icon(
                      Icons.check_circle_rounded,
                      color: Colors.white,
                      size: 16,
                    )
                  else
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: kScannerAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      isDetected ? 'Scanned: $detected' : 'Ready to scan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ScannerLaser extends StatelessWidget {
  final Rect frame;
  final Animation<double> animation;

  const ScannerLaser({super.key, required this.frame, required this.animation});

  @override
  Widget build(BuildContext context) {
    return Positioned.fromRect(
      rect: frame,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            return Align(
              alignment: Alignment(0, animation.value * 2 - 1),
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  gradient: LinearGradient(
                    colors: [
                      kScannerAccent.withValues(alpha: 0),
                      kScannerAccent,
                      kScannerAccent.withValues(alpha: 0),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: kScannerAccent.withValues(alpha: 0.6),
                      blurRadius: 10,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class ScannerOverlayPainter extends CustomPainter {
  final Rect frame;

  const ScannerOverlayPainter({required this.frame});

  @override
  void paint(Canvas canvas, Size size) {
    final background = Path()..addRect(Offset.zero & size);
    final hole = Path()
      ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(24)));

    // Only the area outside the scan box is tinted. The cutout itself stays
    // fully transparent so the live camera preview inside is 100% bright.
    final vignette = Paint()..color = Colors.black.withValues(alpha: 0.45);
    canvas.drawPath(
      Path.combine(PathOperation.difference, background, hole),
      vignette,
    );

    final border = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(24)),
      border,
    );

    final cornerPaint = Paint()
      ..color = kScannerAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    const arm = 28.0;
    const radius = 24.0;
    final r = frame;

    final corners = Path()
      ..moveTo(r.left, r.top + radius + arm)
      ..lineTo(r.left, r.top + radius)
      ..quadraticBezierTo(r.left, r.top, r.left + radius, r.top)
      ..lineTo(r.left + radius + arm, r.top)
      ..moveTo(r.right - radius - arm, r.top)
      ..lineTo(r.right - radius, r.top)
      ..quadraticBezierTo(r.right, r.top, r.right, r.top + radius)
      ..lineTo(r.right, r.top + radius + arm)
      ..moveTo(r.right, r.bottom - radius - arm)
      ..lineTo(r.right, r.bottom - radius)
      ..quadraticBezierTo(r.right, r.bottom, r.right - radius, r.bottom)
      ..lineTo(r.right - radius - arm, r.bottom)
      ..moveTo(r.left + radius + arm, r.bottom)
      ..lineTo(r.left + radius, r.bottom)
      ..quadraticBezierTo(r.left, r.bottom, r.left, r.bottom - radius)
      ..lineTo(r.left, r.bottom - radius - arm);

    canvas.drawPath(corners, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant ScannerOverlayPainter oldDelegate) {
    return oldDelegate.frame != frame;
  }
}

class ScannerManualPanel extends StatelessWidget {
  final TextEditingController controller;
  final bool returnBarcodeOnly;
  final bool busyImage;
  final bool autofocus;
  final String imageLabel;
  final VoidCallback onScanImage;
  final VoidCallback onSubmit;
  final VoidCallback onSkip;

  const ScannerManualPanel({
    super.key,
    required this.controller,
    required this.returnBarcodeOnly,
    required this.busyImage,
    required this.autofocus,
    required this.imageLabel,
    required this.onScanImage,
    required this.onSubmit,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kScannerGlass,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busyImage ? null : onScanImage,
                      icon: busyImage
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.image_search_rounded, size: 19),
                      label: Text(busyImage ? 'Reading image…' : imageLabel),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.24),
                        ),
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        textStyle: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: controller,
                            autofocus: autofocus,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => onSubmit(),
                            style: const TextStyle(color: Colors.white),
                            cursorColor: kScannerAccent,
                            decoration: InputDecoration(
                              hintText: 'Enter barcode manually',
                              hintStyle: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                              prefixIcon: const Icon(
                                Icons.keyboard_alt_outlined,
                                color: Colors.white70,
                                size: 20,
                              ),
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.08),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                  color: kScannerAccent,
                                  width: 1.4,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: onSubmit,
                          style: FilledButton.styleFrom(
                            backgroundColor: kScannerAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                          ),
                          child: Text(
                            returnBarcodeOnly ? 'Use' : 'Add',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    TextButton(
                      onPressed: onSkip,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        returnBarcodeOnly
                            ? 'Cancel and go back'
                            : 'Add item without a barcode',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ScannerCameraErrorView extends StatelessWidget {
  final String message;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onScanImage;
  final String imageLabel;

  const ScannerCameraErrorView({
    super.key,
    required this.message,
    required this.busy,
    required this.onRetry,
    required this.onScanImage,
    required this.imageLabel,
  });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.videocam_off_rounded,
                color: Colors.white70,
                size: 56,
              ),
              const SizedBox(height: 14),
              const Text(
                'Camera unavailable',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: busy ? null : onRetry,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(busy ? 'Starting…' : 'Try again'),
                    style: FilledButton.styleFrom(
                      backgroundColor: kScannerAccent,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: onScanImage,
                    icon: const Icon(Icons.image_search_rounded),
                    label: Text(imageLabel),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

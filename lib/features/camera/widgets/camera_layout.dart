import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lays the screen out like a phone camera: the preview at full width under
/// the top bar when it fits, otherwise as high as possible with the bars
/// drawn translucently over its edges. The preview is never cropped, so the
/// whole area that will be captured stays visible.
class CameraLayout extends StatelessWidget {
  const CameraLayout({
    super.key,
    required this.previewAspectRatio,
    required this.preview,
    required this.topBar,
    required this.controls,
  });

  static const topBarHeight = 64.0;
  static const controlsHeight = 148.0;

  /// Width / height of the upright preview, or null when there is none.
  final double? previewAspectRatio;
  final Widget preview;
  final Widget topBar;
  final Widget controls;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final free = math.max(0.0, size.height - topBarHeight - controlsHeight);
      final ratio = previewAspectRatio;
      final Rect area;
      if (ratio == null) {
        area = Rect.fromLTWH(0, topBarHeight, size.width, free);
      } else {
        final width = math.min(size.width, size.height * ratio);
        final height = width / ratio;
        final top = height <= free
            ? topBarHeight + (free - height) / 2
            : math.max(0.0, size.height - controlsHeight - height);
        area = Rect.fromLTWH((size.width - width) / 2, top, width, height);
      }
      const scrim = Color(0x66000000);
      return Stack(
        children: [
          Positioned.fromRect(rect: area, child: preview),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topBarHeight,
            child: ColoredBox(color: scrim, child: topBar),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: controlsHeight,
            child: ColoredBox(color: scrim, child: controls),
          ),
        ],
      );
    },
  );
}

/// 撮影される範囲を縦横3分割する線。
class CameraGridPainter extends CustomPainter {
  const CameraGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .45)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(CameraGridPainter oldDelegate) => false;
}

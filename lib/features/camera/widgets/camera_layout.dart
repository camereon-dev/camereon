import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 撮影範囲を切り取らず、端末の縦横に合わせて操作欄を配置する。
class CameraLayout extends StatelessWidget {
  const CameraLayout({
    super.key,
    required this.previewAspectRatio,
    required this.preview,
    required this.topBar,
    required this.controls,
  });

  static const topBarHeight = 64.0;

  /// プレビューの幅と高さの比。起動前やエラー時は null。
  final double? previewAspectRatio;
  final Widget preview;
  final Widget topBar;
  final Widget controls;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final ratio = previewAspectRatio;
      if (size.width > size.height && size.width >= 480 && size.height >= 208) {
        return Row(
          children: [
            SizedBox(
              width: 80,
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(height: topBarHeight, child: topBar),
              ),
            ),
            Expanded(
              child: ratio == null
                  ? preview
                  : Center(
                      child: AspectRatio(aspectRatio: ratio, child: preview),
                    ),
            ),
            SizedBox(width: 96, child: controls),
          ],
        );
      }
      final controlsHeight = (size.height * .18).clamp(96.0, 148.0);
      final free = math.max(0.0, size.height - topBarHeight - controlsHeight);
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

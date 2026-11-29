import 'dart:math' as math;

import 'package:flutter/material.dart';

/// An eraser: a tilted block with a filled tip. Material has no such icon.
class EraserIcon extends StatelessWidget {
  const EraserIcon({super.key, this.size = 22});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _EraserPainter(IconTheme.of(context).color!)),
  );
}

class _EraserPainter extends CustomPainter {
  _EraserPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-math.pi / 4);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 18 * s, height: 9 * s),
      Radius.circular(2 * s),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * s,
    );
    canvas.clipRRect(body);
    canvas.drawRect(
      Rect.fromLTRB(-9 * s, -4.5 * s, -2 * s, 4.5 * s),
      Paint()..color = color,
    );
    canvas.restore();
    canvas.drawLine(
      Offset(13 * s, 21 * s),
      Offset(21 * s, 21 * s),
      Paint()
        ..color = color
        ..strokeWidth = 1.8 * s
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_EraserPainter oldDelegate) => oldDelegate.color != color;
}

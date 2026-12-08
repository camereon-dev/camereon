import 'package:flutter/material.dart';

import '../../../core/photo/frosted_preview.dart';
import '../../../core/photo/hide_region.dart';
import '../../../ui/glass_photo_chrome.dart';
import '../live_stroke.dart';

/// Hidden areas, in order: the frosted texture once ready, an opaque cover
/// until then, so the original never shows through while patches are being
/// prepared. Eraser strokes cut through everything painted before them.
class SelectionPainter extends CustomPainter {
  SelectionPainter({
    required this.regions,
    required this.imageWidth,
    required this.imageHeight,
    this.patches = const {},
    LiveStroke? live,
  }) : _live = live,
       super(repaint: live);
  final List<HideRegion> regions;
  final Map<HideRegion, FrostedPatch> patches;
  final int imageWidth;
  final int imageHeight;
  final LiveStroke? _live;

  static final _placeholder = Paint()..color = const Color(0xFFE2E8E5);
  static final _rim = glassMint.withValues(alpha: .9);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / imageWidth, size.height / imageHeight);
    final bounds = Rect.fromLTWH(
      0,
      0,
      imageWidth.toDouble(),
      imageHeight.toDouble(),
    );
    // Erasers clear this layer only, showing the photo underneath.
    canvas.saveLayer(bounds, Paint());
    final image = Paint()..filterQuality = FilterQuality.low;
    // About 1.5 logical pixels: the frost blends in, the rim shows the edge.
    final rim = 1.5 * imageWidth / size.width;
    for (final region in regions) {
      if (region.reveal || region.shape == HideShape.stroke) {
        if (!region.reveal) {
          _stroke(canvas, region.points, region.radius + rim, false, _rim);
        }
        _stroke(canvas, region.points, region.radius, region.reveal);
        if (region.reveal) continue;
      }
      final patch = patches[region];
      if (patch == null) {
        if (region.shape != HideShape.stroke) {
          canvas.drawPath(region.toPath(), _placeholder);
        }
      } else {
        canvas.drawImageRect(
          patch.image,
          Rect.fromLTWH(
            0,
            0,
            patch.image.width.toDouble(),
            patch.image.height.toDouble(),
          ),
          patch.bounds,
          image,
        );
      }
    }
    final live = _live;
    if (live != null && live.active) {
      if (!live.reveal) {
        _stroke(canvas, live.points, live.radius + rim, false, _rim);
      }
      _stroke(canvas, live.points, live.radius, live.reveal);
    }
    canvas.restore();
    canvas.restore();
  }

  /// Pen: opaque cover (the frosted texture is drawn over it when ready).
  /// Eraser: clears what is below in the layer.
  void _stroke(
    Canvas canvas,
    List<Offset> points,
    double radius,
    bool clear, [
    Color? color,
  ]) {
    final paint = Paint()
      ..color = color ?? _placeholder.color
      ..blendMode = clear ? BlendMode.clear : BlendMode.srcOver;
    if (points.length == 1) {
      canvas.drawCircle(points.first, radius, paint);
      return;
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(Path()..addPolygon(points, false), paint);
  }

  @override
  bool shouldRepaint(covariant SelectionPainter oldDelegate) =>
      oldDelegate.imageWidth != imageWidth ||
      oldDelegate.imageHeight != imageHeight ||
      oldDelegate.regions != regions ||
      oldDelegate.patches != patches;
}

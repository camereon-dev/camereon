import 'dart:math' as math;
import 'dart:ui';

import '../photo/hide_region.dart';

import '../photo/polygon.dart';

export '../photo/polygon.dart' show clipPolygonToRect;

/// 元写真に戻した輪郭を広げ、顔が見切れたときも元の形のまま端で切る。
HideRegion? restoreFaceRegion(
  Rect bounds, {
  List<Offset>? contour,
  required int sourceWidth,
  required int sourceHeight,
  required int inputWidth,
  required int inputHeight,
  double margin = .1,
}) {
  if (inputWidth <= 0 ||
      inputHeight <= 0 ||
      bounds.width <= 0 ||
      bounds.height <= 0 ||
      !margin.isFinite ||
      margin < 0) {
    return null;
  }
  final x = sourceWidth / inputWidth;
  final y = sourceHeight / inputHeight;
  final image = Rect.fromLTWH(
    0,
    0,
    sourceWidth.toDouble(),
    sourceHeight.toDouble(),
  );

  if (contour != null &&
      contour.length >= 10 &&
      contour.every((p) => p.dx.isFinite && p.dy.isFinite)) {
    final points = [for (final p in contour) Offset(p.dx * x, p.dy * y)];
    final centre = points.reduce((a, b) => a + b) / points.length.toDouble();
    // 生え際や耳まで隠すため、輪郭より少し広げる。
    final grown = [
      for (final p in points) centre + (p - centre) * (1 + margin * 1.5),
    ];
    final clipped = clipPolygonToRect(grown, image);
    final region = HideRegion.polygon(
      clipped,
      imageWidth: sourceWidth,
      imageHeight: sourceHeight,
    );
    if (region != null) return region;
  }

  final oval = Rect.fromLTRB(
    (bounds.left - bounds.width * margin) * x,
    (bounds.top - bounds.height * margin) * y,
    (bounds.right + bounds.width * margin) * x,
    (bounds.bottom + bounds.height * margin) * y,
  );
  final inside =
      oval.left >= 0 &&
      oval.top >= 0 &&
      oval.right <= sourceWidth &&
      oval.bottom <= sourceHeight;
  if (inside) {
    return HideRegion.ellipse(
      oval,
      imageWidth: sourceWidth,
      imageHeight: sourceHeight,
    );
  }
  // 見切れた顔の楕円が縮まないようにする。
  const steps = 48;
  final cut = clipPolygonToRect([
    for (var i = 0; i < steps; i++)
      oval.center +
          Offset(
            math.cos(2 * math.pi * i / steps) * oval.width / 2,
            math.sin(2 * math.pi * i / steps) * oval.height / 2,
          ),
  ], image);
  return HideRegion.polygon(
        cut,
        imageWidth: sourceWidth,
        imageHeight: sourceHeight,
      ) ??
      HideRegion.ellipse(
        oval,
        imageWidth: sourceWidth,
        imageHeight: sourceHeight,
      );
}

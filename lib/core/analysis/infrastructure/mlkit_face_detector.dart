import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../photo/hide_region.dart';
import '../../photo/photo_images.dart';
import '../face_detection.dart';

class MlKitFaceDetector implements PhotoFaceDetector {
  static const channel = MethodChannel('dev.camereon/face_detection');

  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async {
    final result = await channel.invokeMapMethod<String, dynamic>('detect', {
      'bytes': source.bytes,
      'width': source.width,
      'height': source.height,
    });
    if (result == null) throw const FormatException('Missing face result');
    final width = result['width'] as int;
    final height = result['height'] as int;
    if (width <= 0 || height <= 0) throw const FormatException('Invalid size');
    final candidates = <FaceCandidate>[];
    for (final raw in result['faces'] as List) {
      // Each face is its bounds, optionally with the face outline
      // ({bounds: [l, t, r, b], contour: [x0, y0, x1, y1, ...]}).
      final (bounds, contour) = switch (raw) {
        {'bounds': final List b} => (b, raw['contour'] as List?),
        final List b => (b, null),
        _ => throw const FormatException('Invalid face'),
      };
      final values = bounds.cast<num>();
      if (values.length != 4) throw const FormatException('Invalid bounds');
      final outline = contour?.cast<num>();
      final region = restoreFaceRegion(
        Rect.fromLTRB(
          values[0].toDouble(),
          values[1].toDouble(),
          values[2].toDouble(),
          values[3].toDouble(),
        ),
        contour: outline == null || outline.length.isOdd
            ? null
            : [
                for (var i = 0; i < outline.length; i += 2)
                  Offset(outline[i].toDouble(), outline[i + 1].toDouble()),
              ],
        sourceWidth: source.width,
        sourceHeight: source.height,
        inputWidth: width,
        inputHeight: height,
      );
      if (region != null) {
        candidates.add(FaceCandidate('face-${candidates.length}', region));
      }
    }
    return List.unmodifiable(candidates);
  }
}

/// The face's region in the source photo, from detector coordinates.
///
/// With a [contour] (the face outline), the region follows it, widened by
/// [margin] around its centre. Otherwise it is the oval inscribed in [bounds]
/// widened by [margin] on each side. Either shape keeps its true size when the
/// face runs off the edge of the photo and is cut by the edge, so a cropped
/// face stays face-shaped instead of shrinking into a small full oval.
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
    // The outline runs along the hairline and jaw; widen it a little so the
    // edge of the face, ears and hairline are covered too.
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
  // Cut the full-size oval at the photo's edge rather than shrinking it.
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

/// The part of [polygon] inside [rect] (Sutherland–Hodgman). Unlike clamping
/// each point, this keeps the shape's true edge where it leaves the rect.
List<Offset> clipPolygonToRect(List<Offset> polygon, Rect rect) {
  var points = polygon;
  for (final (inside, cross)
      in <(bool Function(Offset), Offset Function(Offset, Offset))>[
        ((p) => p.dx >= rect.left, (a, b) => _atX(a, b, rect.left)),
        ((p) => p.dx <= rect.right, (a, b) => _atX(a, b, rect.right)),
        ((p) => p.dy >= rect.top, (a, b) => _atY(a, b, rect.top)),
        ((p) => p.dy <= rect.bottom, (a, b) => _atY(a, b, rect.bottom)),
      ]) {
    if (points.isEmpty) break;
    final next = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final current = points[i];
      final previous = points[(i + points.length - 1) % points.length];
      if (inside(current)) {
        if (!inside(previous)) next.add(cross(previous, current));
        next.add(current);
      } else if (inside(previous)) {
        next.add(cross(previous, current));
      }
    }
    points = next;
  }
  return points;
}

Offset _atX(Offset a, Offset b, double x) =>
    Offset(x, a.dy + (b.dy - a.dy) * (x - a.dx) / (b.dx - a.dx));

Offset _atY(Offset a, Offset b, double y) =>
    Offset(a.dx + (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy), y);

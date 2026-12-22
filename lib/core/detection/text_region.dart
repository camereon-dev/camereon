import 'dart:math' as math;
import 'dart:ui';

import '../photo/hide_region.dart';
import '../photo/polygon.dart';

/// 文字の位置の判定には外接矩形を使い、隠す段階まで端末が返した四隅を保つ。
class OrientedTextBox extends Rect {
  OrientedTextBox(Rect box, List<Offset> vertices)
    : corners = List.unmodifiable(vertices),
      super.fromLTRB(box.left, box.top, box.right, box.bottom);
  final List<Offset> corners;
}

Rect scaleTextBox(Rect box, double sx, double sy) {
  final bounds = Rect.fromLTRB(
    box.left * sx,
    box.top * sy,
    box.right * sx,
    box.bottom * sy,
  );
  if (box is! OrientedTextBox) return bounds;
  return OrientedTextBox(bounds, [
    for (final p in box.corners) Offset(p.dx * sx, p.dy * sy),
  ]);
}

/// 同じ行にある文字の四隅を行方向とその垂直方向に投影し、端の文字まで覆う。
HideRegion? textRegion(
  Iterable<Rect> glyphs,
  int width,
  int height, {
  double padding = 2,
  double relativePadding = 0,
}) {
  final boxes = glyphs.where((r) => r.isFinite && !r.isEmpty).toList();
  if (boxes.isEmpty) return null;
  final bounds = boxes.reduce((a, b) => a.expandToInclude(b));
  double margin(double thickness) =>
      math.max(padding, thickness * relativePadding);
  HideRegion? horizontal() => HideRegion.fromRect(
    bounds.inflate(margin(bounds.height)),
    imageWidth: width,
    imageHeight: height,
  );

  // 単語全体に同じ枠が付く場合は、中心間の距離から傾きが分からない。
  var direction = boxes.last.center - boxes.first.center;
  final first = boxes.first;
  if (direction.distance < 2 && first is OrientedTextBox) {
    final p = first.corners;
    direction = ((p[1] - p[0]) + (p[2] - p[3])) / 2;
  }
  if (direction.dy.abs() < 2 || direction.dx.abs() < 1) return horizontal();
  final along = direction / direction.distance;
  final across = Offset(-along.dy, along.dx);
  double dot(Offset p, Offset axis) => p.dx * axis.dx + p.dy * axis.dy;
  var left = double.infinity, top = double.infinity;
  var right = double.negativeInfinity, bottom = double.negativeInfinity;
  for (final box in boxes) {
    final corners = box is OrientedTextBox ? box.corners : rectCorners(box);
    for (final p in corners) {
      final x = dot(p, along), y = dot(p, across);
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
  }
  // わずかな文字の上下動で水平の行を傾けない。
  if ((right - left) * (bottom - top) >= bounds.width * bounds.height) {
    return horizontal();
  }
  final band = Rect.fromLTRB(
    left,
    top,
    right,
    bottom,
  ).inflate(math.max(2, margin(bottom - top)));
  final clipped = clipPolygonToRect([
    for (final p in rectCorners(band)) along * p.dx + across * p.dy,
  ], Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  return HideRegion.polygon(clipped, imageWidth: width, imageHeight: height) ??
      horizontal();
}

/// 外接矩形が重なる斜めの別行を、同じ文字と判定しないための面積比。
({double first, double second}) textOverlap(HideRegion a, HideRegion b) {
  final ra = a.toRect(), rb = b.toRect();
  if (!ra.overlaps(rb)) return (first: 0, second: 0);
  if (a.points.isEmpty && b.points.isEmpty) {
    final r = ra.intersect(rb);
    final area = r.width * r.height;
    return (
      first: area / (ra.width * ra.height),
      second: area / (rb.width * rb.height),
    );
  }
  final p = a.points.isEmpty ? rectCorners(ra) : a.points;
  final q = b.points.isEmpty ? rectCorners(rb) : b.points;
  final area = polygonArea(clipToConvexPolygon(p, q));
  return (first: area / polygonArea(p), second: area / polygonArea(q));
}

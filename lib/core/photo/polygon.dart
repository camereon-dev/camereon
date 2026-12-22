import 'dart:ui';

List<Offset> rectCorners(Rect r) => [
  r.topLeft,
  r.topRight,
  r.bottomRight,
  r.bottomLeft,
];

double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

double _signedArea(List<Offset> points) {
  var sum = 0.0;
  for (var i = 0; i < points.length; i++) {
    sum += _cross(points[i], points[(i + 1) % points.length]);
  }
  return sum / 2;
}

double polygonArea(List<Offset> points) => _signedArea(points).abs();

/// 各頂点を端に寄せると見切れた顔や文字が縮むので、辺との交点で切る。
List<Offset> clipPolygonToRect(List<Offset> polygon, Rect rect) =>
    clipToConvexPolygon(polygon, rectCorners(rect));

/// 凸多角形の各辺の内側だけを順に残す（Sutherland–Hodgman 法）。
List<Offset> clipToConvexPolygon(List<Offset> polygon, List<Offset> clip) {
  var points = polygon;
  final sign = _signedArea(clip).sign;
  for (var i = 0; i < clip.length && points.isNotEmpty; i++) {
    final a = clip[i], edge = clip[(i + 1) % clip.length] - a;
    double side(Offset p) => sign * _cross(edge, p - a);
    final next = <Offset>[];
    var previous = points.last;
    var before = side(previous);
    for (final current in points) {
      final after = side(current);
      if ((before >= 0) != (after >= 0)) {
        next.add(previous + (current - previous) * (before / (before - after)));
      }
      if (after >= 0) next.add(current);
      previous = current;
      before = after;
    }
    points = next;
  }
  return points;
}

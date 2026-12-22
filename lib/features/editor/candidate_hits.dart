import 'dart:math' as math;
import 'dart:ui';

import '../../core/detection/region_detector.dart';
import '../../core/photo/hide_region.dart';

/// 指先から近い枠を優先し、拡大してもタップの許容幅は画面上で一定に保つ。
List<RegionCandidate> candidatesAt(
  Offset point,
  double scale,
  Iterable<RegionCandidate> candidates,
) {
  final tolerance = 8 / scale;

  double edgeDistance(RegionCandidate c) {
    if (c.region.shape == HideShape.polygon) {
      final vertices = c.region.points;
      var nearest = double.infinity;
      var last = vertices.last;
      for (final p in vertices) {
        nearest = math.min(nearest, segmentDistanceSquared(point, last, p));
        last = p;
      }
      return math.sqrt(nearest);
    }
    final r = c.region.toRect();
    return [
      (point.dx - r.left).abs(),
      (point.dx - r.right).abs(),
      (point.dy - r.top).abs(),
      (point.dy - r.bottom).abs(),
    ].reduce(math.min);
  }

  double distance(RegionCandidate c) {
    if (c.region.shape == HideShape.polygon) {
      final distance = edgeDistance(c);
      return distance * distance;
    }
    final r = c.region.toRect();
    final dx = math.max(0.0, math.max(r.left - point.dx, point.dx - r.right));
    final dy = math.max(0.0, math.max(r.top - point.dy, point.dy - r.bottom));
    return dx * dx + dy * dy;
  }

  final hits = candidates
      .where(
        (c) =>
            c.region.toRect().inflate(tolerance).contains(point) &&
            (c.region.shape != HideShape.polygon ||
                c.region.contains(point) ||
                edgeDistance(c) <= tolerance),
      )
      .toList();
  hits.sort((a, b) {
    final aContains = a.region.contains(point);
    final bContains = b.region.contains(point);
    if (aContains != bContains) return aContains ? -1 : 1;
    if (!aContains) {
      final order = distance(a).compareTo(distance(b));
      if (order != 0) return order;
    }
    final aEdge = edgeDistance(a) <= tolerance;
    final bEdge = edgeDistance(b) <= tolerance;
    if (aEdge != bEdge) return aEdge ? -1 : 1;
    return (a.region.width * a.region.height).compareTo(
      b.region.width * b.region.height,
    );
  });
  return hits;
}

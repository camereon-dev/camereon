import 'dart:math' as math;
import 'dart:ui';

import '../../core/detection/region_detector.dart';

/// Frames under [point] (photo pixels), best match first: frames whose shape
/// contains the point, then the nearest; among those, a touched edge, then
/// the smallest. [scale] is screen pixels per photo pixel, so the touch
/// tolerance stays the same on screen at any zoom.
List<RegionCandidate> candidatesAt(
  Offset point,
  double scale,
  Iterable<RegionCandidate> candidates,
) {
  final tolerance = 8 / scale;
  final hits = candidates
      .where((c) => c.region.toRect().inflate(tolerance).contains(point))
      .toList();
  double edgeDistance(RegionCandidate c) {
    final r = c.region.toRect();
    return [
      (point.dx - r.left).abs(),
      (point.dx - r.right).abs(),
      (point.dy - r.top).abs(),
      (point.dy - r.bottom).abs(),
    ].reduce(math.min);
  }

  double distance(RegionCandidate c) {
    final r = c.region.toRect();
    final dx = math.max(0.0, math.max(r.left - point.dx, point.dx - r.right));
    final dy = math.max(0.0, math.max(r.top - point.dy, point.dy - r.bottom));
    return dx * dx + dy * dy;
  }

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

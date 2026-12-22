import 'dart:math' as math;
import 'dart:typed_data';

import '../photo/analysis_pixels.dart';
import '../photo/hide_region.dart';

/// この明るさ（0〜255）より暗い画素を「暗い部分」と数える。
const darkLuma = 64;

/// 暗い部分がこの割合より少ない写真は、持ち上げて探し直さない。
const minDarkShare = .08;

/// 暗い部分の割合。速さのため、縦横とも数画素おきに数える。
double darkShare(RawPixels pixels) {
  final step = math.max(1, math.min(pixels.width, pixels.height) ~/ 200);
  var dark = 0, total = 0;
  for (var y = 0; y < pixels.height; y += step) {
    for (var x = 0; x < pixels.width; x += step) {
      final i = (y * pixels.width + x) * 4;
      final b = pixels.bytes;
      final luma = (b[i] * 77 + b[i + 1] * 150 + b[i + 2] * 29) >> 8;
      if (luma < darkLuma) dark++;
      total++;
    }
  }
  return total == 0 ? 0 : dark / total;
}

/// 暗いところ（[ceiling] まで）を明るさ全体に引き伸ばした画素。スマホの黒い画面や
/// 窓ガラスにうっすら写った顔は、元の明るさのままでは顔検出に見つからないため、
/// これでもう一度探す。明るいところは白く飛ぶが、そこの顔は元の画素で探し済み。
RawPixels brightenShadows(
  RawPixels pixels, {
  int ceiling = 96,
  double gamma = .8,
}) {
  final curve = Uint8List(256);
  for (var v = 0; v < 256; v++) {
    curve[v] = (255 * math.pow(math.min(1.0, v / ceiling), gamma))
        .round()
        .clamp(0, 255);
  }
  final source = pixels.bytes;
  final out = Uint8List(source.length);
  for (var i = 0; i + 3 < source.length; i += 4) {
    out[i] = curve[source[i]];
    out[i + 1] = curve[source[i + 1]];
    out[i + 2] = curve[source[i + 2]];
    out[i + 3] = source[i + 3];
  }
  return RawPixels(out, pixels.width, pixels.height);
}

/// 持ち上げた画素で見つけた顔のうち、元の画素で見つけた顔と重ならないもの。
List<T> newFaces<T>(
  List<T> found,
  List<T> known,
  HideRegion Function(T) regionOf,
) => [
  for (final face in found)
    if (!known.any((k) => _overlaps(regionOf(k), regionOf(face)))) face,
];

bool _overlaps(HideRegion a, HideRegion b) {
  final ra = a.toRect(), rb = b.toRect();
  final overlap = ra.intersect(rb);
  if (overlap.isEmpty || overlap.width <= 0 || overlap.height <= 0) {
    return false;
  }
  final area = overlap.width * overlap.height;
  final smaller = math.min(ra.width * ra.height, rb.width * rb.height);
  return area >= smaller * .5;
}

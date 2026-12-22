import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'hide_region.dart';

/// 隠した枠の上に重ねる正方形の画像（絵文字や選んだ写真）。
///
/// [rgba] は保存用の画素（アルファを掛けていない RGBA、[side]×[side]）、
/// [image] は同じ画素の表示用。透明な部分には下に塗ったすりガラスが見える。
class StampImage {
  StampImage({
    required this.image,
    required this.rgba,
    required this.side,
    this.emoji,
  }) : assert(side > 0 && rgba.length == side * side * 4);

  final ui.Image image;
  final Uint8List rgba;
  final int side;

  /// 絵文字から作ったときの文字。写真なら null。
  final String? emoji;

  void dispose() => image.dispose();
}

/// 写真の上の [rect]（[SourcePhoto] の画素座標）に [stamp] を描く。
@immutable
class PlacedStamp {
  PlacedStamp(this.stamp, this.region, {bool text = false})
    : rect = text ? _textStampRect(region) : stampRect(region);
  final StampImage stamp;
  final HideRegion region;
  final ui.Rect rect;
}

/// 透明な部分から元の写真が見えないよう、置き換え中の枠は消しゴムより後に塗る。
List<HideRegion> protectedRegions(
  List<HideRegion> regions,
  List<PlacedStamp> stamps,
) {
  if (stamps.isEmpty) return regions;
  final protected = {for (final s in stamps) s.region};
  return [
    for (final region in regions)
      if (!protected.contains(region)) region,
    ...protected,
  ];
}

/// 顔の範囲を覆う正方形。隠す形より少し大きくして、髪や輪郭まで覆う。
ui.Rect stampRect(HideRegion face, {double scale = 1.1}) {
  final bounds = face.toRect();
  final side = math.max(bounds.width, bounds.height) * scale;
  return ui.Rect.fromCenter(center: bounds.center, width: side, height: side);
}

/// 写真の端で切れた斜めの帯でも、正方形の四隅まで内側に収める。
ui.Rect _textStampRect(HideRegion region) {
  final bounds = region.toRect();
  var side = math.min(bounds.width, bounds.height);
  final points = region.points;
  // 文字の帯は凸多角形なので、頂点の平均は必ず帯の中にある。
  final center = points.isEmpty
      ? bounds.center
      : points.reduce((a, b) => a + b) / points.length.toDouble();
  for (var i = 0; i < points.length; i++) {
    final edge = points[(i + 1) % points.length] - points[i];
    final span = edge.dx.abs() + edge.dy.abs();
    if (span == 0) continue;
    // 辺に最も近い角がちょうど辺に触れるときの一辺の長さ。
    final delta = center - points[i];
    final cross = edge.dx * delta.dy - edge.dy * delta.dx;
    side = math.min(side, 2 * cross.abs() / span);
  }
  return ui.Rect.fromCenter(center: center, width: side, height: side);
}

/// 枠に重ねる画像を作る。画面の描画と同じ仕組みで画素にする。
abstract interface class StampRenderer {
  /// 絵文字を、正方形の真ん中に収めた画像にする。
  Future<StampImage> emoji(String emoji);

  /// 写真の中央を丸く切り抜く。読めない画像なら null。
  /// 画素だけを使うので、写真の位置情報などのメタデータは残らない。
  Future<StampImage?> photo(Uint8List bytes);
}

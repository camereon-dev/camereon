import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'hide_region.dart';

/// 隠した顔の上に重ねる正方形の画像（絵文字や選んだ写真）。
///
/// [rgba] は保存用の画素（アルファを掛けていない RGBA、[side]×[side]）、
/// [image] は同じ画素の表示用。透明な部分には下に塗ったすりガラスが見える。
class FaceStamp {
  FaceStamp({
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
  const PlacedStamp(this.stamp, this.rect);
  final FaceStamp stamp;
  final ui.Rect rect;
}

/// 顔の範囲を覆う正方形。隠す形より少し大きくして、髪や輪郭まで覆う。
ui.Rect stampRect(HideRegion face, {double scale = 1.1}) {
  final bounds = face.toRect();
  final side = math.max(bounds.width, bounds.height) * scale;
  return ui.Rect.fromCenter(center: bounds.center, width: side, height: side);
}

/// 顔に重ねる画像を作る。画面の描画と同じ仕組みで画素にする。
abstract interface class StampRenderer {
  /// 絵文字を、正方形の真ん中に収めた画像にする。
  Future<FaceStamp> emoji(String emoji);

  /// 写真の中央を丸く切り抜く。読めない画像なら null。
  /// 画素だけを使うので、写真の位置情報などのメタデータは残らない。
  Future<FaceStamp?> photo(Uint8List bytes);
}

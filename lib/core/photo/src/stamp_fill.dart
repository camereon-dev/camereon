import 'dart:math' as math;
import 'dart:typed_data';

/// 枠に重ねる画像を isolate へ送れる形にしたもの。座標は処理する画像の画素。
/// [rgba] は [side]×[side] のアルファを掛けていない RGBA で、
/// 左上 ([left], [top])・一辺 [size] の正方形に引き伸ばして描く。
typedef PixelStamp = ({
  double left,
  double top,
  double size,
  Uint8List rgba,
  int side,
});

/// 寸法や画素数が合わない画像は描かずに失敗にする。
bool isValidStamp(PixelStamp s) =>
    s.left.isFinite &&
    s.top.isFinite &&
    s.size.isFinite &&
    s.size > 0 &&
    s.side > 0 &&
    s.rgba.length == s.side * s.side * 4;

/// [stamps] を並びの順に、隠した後の画素の上へ重ねる。
///
/// 透明な部分は下の画素（隠した範囲ならすりガラス）をそのまま残す。
/// 拡大縮小は双線形補間で、縁が暗くならないようアルファを掛けてから混ぜる。
void paintStamps(
  Uint8List pixels,
  int width,
  int height,
  int channels,
  List<PixelStamp> stamps,
) {
  for (final s in stamps) {
    final left = math.max(0, s.left.floor());
    final top = math.max(0, s.top.floor());
    final right = math.min(width, (s.left + s.size).ceil());
    final bottom = math.min(height, (s.top + s.size).ceil());
    final scale = s.side / s.size;
    final last = s.side - 1;
    for (var y = top; y < bottom; y++) {
      final v = (y + .5 - s.top) * scale - .5;
      if (v < -.5 || v > last + .5) continue;
      final v0 = v.floor().clamp(0, last);
      final v1 = (v.floor() + 1).clamp(0, last);
      final fy = (v - v.floor()).clamp(0.0, 1.0);
      for (var x = left; x < right; x++) {
        final u = (x + .5 - s.left) * scale - .5;
        if (u < -.5 || u > last + .5) continue;
        final u0 = u.floor().clamp(0, last);
        final u1 = (u.floor() + 1).clamp(0, last);
        final fx = (u - u.floor()).clamp(0.0, 1.0);
        final rgba = s.rgba;
        // 大きな顔では数百万画素を回すので、4点の読み出しは関数にせず並べる
        final i00 = (v0 * s.side + u0) * 4, i10 = (v0 * s.side + u1) * 4;
        final i01 = (v1 * s.side + u0) * 4, i11 = (v1 * s.side + u1) * 4;
        final a00 = rgba[i00 + 3] * (1 - fx) * (1 - fy) / 255;
        final a10 = rgba[i10 + 3] * fx * (1 - fy) / 255;
        final a01 = rgba[i01 + 3] * (1 - fx) * fy / 255;
        final a11 = rgba[i11 + 3] * fx * fy / 255;
        final alpha = a00 + a10 + a01 + a11;
        if (alpha <= 0) continue;
        final r =
            rgba[i00] * a00 +
            rgba[i10] * a10 +
            rgba[i01] * a01 +
            rgba[i11] * a11;
        final g =
            rgba[i00 + 1] * a00 +
            rgba[i10 + 1] * a10 +
            rgba[i01 + 1] * a01 +
            rgba[i11 + 1] * a11;
        final b =
            rgba[i00 + 2] * a00 +
            rgba[i10 + 2] * a10 +
            rgba[i01 + 2] * a01 +
            rgba[i11 + 2] * a11;
        final keep = 1 - alpha;
        final p = (y * width + x) * channels;
        pixels[p] = (r + pixels[p] * keep).round().clamp(0, 255);
        pixels[p + 1] = (g + pixels[p + 1] * keep).round().clamp(0, 255);
        pixels[p + 2] = (b + pixels[p + 2] * keep).round().clamp(0, 255);
      }
    }
  }
}

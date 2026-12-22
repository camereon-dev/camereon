import 'dart:math' as math;
import 'dart:typed_data';

/// 隠す形を isolate へ送れる形にしたもの。座標は処理する画像の画素。
/// shape: 0 長方形、1 楕円、2 多角形、3 線（points は x, y の繰り返し）。
/// 線は points を結ぶ折れ線から [radius] 以内。[reveal] は消しゴムの線で、
/// 並びでそれより前に隠した範囲を元に戻す。
typedef PixelShape = ({
  int left,
  int top,
  int right,
  int bottom,
  int shape,
  Float64List points,
  double radius,
  bool reveal,
});

const _hidden = 1;
const _revealed = 2;

/// 周囲の画素だけから作った「すりガラス」の塗りで形の内側を置き換える。
///
/// 内側の画素は一切参照しない（内容は捨てる）ので黒塗りと同じく復元できない。
/// 塗りは形の縁のすぐ外側の色を内側へなめらかにつないだもので、縁は外側へ向けて
/// 数画素だけなじませる。質感が平坦になりすぎないよう、周囲の色のばらつきに応じた
/// 弱いノイズを決定的に加える。[channels] は 3（RGB）か 4（RGBA）。
void frostShapes(
  Uint8List pixels,
  int width,
  int height,
  int channels,
  List<PixelShape> shapes,
) {
  if (shapes.every((s) => s.reveal)) return;
  // Resolve the final hidden area before any region is painted: shapes in
  // order, erasers clearing what came before. Otherwise an earlier region can
  // sample private pixels in a neighbouring, not-yet-painted one.
  final excluded = Uint8List(width * height);
  for (final shape in shapes) {
    final left = math.max(0, shape.left);
    final top = math.max(0, shape.top);
    final right = math.min(width, shape.right);
    final bottom = math.min(height, shape.bottom);
    final w = right - left, h = bottom - top;
    if (w <= 0 || h <= 0) continue;
    final mask = rasterize(shape, left, top, w, h);
    final value = shape.reveal ? _revealed : _hidden;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (mask[y * w + x] != 0) {
          excluded[(top + y) * width + left + x] = value;
        }
      }
    }
  }
  // Every hidden pixel lies in at least one non-eraser shape, which fills it.
  for (final shape in shapes) {
    if (shape.reveal) continue;
    _frost(pixels, width, height, channels, shape, excluded: excluded);
  }
}

/// The frosted fill of one shape as a separate premultiplied RGBA layer.
///
/// Only the shape and its outward feather are opaque; everything else is
/// fully transparent. Layers of overlapping shapes can therefore be stacked
/// in any order without one layer painting original pixels over another.
/// [pixels] is read only. Returns null when the shape is outside the image.
({Uint8List rgba, int left, int top, int width, int height})? frostOverlay(
  Uint8List pixels,
  int width,
  int height,
  int channels,
  PixelShape shape,
) {
  final band = _band(shape, width, height);
  if (band == null || shape.reveal) return null;
  final rgba = Uint8List(band.width * band.height * 4);
  _frost(pixels, width, height, channels, shape, overlay: rgba);
  return (
    rgba: rgba,
    left: band.left,
    top: band.top,
    width: band.width,
    height: band.height,
  );
}

/// Pixels a shape writes: its bounds plus the feather, clipped to the image.
({int left, int top, int width, int height})? _band(
  PixelShape s,
  int width,
  int height,
) {
  final window = frostWindow(s, width, height);
  final int band = featherOf(s).ceil() + 1;
  final int left = math.max(window.left, s.left - band);
  final int top = math.max(window.top, s.top - band);
  final int right = math.min(window.right, s.right + band);
  final int bottom = math.min(window.bottom, s.bottom + band);
  if (right <= left || bottom <= top) return null;
  return (left: left, top: top, width: right - left, height: bottom - top);
}

/// 形の内側の画素を 1 に。[left]/[top] は出力マスクの原点、[w]/[h] はその大きさ。
Uint8List rasterize(PixelShape shape, int left, int top, int w, int h) {
  final mask = Uint8List(w * h);
  final l = math.max(shape.left, left);
  final t = math.max(shape.top, top);
  final r = math.min(shape.right, left + w);
  final b = math.min(shape.bottom, top + h);
  if (l >= r || t >= b) return mask;
  switch (shape.shape) {
    case 0:
      for (var y = t; y < b; y++) {
        mask.fillRange(
          (y - top) * w + (l - left),
          (y - top) * w + (r - left),
          1,
        );
      }
    case 1:
      final cx = (shape.left + shape.right) / 2;
      final cy = (shape.top + shape.bottom) / 2;
      final rx = (shape.right - shape.left) / 2;
      final ry = (shape.bottom - shape.top) / 2;
      for (var y = t; y < b; y++) {
        final dy = (y + .5 - cy) / ry;
        final span = 1 - dy * dy;
        if (span <= 0) continue;
        final half = rx * math.sqrt(span);
        final from = math.max(l, (cx - half).ceil());
        final to = math.min(r, (cx + half).floor());
        if (from < to) {
          mask.fillRange(
            (y - top) * w + (from - left),
            (y - top) * w + (to - left),
            1,
          );
        }
      }
    case 3:
      final n = shape.points.length ~/ 2;
      final radius = shape.radius;
      final r2 = radius * radius;
      // Union of capsules: each segment only scans its own padded box.
      for (var i = 0; i < math.max(1, n - 1); i++) {
        final ax = shape.points[2 * i], ay = shape.points[2 * i + 1];
        final bx = n > 1 ? shape.points[2 * i + 2] : ax;
        final by = n > 1 ? shape.points[2 * i + 3] : ay;
        final dx = bx - ax, dy = by - ay;
        final length2 = dx * dx + dy * dy;
        final y0 = math.max(t, (math.min(ay, by) - radius).floor());
        final y1 = math.min(b, (math.max(ay, by) + radius).ceil());
        final x0 = math.max(l, (math.min(ax, bx) - radius).floor());
        final x1 = math.min(r, (math.max(ax, bx) + radius).ceil());
        for (var y = y0; y < y1; y++) {
          final py = y + .5;
          final row = (y - top) * w - left;
          for (var x = x0; x < x1; x++) {
            final px = x + .5;
            var u = length2 == 0
                ? 0.0
                : ((px - ax) * dx + (py - ay) * dy) / length2;
            u = u < 0 ? 0.0 : (u > 1 ? 1.0 : u);
            final ex = px - (ax + dx * u), ey = py - (ay + dy * u);
            if (ex * ex + ey * ey <= r2) mask[row + x] = 1;
          }
        }
      }
    default:
      final n = shape.points.length ~/ 2;
      final crossings = <double>[];
      for (var y = t; y < b; y++) {
        final sy = y + .5;
        crossings.clear();
        for (var i = 0, j = n - 1; i < n; j = i++) {
          final ax = shape.points[2 * i], ay = shape.points[2 * i + 1];
          final bx = shape.points[2 * j], by = shape.points[2 * j + 1];
          if ((ay > sy) != (by > sy)) {
            crossings.add(ax + (sy - ay) * (bx - ax) / (by - ay));
          }
        }
        crossings.sort();
        for (var k = 0; k + 1 < crossings.length; k += 2) {
          final from = math.max(l, (crossings[k] - .5).ceil());
          final to = math.min(r, (crossings[k + 1] - .5).ceil());
          if (from < to) {
            mask.fillRange(
              (y - top) * w + (from - left),
              (y - top) * w + (to - left),
              1,
            );
          }
        }
      }
  }
  return mask;
}

/// 形の太さ。線は直径、それ以外は外接矩形の短辺。
double _thickness(PixelShape s) => s.shape == 3
    ? math.min(s.radius * 2, math.min(s.right - s.left, s.bottom - s.top) * 1.0)
    : math.min(s.right - s.left, s.bottom - s.top).toDouble();

/// 縁のなじませ幅。形の太さの 8%、2〜24 画素。
double featherOf(PixelShape s) =>
    (_thickness(s) * .08).clamp(2.0, 24.0).toDouble();

/// 塗りを作る周囲の広さ。形の短辺の半分より大きければ、どの内側の画素からも
/// 外側の色が届く（内接円の半径は短辺の半分以下）。長辺に合わせないことで、
/// 細長い文字行は離れた色を混ぜず、すぐ隣の背景の色になる。
double reachOf(PixelShape s) =>
    (_thickness(s) / 2 + featherOf(s) * 2).clamp(6.0, 4096.0).toDouble();

/// [frostShapes] が形の周りで読み書きする画素の範囲（画像内に切り詰め済み）。
({int left, int top, int right, int bottom}) frostWindow(
  PixelShape s,
  int width,
  int height,
) {
  final int pad = (reachOf(s) + featherOf(s)).ceil();
  return (
    left: math.max(0, s.left - pad),
    top: math.max(0, s.top - pad),
    right: math.min(width, s.right + pad),
    bottom: math.min(height, s.bottom + pad),
  );
}

/// Writes the fill into [px] in place, or, when [overlay] is given, into that
/// premultiplied RGBA buffer covering exactly [_band] (leaving [px] intact).
/// [excluded] marks hidden and erased pixels. Hidden pixels are never sampled
/// for any region, and erased pixels are preserved even in the feather band.
void _frost(
  Uint8List px,
  int width,
  int height,
  int channels,
  PixelShape s, {
  Uint8List? excluded,
  Uint8List? overlay,
}) {
  final double feather = featherOf(s);
  final window = frostWindow(s, width, height);
  final int left = window.left;
  final int top = window.top;
  final int w = window.right - left;
  final int h = window.bottom - top;
  // Only the shape plus its feather band is ever written. The wider window
  // is read-only: it supplies the surrounding colours.
  final bandRect = _band(s, width, height);
  if (w <= 0 || h <= 0 || bandRect == null) return;
  final int bandLeft = bandRect.left;
  final int bandTop = bandRect.top;
  final int bw = bandRect.width;
  final int bh = bandRect.height;
  final inside = rasterize(s, bandLeft, bandTop, bw, bh);
  if (excluded != null) {
    // A later eraser may have revealed part of this shape again.
    for (var y = 0; y < bh; y++) {
      final row = (bandTop + y) * width + bandLeft;
      for (var x = 0; x < bw; x++) {
        if (excluded[row + x] != _hidden) inside[y * bw + x] = 0;
      }
    }
  }

  // 縁: 内側は 1、外側は距離に応じて 0 へ。内側の内容が残る方向にはぼかさない。
  final alpha = Float32List(bw * bh);
  for (var i = 0; i < alpha.length; i++) {
    alpha[i] = inside[i].toDouble();
  }
  _boxBlur32(alpha, bw, bh, feather.round());

  // 塗りの色場は縮小した格子で作る。大きくぼかすので解像度は要らない。
  final double scale = math.min(1.0, 384 / math.max(w, h));
  final int gw = math.max(1, (w * scale).ceil());
  final int gh = math.max(1, (h * scale).ceil());
  final sums = Float64List(gw * gh * 3);
  final squares = Float64List(gw * gh);
  final weights = Float64List(gw * gh);
  // 隠した画素（ほかの範囲も含む）は色に使わない
  bool hidden(int x, int y) {
    if (excluded != null) return excluded[y * width + x] == _hidden;
    final int iy = y - bandTop;
    final int ix = x - bandLeft;
    return iy >= 0 &&
        iy < bh &&
        ix >= 0 &&
        ix < bw &&
        inside[iy * bw + ix] != 0;
  }

  void add(int x, int y) {
    final int gi =
        math.min(gh - 1, ((y - top) * scale).floor()) * gw +
        math.min(gw - 1, ((x - left) * scale).floor());
    final int p = (y * width + x) * channels;
    final r = px[p].toDouble(), g = px[p + 1].toDouble();
    final b = px[p + 2].toDouble();
    sums[gi * 3] += r;
    sums[gi * 3 + 1] += g;
    sums[gi * 3 + 2] += b;
    final luma = .299 * r + .587 * g + .114 * b;
    squares[gi] += luma * luma;
    weights[gi] += 1;
  }

  // まず縁のすぐ外側（なじませ幅の帯）の色だけを集める。離れた色を混ぜないので、
  // 黒い画面の中の顔は黒く、机の上の文字は机の色で埋まる
  for (var y = 0; y < bh; y++) {
    for (var x = 0; x < bw; x++) {
      final i = y * bw + x;
      if (inside[i] != 0 || alpha[i] <= 0) continue;
      if (hidden(bandLeft + x, bandTop + y)) continue;
      add(bandLeft + x, bandTop + y);
    }
  }
  // 帯がほかの隠す範囲で埋まっているときだけ、周りの窓全体から集める
  if (!weights.any((v) => v > 0)) {
    final int step = math.max(1, (1 / scale).floor());
    for (var y = top; y < top + h; y += step) {
      for (var x = left; x < left + w; x += step) {
        if (!hidden(x, y)) add(x, y);
      }
    }
  }
  var total = 0.0;
  for (final v in weights) {
    total += v;
  }
  if (total > 0) {
    _fillFromNearest(sums, squares, weights, gw, gh);
    // 縮小格子の継ぎ目が見えないよう、縁のなじませ幅だけ軽くならす
    final int smooth = math.max(1, (feather * scale).round());
    for (var pass = 0; pass < 2; pass++) {
      _boxBlur(sums, gw, gh, 3, smooth);
      _boxBlur(squares, gw, gh, 1, smooth);
    }
  }
  // Pack the grid once: r, g, b and the luma deviation per cell.
  final grid = Float32List(gw * gh * 4);
  for (var i = 0; i < gw * gh; i++) {
    final wgt = weights[i];
    if (total == 0 || wgt <= 1e-6) {
      // 周囲が全くない（写真全体を隠す）ときだけ無彩色で埋める。
      grid[i * 4] = grid[i * 4 + 1] = grid[i * 4 + 2] = 128;
      grid[i * 4 + 3] = 0;
      continue;
    }
    final r = sums[i * 3] / wgt,
        g = sums[i * 3 + 1] / wgt,
        b = sums[i * 3 + 2] / wgt;
    final luma = .299 * r + .587 * g + .114 * b;
    final variance = squares[i] / wgt - luma * luma;
    grid[i * 4] = r;
    grid[i * 4 + 1] = g;
    grid[i * 4 + 2] = b;
    grid[i * 4 + 3] = variance > 0
        ? math.min(10.0, math.sqrt(variance) * .6)
        : 0;
  }

  final seed =
      s.left * 73856093 ^ s.top * 19349663 ^ s.right * 83492791 ^ s.bottom;
  final sample = Float32List(4);
  for (var y = 0; y < bh; y++) {
    final fy = (bandTop + y - top + .5) * scale - .5;
    final row = (bandTop + y) * width + bandLeft;
    for (var x = 0; x < bw; x++) {
      if (excluded?[row + x] == _revealed) continue;
      final i = y * bw + x;
      final a = inside[i] != 0 ? 1.0 : (alpha[i] * 2).clamp(0.0, 1.0);
      if (a <= 0) continue;
      _sampleGrid(
        grid,
        gw,
        gh,
        (bandLeft + x - left + .5) * scale - .5,
        fy,
        sample,
      );
      final noise = sample[3] == 0
          ? 0.0
          : _noise(bandLeft + x, bandTop + y, seed) * sample[3];
      if (overlay != null) {
        final int o = i * 4;
        overlay[o] = ((sample[0] + noise).clamp(0, 255) * a).round();
        overlay[o + 1] = ((sample[1] + noise).clamp(0, 255) * a).round();
        overlay[o + 2] = ((sample[2] + noise).clamp(0, 255) * a).round();
        overlay[o + 3] = (a * 255).round();
        continue;
      }
      final int p = (row + x) * channels;
      px[p] = _mix(px[p], sample[0] + noise, a);
      px[p + 1] = _mix(px[p + 1], sample[1] + noise, a);
      px[p + 2] = _mix(px[p + 2], sample[2] + noise, a);
    }
  }
}

/// 色のない格子（隠す範囲）を、いちばん近くにある周りの色から埋める（pull-push）。
///
/// 縮小を重ねて周りの色を集め、細かい段から順に、自分の色がなければ一段粗い色で
/// 補う。すぐ外側の色ほど強く効くので、黒い画面の中の範囲は黒く、明るい机の上は
/// 明るく埋まる。遠くの色を広く平均して灰色になることがない。
/// 終わると [sums]・[squares] は色と輝度の二乗の平均、[weights] はすべて 1 になる。
void _fillFromNearest(
  Float64List sums,
  Float64List squares,
  Float64List weights,
  int gw,
  int gh,
) {
  const channels = 5;
  final levels = <(Float64List, int, int)>[];
  var data = Float64List(gw * gh * channels);
  for (var i = 0; i < gw * gh; i++) {
    data[i * channels] = sums[i * 3];
    data[i * channels + 1] = sums[i * 3 + 1];
    data[i * channels + 2] = sums[i * 3 + 2];
    data[i * channels + 3] = squares[i];
    data[i * channels + 4] = weights[i];
  }
  var w = gw, h = gh;
  levels.add((data, w, h));
  while (w > 1 || h > 1) {
    final nw = (w + 1) >> 1, nh = (h + 1) >> 1;
    final next = Float64List(nw * nh * channels);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final from = (y * w + x) * channels;
        final to = ((y >> 1) * nw + (x >> 1)) * channels;
        for (var c = 0; c < channels; c++) {
          next[to + c] += data[from + c];
        }
      }
    }
    levels.add((next, nw, nh));
    data = next;
    w = nw;
    h = nh;
  }
  // 最も粗い段は 1 マス。周りが少しでもあれば色が決まる。
  final top = levels.last.$1;
  for (var c = 0; c < 4; c++) {
    top[c] = top[4] > 0 ? top[c] / top[4] : 0;
  }
  top[4] = 1;
  for (var k = levels.length - 2; k >= 0; k--) {
    final (cells, cw, ch) = levels[k];
    final (parent, pw, ph) = levels[k + 1];
    for (var y = 0; y < ch; y++) {
      final py = ((y + .5) / 2 - .5).clamp(0.0, ph - 1.0);
      final y0 = py.floor(), y1 = math.min(ph - 1, y0 + 1);
      final ty = py - y0;
      for (var x = 0; x < cw; x++) {
        final px = ((x + .5) / 2 - .5).clamp(0.0, pw - 1.0);
        final x0 = px.floor(), x1 = math.min(pw - 1, x0 + 1);
        final tx = px - x0;
        final i = (y * cw + x) * channels;
        final weight = cells[i + 4];
        final own = math.min(1.0, weight);
        for (var c = 0; c < 4; c++) {
          final coarse =
              (parent[(y0 * pw + x0) * channels + c] * (1 - tx) +
                      parent[(y0 * pw + x1) * channels + c] * tx) *
                  (1 - ty) +
              (parent[(y1 * pw + x0) * channels + c] * (1 - tx) +
                      parent[(y1 * pw + x1) * channels + c] * tx) *
                  ty;
          final mine = weight > 0 ? cells[i + c] / weight : 0.0;
          cells[i + c] = mine * own + coarse * (1 - own);
        }
        cells[i + 4] = 1;
      }
    }
  }
  final filled = levels.first.$1;
  for (var i = 0; i < gw * gh; i++) {
    sums[i * 3] = filled[i * channels];
    sums[i * 3 + 1] = filled[i * channels + 1];
    sums[i * 3 + 2] = filled[i * channels + 2];
    squares[i] = filled[i * channels + 3];
    weights[i] = 1;
  }
}

/// Bilinear sample of the packed grid into [out] (r, g, b, noise amplitude).
void _sampleGrid(
  Float32List grid,
  int gw,
  int gh,
  double fx,
  double fy,
  Float32List out,
) {
  final x0 = fx.floor().clamp(0, gw - 1);
  final y0 = fy.floor().clamp(0, gh - 1);
  final x1 = math.min(gw - 1, x0 + 1);
  final y1 = math.min(gh - 1, y0 + 1);
  final tx = (fx - x0).clamp(0.0, 1.0);
  final ty = (fy - y0).clamp(0.0, 1.0);
  final a = (y0 * gw + x0) * 4, b = (y0 * gw + x1) * 4;
  final c = (y1 * gw + x0) * 4, d = (y1 * gw + x1) * 4;
  for (var k = 0; k < 4; k++) {
    out[k] =
        (grid[a + k] * (1 - tx) + grid[b + k] * tx) * (1 - ty) +
        (grid[c + k] * (1 - tx) + grid[d + k] * tx) * ty;
  }
}

int _mix(int original, double fill, double a) =>
    (original * (1 - a) + fill.clamp(0, 255) * a).round().clamp(0, 255);

/// [-1, 1] の三角分布に近い決定的な雑音。座標と形で決まり、再実行で変わらない。
double _noise(int x, int y, int seed) {
  var h = (x * 374761393 + y * 668265263 + seed * 2246822519) & 0x7fffffff;
  h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
  final a = (h & 0xffff) / 65535;
  final b = ((h >> 15) & 0xffff) / 65535;
  return a + b - 1;
}

/// 分離可能な移動平均。端は範囲内の画素だけで平均する。
void _boxBlur(Float64List data, int w, int h, int stride, int radius) {
  final line = Float64List(math.max(w, h));
  for (var c = 0; c < stride; c++) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        line[x] = data[(y * w + x) * stride + c];
      }
      _blurLine(line, w, radius, (x, v) => data[(y * w + x) * stride + c] = v);
    }
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y++) {
        line[y] = data[(y * w + x) * stride + c];
      }
      _blurLine(line, h, radius, (y, v) => data[(y * w + x) * stride + c] = v);
    }
  }
}

void _boxBlur32(Float32List data, int w, int h, int radius) {
  final line = Float64List(math.max(w, h));
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      line[x] = data[y * w + x];
    }
    _blurLine(line, w, radius, (x, v) => data[y * w + x] = v);
  }
  for (var x = 0; x < w; x++) {
    for (var y = 0; y < h; y++) {
      line[y] = data[y * w + x];
    }
    _blurLine(line, h, radius, (y, v) => data[y * w + x] = v);
  }
}

void _blurLine(
  Float64List line,
  int n,
  int radius,
  void Function(int, double) write,
) {
  if (radius <= 0 || n == 1) {
    for (var i = 0; i < n; i++) {
      write(i, line[i]);
    }
    return;
  }
  var sum = 0.0;
  var count = 0;
  final hi = math.min(n - 1, radius);
  for (var i = 0; i <= hi; i++) {
    sum += line[i];
    count++;
  }
  for (var i = 0; i < n; i++) {
    write(i, sum / count);
    final add = i + radius + 1;
    final drop = i - radius;
    if (add < n) {
      sum += line[add];
      count++;
    }
    if (drop >= 0) {
      sum -= line[drop];
      count--;
    }
  }
}

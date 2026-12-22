import 'dart:typed_data';

import 'package:camereon/core/photo/stamp_image.dart';
import 'package:camereon/services/flutter_stamp_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

int alphaAt(StampImage stamp, int x, int y) =>
    stamp.rgba[(y * stamp.side + x) * 4 + 3];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const renderer = FlutterStampRenderer(emojiSide: 64, photoSide: 48);

  test('絵文字を正方形の真ん中に、ほぼいっぱいの大きさで描く', () async {
    final stamp = await renderer.emoji('😀');
    addTearDown(stamp.dispose);
    expect(stamp.side, 64);
    expect(stamp.rgba, hasLength(64 * 64 * 4));
    expect((stamp.image.width, stamp.image.height), (64, 64));
    expect(stamp.emoji, '😀');
    var left = 64, top = 64, right = -1, bottom = -1;
    for (var y = 0; y < 64; y++) {
      for (var x = 0; x < 64; x++) {
        if (alphaAt(stamp, x, y) == 0) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    // フォントの行の高さに左右されず、字形そのものが中央にそろう
    expect((left + right) / 2, closeTo(31.5, 1.5));
    expect((top + bottom) / 2, closeTo(31.5, 1.5));
    expect(right - left, greaterThan(52));
    expect(alphaAt(stamp, 0, 0), 0);
  });

  test('写真は中央を丸く切り抜き、短い辺に合わせて縮める', () async {
    final image = img.Image(width: 120, height: 80);
    img.fill(image, color: img.ColorRgb8(240, 10, 10));
    final stamp = await renderer.photo(img.encodePng(image));
    expect(stamp, isNotNull);
    addTearDown(stamp!.dispose);
    expect(stamp.side, 48);
    expect(stamp.emoji, isNull);
    final centre = (24 * 48 + 24) * 4;
    expect(stamp.rgba.sublist(centre, centre + 4), [240, 10, 10, 255]);
    expect(alphaAt(stamp, 0, 0), 0, reason: '丸の外は透明');
    expect(alphaAt(stamp, 47, 47), 0);
  });

  test('パノラマ写真では長い辺にも上限を設ける', () async {
    final image = img.Image(width: 960, height: 120);
    final stamp = await renderer.photo(img.encodePng(image));
    addTearDown(() => stamp?.dispose());
    expect(stamp?.side, 24);
  });

  test('小さな写真は引き伸ばさない', () async {
    final image = img.Image(width: 20, height: 30);
    img.fill(image, color: img.ColorRgb8(0, 200, 0));
    final stamp = await renderer.photo(img.encodeJpg(image));
    addTearDown(() => stamp?.dispose());
    expect(stamp?.side, 20);
  });

  test('読めない画像は null', () async {
    expect(await renderer.photo(Uint8List(0)), isNull);
    expect(await renderer.photo(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });
}

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camereon/core/photo/stamp_image.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/image_photo_processor.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_processing_exception.dart';
import 'package:camereon/core/photo/src/photo_processing_worker.dart';
import 'package:camereon/core/photo/src/stamp_fill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../support/stamp_images.dart';

/// 一色の [side]×[side] の画像。
Uint8List solid(int side, int r, int g, int b, int a) => Uint8List.fromList([
  for (var i = 0; i < side * side; i++) ...[r, g, b, a],
]);

PixelStamp pixelStampOf(
  double left,
  double top,
  double size,
  Uint8List rgba,
  int side,
) => (left: left, top: top, size: size, rgba: rgba, side: side);

/// 灰色の RGB 画像。
Uint8List gray(int width, int height) =>
    Uint8List(width * height * 3)..fillRange(0, width * height * 3, 128);

List<int> at(Uint8List pixels, int width, int x, int y) {
  final i = (y * width + x) * 3;
  return pixels.sublist(i, i + 3);
}

/// 隠す楕円の内側に元の顔の代わりの白い四角を置いた、まわりが青い写真。
SourcePhoto photoWithFace() {
  final image = img.Image(width: 120, height: 80);
  img.fill(image, color: img.ColorRgb8(30, 90, 200));
  img.fillRect(
    image,
    x1: 48,
    y1: 28,
    x2: 72,
    y2: 52,
    color: img.ColorRgb8(255, 255, 255),
  );
  return SourcePhoto(bytes: img.encodePng(image), width: 120, height: 80);
}

void main() {
  group('stampRect', () {
    test('隠す楕円をはみ出さずに覆う正方形を、顔の中心に置く', () {
      final face = HideRegion.ellipse(
        const ui.Rect.fromLTRB(80, 20, 120, 80),
        imageWidth: 200,
        imageHeight: 100,
      )!;
      final rect = stampRect(face);
      expect(rect.center, face.toRect().center);
      expect(rect.width, rect.height);
      expect(rect.width, greaterThanOrEqualTo(60));
    });
  });

  test('斜めの文字に重ねる画像は行の幅に収まる', () {
    final region = HideRegion.polygon(
      const [
        ui.Offset(20, 10),
        ui.Offset(140, 58),
        ui.Offset(134, 73),
        ui.Offset(14, 25),
      ],
      imageWidth: 200,
      imageHeight: 100,
    )!;
    final stamp = testStamp();
    addTearDown(stamp.dispose);
    final rect = PlacedStamp(stamp, region, text: true).rect;
    expect(rect.center, region.toRect().center);
    // 上辺の傾きは 0.4。右上の角が帯の上辺にちょうど触れる。
    expect(rect.top, closeTo(10 + .4 * (rect.right - 20), .001));
    expect(rect.bottom, closeTo(25 + .4 * (rect.left - 14), .001));
  });

  group('paintStamps', () {
    test('不透明な画像は正方形の内側だけを塗り替える', () {
      final pixels = gray(20, 20);
      paintStamps(pixels, 20, 20, 3, [
        pixelStampOf(5, 5, 10, solid(2, 255, 0, 0, 255), 2),
      ]);
      expect(at(pixels, 20, 10, 10), [255, 0, 0]);
      expect(at(pixels, 20, 5, 5), [255, 0, 0]);
      expect(at(pixels, 20, 14, 14), [255, 0, 0]);
      expect(at(pixels, 20, 4, 10), [128, 128, 128]);
      expect(at(pixels, 20, 15, 10), [128, 128, 128]);
    });

    test('拡大した画像の左上に隣の画素の色が混ざらない', () {
      final pixels = gray(10, 10);
      final stamp = solid(2, 255, 0, 0, 255)..fillRange(0, 4, 0);
      paintStamps(pixels, 10, 10, 3, [pixelStampOf(0, 0, 10, stamp, 2)]);
      expect(at(pixels, 10, 0, 0), [128, 128, 128]);
    });

    test('透明な部分は下の画素を残し、半透明は混ぜる', () {
      final pixels = gray(10, 10);
      paintStamps(pixels, 10, 10, 3, [
        pixelStampOf(0, 0, 5, solid(1, 255, 0, 0, 0), 1),
        pixelStampOf(5, 5, 5, solid(1, 0, 0, 0, 128), 1),
      ]);
      expect(at(pixels, 10, 2, 2), [128, 128, 128]);
      final mixed = at(pixels, 10, 7, 7);
      expect(mixed[0], closeTo(64, 1));
    });

    test('写真の外にはみ出した分は描かない', () {
      final pixels = gray(10, 10);
      paintStamps(pixels, 10, 10, 3, [
        pixelStampOf(-5, -5, 10, solid(2, 0, 255, 0, 255), 2),
        pixelStampOf(8, 8, 10, solid(2, 0, 0, 255, 255), 2),
      ]);
      expect(at(pixels, 10, 0, 0), [0, 255, 0]);
      expect(at(pixels, 10, 9, 9), [0, 0, 255]);
      expect(at(pixels, 10, 6, 6), [128, 128, 128]);
    });

    test('大きさの合わない画像は不正とする', () {
      expect(
        isValidStamp(pixelStampOf(0, 0, 5, solid(2, 0, 0, 0, 255), 3)),
        isFalse,
      );
      expect(
        isValidStamp(pixelStampOf(0, 0, 0, solid(1, 0, 0, 0, 255), 1)),
        isFalse,
      );
      expect(
        isValidStamp(pixelStampOf(double.nan, 0, 5, solid(1, 0, 0, 0, 255), 1)),
        isFalse,
      );
      expect(
        isValidStamp(pixelStampOf(0, 0, 5, solid(1, 0, 0, 0, 255), 1)),
        isTrue,
      );
    });
  });

  group('redact with stamps', () {
    final face = HideRegion.ellipse(
      const ui.Rect.fromLTRB(40, 20, 80, 60),
      imageWidth: 120,
      imageHeight: 80,
    )!;

    test('透明な画像を重ねても、見えるのは元の顔ではなくすりガラス', () {
      final photo = photoWithFace();
      final result = redactPixels(
        Uint8List.fromList(photo.bytes),
        120,
        80,
        [pixelShape(face)],
        25000000,
        [pixelStampOf(35, 15, 50, solid(4, 255, 0, 0, 0), 4)],
      );
      final saved = img.decodeJpg(result.bytes)!;
      final centre = saved.getPixel(60, 40);
      // 白い顔は消え、まわりの青からできたすりガラスになっている
      expect(centre.r, lessThan(150));
      expect(centre.b, greaterThan(150));
    });

    test('消しゴムの後も透明な画像の下には元の顔が残らない', () async {
      final stamp = testStamp()..rgba.fillRange(0, 16, 0);
      addTearDown(stamp.dispose);
      final erased = HideRegion.stroke(
        [const ui.Offset(60, 40)],
        10,
        imageWidth: 120,
        imageHeight: 80,
        reveal: true,
      )!;
      final jpeg = await ImagePhotoProcessor().redact(
        photoWithFace(),
        [face, erased],
        stamps: [PlacedStamp(stamp, face)],
      );
      final centre = img.decodeJpg(jpeg.bytes)!.getPixel(60, 40);
      expect(centre.r, lessThan(150));
      expect(centre.b, greaterThan(150));
    });

    test('不透明な画像は隠した顔の上に描かれて保存される', () async {
      final photo = photoWithFace();
      final stamp = testStamp(side: 4, red: 250);
      addTearDown(stamp.dispose);
      final jpeg = await ImagePhotoProcessor().redact(
        photo,
        [face],
        stamps: [PlacedStamp(stamp, face)],
      );
      final saved = img.decodeJpg(jpeg.bytes)!;
      final centre = saved.getPixel(60, 40);
      expect(centre.r, greaterThan(200));
      expect(centre.g, lessThan(60));
      expect(centre.b, lessThan(60));
      final outside = saved.getPixel(5, 5);
      expect(outside.b, greaterThan(150), reason: '顔の外は元の写真のまま');
    });

    test('壊れた画像は黙って省かず、加工の失敗にする', () {
      final photo = photoWithFace();
      expect(
        () => redactPixels(
          Uint8List.fromList(photo.bytes),
          120,
          80,
          [pixelShape(face)],
          25000000,
          [pixelStampOf(35, 15, 50, Uint8List(3), 4)],
        ),
        throwsA(
          isA<PhotoProcessingException>().having(
            (e) => e.reason,
            'reason',
            PhotoProcessingFailure.invalidRegion,
          ),
        ),
      );
    });
  });
}

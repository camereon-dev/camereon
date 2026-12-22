import 'package:camereon/core/analysis/shadow_boost.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/services/face_detector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一色の RGBA 画素。
RawPixels solid(int value, {int width = 40, int height = 40}) => RawPixels(
  Uint8List.fromList([
    for (var i = 0; i < width * height; i++) ...[value, value, value, 255],
  ]),
  width,
  height,
);

HideRegion box(double l, double t, double r, double b) => HideRegion.fromRect(
  Rect.fromLTRB(l, t, r, b),
  imageWidth: 100,
  imageHeight: 100,
)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('暗い部分の割合を数える', () {
    expect(darkShare(solid(20)), 1);
    expect(darkShare(solid(200)), 0);
  });

  test('暗いところの差を大きく広げ、透明度は変えない', () {
    final boosted = brightenShadows(
      RawPixels(Uint8List.fromList([15, 15, 15, 255, 45, 45, 45, 128]), 2, 1),
    );
    expect(boosted.bytes[0], greaterThan(50));
    expect(boosted.bytes[4], greaterThan(120));
    // 画面の黒（15）とうっすら写った顔（45）の差が数倍に広がる
    expect(boosted.bytes[4] - boosted.bytes[0], greaterThan(60));
    expect(boosted.bytes[7], 128);
    expect((boosted.width, boosted.height), (2, 1));
  });

  test('元の画素で見つけた顔と重なるものは足さない', () {
    final known = [box(10, 10, 40, 40)];
    final found = [box(12, 12, 42, 42), box(60, 10, 90, 40)];
    expect(newFaces(found, known, (r) => r), [found[1]]);
  });

  group('PlatformFaceDetector', () {
    late List<Uint8List> sent;
    late List<List<List<int>>> answers;

    setUp(() {
      sent = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformFaceDetector.defaultChannel, (
            call,
          ) async {
            sent.add((call.arguments as Map)['bytes'] as Uint8List);
            return {
              'width': 40,
              'height': 40,
              'faces': answers[sent.length - 1],
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              PlatformFaceDetector.defaultChannel,
              null,
            ),
      );
    });

    Future<List<HideRegion>> detect(RawPixels pixels) async => [
      for (final f in await PlatformFaceDetector(
        pixels: (_) async => pixels,
      ).detect(SourcePhoto(bytes: Uint8List(0), width: 40, height: 40)))
        f.region,
    ];

    test('暗い写真は持ち上げた画素でも探し、反射の顔を足す', () async {
      answers = [
        [],
        [
          [5, 5, 20, 20],
        ],
      ];
      final faces = await detect(solid(15));
      expect(sent, hasLength(2));
      expect(sent[1][0], greaterThan(sent[0][0]), reason: '2回目は明るくした画素');
      expect(faces, hasLength(1));
    });

    test('両方で見つけた顔は1つにまとめる', () async {
      answers = [
        [
          [5, 5, 20, 20],
        ],
        [
          [6, 6, 21, 21],
          [25, 5, 38, 20],
        ],
      ];
      final faces = await detect(solid(15));
      expect(faces, hasLength(2));
    });

    test('明るい写真は1回だけ探す', () async {
      answers = [
        [
          [5, 5, 20, 20],
        ],
      ];
      expect(await detect(solid(200)), hasLength(1));
      expect(sent, hasLength(1));
    });
  });
}

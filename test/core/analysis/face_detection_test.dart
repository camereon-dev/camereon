import 'dart:math' as math;

import 'package:camereon/core/analysis/face_region.dart';
import 'package:camereon/services/face_detector.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'actual resized dimensions restore axes independently and clamp margin',
    () {
      final region = restoreFaceRegion(
        const Rect.fromLTRB(10, 20, 40, 60),
        sourceWidth: 301,
        sourceHeight: 599,
        inputWidth: 100,
        inputHeight: 200,
        margin: 0,
      )!;
      expect(
        [region.left, region.top, region.right, region.bottom],
        [30, 59, 121, 180],
      );
      final edge = restoreFaceRegion(
        const Rect.fromLTRB(0, 0, 100, 200),
        sourceWidth: 301,
        sourceHeight: 599,
        inputWidth: 100,
        inputHeight: 200,
      )!;
      expect([edge.left, edge.top, edge.right, edge.bottom], [0, 0, 301, 599]);
      expect(
        restoreFaceRegion(
          const Rect.fromLTRB(5, 5, 4, 4),
          sourceWidth: 10,
          sourceHeight: 10,
          inputWidth: 10,
          inputHeight: 10,
        ),
        isNull,
      );
    },
  );
  test('channel returns candidates without any model store', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformFaceDetector.defaultChannel, (
          call,
        ) async {
          expect(call.method, 'detect');
          // The shared analysis pixels go out, not the encoded photo.
          final args = call.arguments as Map;
          expect((args['width'], args['height']), (50, 100));
          expect((args['bytes'] as Uint8List).length, 50 * 100 * 4);
          return {
            'width': 100,
            'height': 200,
            'faces': [
              [10, 20, 40, 60],
            ],
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformFaceDetector.defaultChannel, null),
    );
    final faces = await PlatformFaceDetector(
      pixels: (_) async => RawPixels(Uint8List(50 * 100 * 4), 50, 100),
    ).detect(SourcePhoto(bytes: Uint8List(0), width: 300, height: 600));
    expect(faces.single.id, 'face-0');
    expect(faces.single.region.left, 21);
  });

  test('a face cut by the edge keeps its size instead of a small oval', () {
    // Half of the face is off the left edge of a 100x100 photo.
    final region = restoreFaceRegion(
      const Rect.fromLTRB(-40, 20, 40, 80),
      sourceWidth: 100,
      sourceHeight: 100,
      inputWidth: 100,
      inputHeight: 100,
      margin: 0,
    )!;
    expect(region.shape, HideShape.polygon);
    // The cut side runs along the edge for the face's full chord, and the
    // visible half reaches as far as the face does.
    expect(region.left, 0);
    expect(region.right, 40);
    expect(region.top, 20);
    expect(region.bottom, 80);
    expect(region.contains(const Offset(1, 50)), isTrue);
    expect(region.contains(const Offset(1, 25)), isTrue);
    // Not a full oval squeezed into 0..40, which would miss the edge.
    expect(region.contains(const Offset(39, 50)), isTrue);
  });

  test('a face fully inside the photo stays an oval', () {
    final region = restoreFaceRegion(
      const Rect.fromLTRB(30, 30, 60, 70),
      sourceWidth: 100,
      sourceHeight: 100,
      inputWidth: 100,
      inputHeight: 100,
    )!;
    expect(region.shape, HideShape.ellipse);
  });

  test('a face outline becomes a widened polygon in source pixels', () {
    // A diamond-like outline around (50, 50) in a half-size input.
    final contour = [
      for (var i = 0; i < 12; i++)
        Offset(25, 25) +
            Offset(
                  math.cos(2 * math.pi * i / 12),
                  math.sin(2 * math.pi * i / 12),
                ) *
                10,
    ];
    final region = restoreFaceRegion(
      const Rect.fromLTRB(15, 15, 35, 35),
      contour: contour,
      sourceWidth: 100,
      sourceHeight: 100,
      inputWidth: 50,
      inputHeight: 50,
    )!;
    expect(region.shape, HideShape.polygon);
    // Radius 10 input px -> 20 source px, widened by 15%.
    expect(region.left, closeTo(50 - 23, 1));
    expect(region.right, closeTo(50 + 23, 1));
    // An outline reaching past the edge is cut there.
    final cut = restoreFaceRegion(
      const Rect.fromLTRB(-5, 15, 15, 35),
      contour: [for (final p in contour) p - const Offset(25, 0)],
      sourceWidth: 100,
      sourceHeight: 100,
      inputWidth: 50,
      inputHeight: 50,
    )!;
    expect(cut.left, 0);
    expect(cut.contains(const Offset(1, 50)), isTrue);
  });

  test('clipping keeps the true crossing points on the edge', () {
    final clipped = clipPolygonToRect(const [
      Offset(-10, 0),
      Offset(10, 0),
      Offset(10, 20),
      Offset(-10, 20),
    ], const Rect.fromLTWH(0, 0, 100, 100));
    expect(clipped, const [
      Offset(0, 0),
      Offset(10, 0),
      Offset(10, 20),
      Offset(0, 20),
    ]);
  });

  test('channel accepts bounds with an outline', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformFaceDetector.defaultChannel, (
          call,
        ) async {
          return {
            'width': 100,
            'height': 100,
            'faces': [
              {
                'bounds': [40, 40, 60, 60],
                'contour': [
                  for (var i = 0; i < 12; i++) ...[
                    50 + 10 * math.cos(2 * math.pi * i / 12),
                    50 + 10 * math.sin(2 * math.pi * i / 12),
                  ],
                ],
              },
              {
                'bounds': [10, 10, 20, 20],
                'contour': null,
              },
            ],
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformFaceDetector.defaultChannel, null),
    );
    final faces = await PlatformFaceDetector(
      pixels: (_) async => RawPixels(Uint8List(100 * 100 * 4), 100, 100),
    ).detect(SourcePhoto(bytes: Uint8List(0), width: 100, height: 100));
    expect(faces.map((f) => f.region.shape), [
      HideShape.polygon,
      HideShape.ellipse,
    ]);
  });
}

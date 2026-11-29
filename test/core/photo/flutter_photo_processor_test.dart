import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:camereon/core/photo/flutter_photo_processor.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/image_photo_processor.dart';
import 'package:camereon/core/photo/photo_processing_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../support/flutter_decoded_size.dart';
import '../../support/photo_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final processor = FlutterPhotoProcessor();

  for (var orientation = 1; orientation <= 8; orientation++) {
    test(
      'device JPEG orientation $orientation matches analysis and exports clean pixels',
      () async {
        final input = metadataJpeg(orientation: orientation);
        final source = await processor.normalize(input);
        final analysis = await flutterDecodedSize(input);
        expect(
          (source.width, source.height),
          (analysis.width, analysis.height),
        );
        expect((
          source.width,
          source.height,
        ), orientation >= 5 ? (32, 48) : (48, 32));
        expect(
          pngChunks(source.bytes),
          everyElement(isIn(['IHDR', 'sBIT', 'sRGB', 'IDAT', 'IEND'])),
        );
        expect(() => source.bytes[0] = 0, throwsUnsupportedError);
        final jpeg = await processor.redact(source, [
          HideRegion.fromRect(
            const Rect.fromLTRB(0, 0, 16, 16),
            imageWidth: source.width,
            imageHeight: source.height,
          )!,
        ]);
        final pixels = img.decodeJpg(jpeg.bytes)!;
        // Frosted from the neighbouring blocks: not black, not the original.
        final hidden = pixels.getPixel(8, 8);
        final was = img.decodePng(source.bytes)!.getPixel(8, 8);
        expect(hidden.luminance, greaterThan(20));
        expect(
          (hidden.r - was.r).abs() + (hidden.g - was.g).abs(),
          greaterThan(80),
        );
        expect(pixels.exif.isEmpty, isTrue);
        expect(pixels.exif.thumbnailData, isNull);
        expect(
          jpegSegments(jpeg.bytes).map((s) => s.marker),
          everyElement(isIn([0xe0, 0xdb, 0xc0, 0xc4, 0xda])),
        );
      },
    );
  }

  test(
    'platform-readable JPEG with repeated camera EXIF can be edited',
    () async {
      final image = colorGrid();
      image.exif.imageIfd.orientation = 6;
      final jpeg = img.encodeJpg(image);
      final exif = jpegSegments(jpeg).firstWhere((s) => s.marker == 0xe1);
      final input = Uint8List.fromList([
        ...jpeg.take(2),
        ...segment(0xe1, exif.data),
        ...jpeg.skip(2),
      ]);
      await expectLater(
        ImagePhotoProcessor().normalize(input),
        throwsA(isA<PhotoProcessingException>()),
      );
      final source = await processor.normalize(input);
      final analysis = await flutterDecodedSize(input);
      expect((source.width, source.height), (analysis.width, analysis.height));
      expect((source.width, source.height), (32, 48));
      expect(
        pngChunks(source.bytes),
        everyElement(isIn(['IHDR', 'sBIT', 'sRGB', 'IDAT', 'IEND'])),
      );
    },
  );

  test('invalid input and pixel/byte limits still fail safely', () async {
    final input = img.encodePng(colorGrid());
    for (final attempt in [
      () => processor.normalize(Uint8List(0)),
      () => processor.normalize(Uint8List.fromList([1, 2, 3])),
      () => FlutterPhotoProcessor(maxPixels: 100).normalize(input),
      () => FlutterPhotoProcessor(maxInputBytes: 10).normalize(input),
    ]) {
      await expectLater(attempt(), throwsA(isA<PhotoProcessingException>()));
    }
  });

  group('plain PNGs are used as is', () {
    img.Image picture() {
      final image = img.Image(width: 40, height: 30);
      img.fill(image, color: img.ColorRgb8(10, 120, 200));
      return image;
    }

    test('a PNG without metadata skips decoding and re-encoding', () async {
      final png = Uint8List.fromList(img.encodePng(picture()));
      expect(isPlainPng(png), isTrue);
      final source = await processor.normalize(png);
      expect(source.bytes, png);
      expect((source.width, source.height), (40, 30));
      expect(() => source.bytes[0] = 0, throwsUnsupportedError);
    });

    test('a PNG with text metadata is re-encoded without it', () async {
      final image = picture()..addTextData({'Location': '35.6,139.7'});
      final png = Uint8List.fromList(img.encodePng(image));
      expect(pngChunks(png), contains('tEXt'));
      expect(isPlainPng(png), isFalse);
      final source = await processor.normalize(png);
      expect(pngChunks(source.bytes), isNot(contains('tEXt')));
      expect((source.width, source.height), (40, 30));
    });

    test('truncated or foreign data is not plain', () {
      final png = Uint8List.fromList(img.encodePng(picture()));
      expect(
        isPlainPng(Uint8List.sublistView(png, 0, png.length - 4)),
        isFalse,
      );
      expect(isPlainPng(metadataJpeg(orientation: 1)), isFalse);
      expect(isPlainPng(Uint8List(0)), isFalse);
    });
  });
}

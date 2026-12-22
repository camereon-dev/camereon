import 'dart:typed_data';

import 'package:camereon/core/photo/stamp_image.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_processing_exception.dart';
import 'package:camereon/core/photo/photo_processor.dart';
import 'package:camereon/usecases/load_photo.dart';
import 'package:flutter_test/flutter_test.dart';

class _Processor implements PhotoProcessor {
  Object? error;

  @override
  Future<SourcePhoto> normalize(Uint8List bytes) async {
    if (error case final error?) throw error;
    return SourcePhoto(bytes: bytes, width: 2, height: 1);
  }

  @override
  Future<RedactedJpeg> redact(
    SourcePhoto photo,
    List<HideRegion> regions, {
    List<PlacedStamp> stamps = const [],
  }) => throw UnimplementedError();
}

void main() {
  final processor = _Processor();
  final load = LoadPhoto(processor);
  Future<Uint8List> bytes() async => Uint8List.fromList([1, 2]);

  test('a readable photo is normalized', () async {
    processor.error = null;
    final result = await load(bytes);
    expect(result, isA<PhotoLoaded>());
    expect((result as PhotoLoaded).photo.width, 2);
  });

  test(
    'tells a photo that is too large from one that cannot be read',
    () async {
      processor.error = const PhotoProcessingException(
        PhotoProcessingFailure.imageTooLarge,
      );
      expect(
        (await load(bytes) as PhotoLoadFailed).reason,
        LoadFailure.tooLarge,
      );
      processor.error = const PhotoProcessingException(
        PhotoProcessingFailure.invalidImage,
      );
      expect(
        (await load(bytes) as PhotoLoadFailed).reason,
        LoadFailure.unreadable,
      );
      processor.error = null;
      expect(
        (await load(
          () async => throw StateError('gone'),
        ) as PhotoLoadFailed).reason,
        LoadFailure.unreadable,
      );
    },
  );
}

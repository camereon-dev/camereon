import 'dart:ui';

import 'package:camereon/core/photo/face_stamp.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_saver.dart';
import 'package:camereon/usecases/save_redacted_photo.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/face_stamps.dart';
import '../support/photo_editor.dart';

class _ThrowingSaver implements PhotoSaver {
  @override
  Future<SaveResult> save(jpeg) => throw StateError('platform');
}

void main() {
  late FakeProcessor processor;
  late FakeSaver saver;
  final regions = [
    HideRegion.fromRect(
      const Rect.fromLTRB(10, 10, 50, 30),
      imageWidth: 200,
      imageHeight: 100,
    )!,
  ];

  setUp(() {
    processor = FakeProcessor(200, 100);
    saver = FakeSaver();
  });

  test('saves only the redacted photo, with the given masks', () async {
    final (:outcome, :jpeg) = await SaveRedactedPhoto(processor, saver)(
      processor.source,
      regions,
    );
    expect(outcome, SaveOutcome.saved);
    expect(jpeg, same(processor.jpeg));
    expect(saver.received, same(processor.jpeg));
    expect(processor.received, regions);
  });

  test('顔に重ねる画像も一緒に焼き込む', () async {
    final stamp = testStamp();
    addTearDown(stamp.dispose);
    final placed = [PlacedStamp(stamp, const Rect.fromLTWH(5, 5, 50, 50))];
    final (:outcome, jpeg: _) = await SaveRedactedPhoto(processor, saver)(
      processor.source,
      regions,
      stamps: placed,
    );
    expect(outcome, SaveOutcome.saved);
    expect(processor.received, regions);
    expect(processor.receivedStamps, placed);
  });

  test('reports why a save failed, and returns no photo', () async {
    processor.fail = true;
    var result = await SaveRedactedPhoto(processor, saver)(
      processor.source,
      regions,
    );
    expect(result, (outcome: SaveOutcome.processingFailed, jpeg: null));
    expect(saver.calls, 0, reason: 'nothing unredacted reaches the library');

    processor.fail = false;
    saver.result = const SaveFailed(SaveFailureReason.permissionDenied);
    result = await SaveRedactedPhoto(processor, saver)(
      processor.source,
      regions,
    );
    expect(result, (outcome: SaveOutcome.permissionDenied, jpeg: null));

    result = await SaveRedactedPhoto(processor, _ThrowingSaver())(
      processor.source,
      regions,
    );
    expect(result, (outcome: SaveOutcome.failed, jpeg: null));
  });
}

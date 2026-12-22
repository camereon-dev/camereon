import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/detection/text_region.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/features/editor/detection_session.dart';
import 'package:flutter_test/flutter_test.dart';

final photo = SourcePhoto(bytes: Uint8List(0), width: 200, height: 100);

HideRegion box(Rect r) =>
    HideRegion.fromRect(r, imageWidth: 200, imageHeight: 100)!;

class Faces implements PhotoFaceDetector {
  final List<FaceCandidate> found = [];
  int calls = 0;
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async {
    calls++;
    return found;
  }
}

class Texts implements RegionDetector {
  final List<RegionCandidate> found = [];
  bool partial = false;
  int calls = 0;
  @override
  Future<RegionDetection> detect(SourcePhoto source) async {
    calls++;
    return RegionDetection(candidates: List.of(found), partial: partial);
  }
}

void main() {
  test('外接矩形の重なりが7割を超える斜めの別行を落とさず、再検出で重ねない', () async {
    final texts = Texts()..partial = true;
    for (final y in [0.0, 15.0]) {
      final region = textRegion(
        [
          for (var i = 0; i < 18; i++)
            Rect.fromLTWH(10 + i * 10, y + i * 4, 8, 8),
        ],
        200,
        100,
      )!;
      texts.found.add(
        RegionCandidate(kind: CandidateKind.email, region: region),
      );
    }
    final found = <RegionCandidate>[];
    final session = DetectionSession(
      faceDetector: Faces(),
      textDetector: texts,
      onFound: found.addAll,
    );
    addTearDown(session.dispose);
    session.start(photo, active: true);
    await pumpEventQueue();
    expect(found, texts.found);
    session.retry(photo);
    await pumpEventQueue();
    expect(found, texts.found);
  });

  test('starts both detectors once, after the app is active', () async {
    final faces = Faces();
    final texts = Texts();
    final session = DetectionSession(
      faceDetector: faces,
      textDetector: texts,
      onFound: (_) {},
    );
    addTearDown(session.dispose);
    session.start(photo, active: false);
    expect((faces.calls, texts.calls), (0, 0));
    session.start(photo, active: true);
    session.start(photo, active: true);
    await pumpEventQueue();
    expect((faces.calls, texts.calls), (1, 1));
    expect(session.scanning, isFalse);
  });

  test(
    'reports each new frame once; a retry finding it again is ignored',
    () async {
      final faces = Faces()
        ..found.add(
          FaceCandidate('a', box(const Rect.fromLTRB(100, 10, 150, 60))),
        );
      final texts = Texts()
        ..partial = true
        ..found.add(
          RegionCandidate(
            kind: CandidateKind.address,
            region: box(const Rect.fromLTRB(10, 10, 80, 30)),
          ),
        );
      final found = <CandidateKind>[];
      final session = DetectionSession(
        faceDetector: faces,
        textDetector: texts,
        onFound: (batch) => found.addAll(batch.map((c) => c.kind)),
      );
      addTearDown(session.dispose);
      session.start(photo, active: true);
      await pumpEventQueue();
      expect(
        found,
        unorderedEquals([CandidateKind.face, CandidateKind.address]),
      );
      expect(session.incomplete, isTrue);
      expect(session.canRetry, isTrue);
      // 同じ住所の位置が少し変わっても選択を戻さない。
      texts
        ..partial = false
        ..found.replaceRange(0, 1, [
          RegionCandidate(
            kind: CandidateKind.address,
            region: box(const Rect.fromLTRB(11, 10, 81, 30)),
          ),
        ]);
      session.retry(photo);
      await pumpEventQueue();
      expect(found.length, 2);
      expect(session.candidates.length, 2);
      expect(session.incomplete, isFalse);
    },
  );

  test('seeded frames count as found and other kinds are ignored', () async {
    final seeded = RegionCandidate(
      kind: CandidateKind.address,
      region: box(const Rect.fromLTRB(10, 10, 80, 30)),
    );
    final texts = Texts()
      ..found.addAll([
        RegionCandidate(kind: CandidateKind.address, region: seeded.region),
        RegionCandidate(
          kind: CandidateKind.face,
          region: box(const Rect.fromLTRB(100, 10, 150, 60)),
        ),
      ]);
    final found = <RegionCandidate>[];
    final session = DetectionSession(
      faceDetector: Faces(),
      textDetector: texts,
      onFound: found.addAll,
    )..seed([seeded]);
    addTearDown(session.dispose);
    session.start(photo, active: true);
    await pumpEventQueue();
    expect(found, isEmpty);
    expect(session.candidates, [seeded]);
  });

  test(
    'an interrupted face call finishes natively before it can be retried',
    () async {
      final faces = _PendingFaces();
      final session = DetectionSession(
        faceDetector: faces,
        textDetector: Texts(),
        onFound: (_) => fail('the late result must be dropped'),
      );
      addTearDown(session.dispose);
      session.start(photo, active: true);
      await pumpEventQueue();
      session.pause();
      expect(session.incomplete, isTrue);
      expect(session.canRetry, isFalse);
      session.retry(photo);
      expect(faces.calls, 1);

      faces.pending.complete([
        FaceCandidate('late', box(const Rect.fromLTRB(10, 10, 50, 50))),
      ]);
      await pumpEventQueue();
      expect(session.candidates, isEmpty);
      expect(session.canRetry, isTrue);
    },
  );

  test('a retried face call that succeeds completes the scan', () async {
    final faces = _PendingFaces();
    final found = <RegionCandidate>[];
    final session = DetectionSession(
      faceDetector: faces,
      textDetector: Texts(),
      onFound: found.addAll,
    );
    addTearDown(session.dispose);
    session.start(photo, active: false);
    expect(session.incomplete, isTrue);
    session.start(photo, active: true);
    faces.pending.completeError(StateError('native failure'));
    await pumpEventQueue();
    expect(session.canRetry, isTrue);

    faces.pending = Completer();
    session.retry(photo);
    expect(session.scanning, isTrue);
    faces.pending.complete([
      FaceCandidate('a', box(const Rect.fromLTRB(10, 10, 50, 50))),
    ]);
    await pumpEventQueue();
    expect(session.incomplete, isFalse);
    expect(found.map((c) => c.kind), [CandidateKind.face]);
  });

  test('face detection stopped in the background restarts on return', () async {
    final faces = _PendingFaces();
    final session = DetectionSession(
      faceDetector: faces,
      textDetector: Texts(),
      onFound: (_) {},
    );
    addTearDown(session.dispose);
    session.start(photo, active: true);
    await pumpEventQueue();
    session.pause();
    faces.pending.complete([]);
    await pumpEventQueue();
    expect(session.incomplete, isTrue);

    faces.pending = Completer();
    session.start(photo, active: true);
    expect(faces.calls, 2);
    faces.pending.complete([]);
    await pumpEventQueue();
    expect(session.incomplete, isFalse);
  });

  test('returning before the stopped call ends restarts it after', () async {
    final faces = _PendingFaces();
    final session = DetectionSession(
      faceDetector: faces,
      textDetector: Texts(),
      onFound: (_) {},
    );
    addTearDown(session.dispose);
    session.start(photo, active: true);
    await pumpEventQueue();
    final stopped = faces.pending;
    session.pause();
    faces.pending = Completer();
    session.start(photo, active: true);
    expect(faces.calls, 1, reason: 'the native call is still running');
    stopped.complete([]);
    await pumpEventQueue();
    expect(faces.calls, 2);
    expect(session.scanning, isTrue);

    // 編集画面を閉じた後は再開しない。
    session.pause();
    final again = faces.pending;
    session.start(photo, active: true);
    session.cancel();
    again.complete([]);
    await pumpEventQueue();
    expect(faces.calls, 2);
  });

  test('a failed face call waits for the retry button', () async {
    final faces = _PendingFaces();
    final session = DetectionSession(
      faceDetector: faces,
      textDetector: Texts(),
      onFound: (_) {},
    );
    addTearDown(session.dispose);
    session.start(photo, active: true);
    faces.pending.completeError(StateError('native failure'));
    await pumpEventQueue();
    session.start(photo, active: true);
    expect(faces.calls, 1);
    expect(session.canRetry, isTrue);
  });

  test('a native error after dispose is ignored', () async {
    final faces = _PendingFaces();
    final session = DetectionSession(
      faceDetector: faces,
      textDetector: Texts(),
      onFound: (_) {},
    );
    session.start(photo, active: true);
    session.dispose();
    faces.pending.completeError(StateError('native failure'));
    await pumpEventQueue();
  });

  test('cancelling drops a late text result', () async {
    final pending = Completer<RegionDetection>();
    final session = DetectionSession(
      faceDetector: Faces(),
      textDetector: _Pending(pending),
      onFound: (_) => fail('nothing should be found'),
    );
    addTearDown(session.dispose);
    session.start(photo, active: true);
    session.cancel();
    pending.complete(
      RegionDetection(
        candidates: [
          RegionCandidate(
            kind: CandidateKind.address,
            region: box(const Rect.fromLTRB(10, 10, 80, 30)),
          ),
        ],
      ),
    );
    await pumpEventQueue();
    expect(session.candidates, isEmpty);
  });
}

class _PendingFaces implements PhotoFaceDetector {
  Completer<List<FaceCandidate>> pending = Completer();
  int calls = 0;
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) {
    calls++;
    return pending.future;
  }
}

class _Pending implements RegionDetector {
  _Pending(this.result);
  final Completer<RegionDetection> result;
  @override
  Future<RegionDetection> detect(SourcePhoto source) => result.future;
}

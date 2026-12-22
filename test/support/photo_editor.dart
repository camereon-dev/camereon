import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/stamp_image.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_processor.dart';
import 'package:camereon/core/photo/frosted_preview.dart';
import 'package:camereon/core/photo/photo_saver.dart';
import 'package:camereon/core/photo/photo_sharer.dart';
import 'package:camereon/features/editor/photo_editor_screen.dart';
import 'package:camereon/features/editor/widgets/candidate_overlay.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:camereon/services/app_services.dart';
import 'package:camereon/services/photo_picker_service.dart';

import 'app_scope.dart';
import 'stamp_images.dart';
import 'fake_services.dart';

class NoRegions implements RegionDetector {
  @override
  Future<RegionDetection> detect(SourcePhoto photo) async =>
      RegionDetection(candidates: const []);
}

class NoFaces implements PhotoFaceDetector {
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto photo) async => const [];
}

class FakeProcessor implements PhotoProcessor {
  FakeProcessor(int width, int height) {
    final image = img.Image(width: width, height: height);
    img.fill(image, color: img.ColorRgb8(220, 220, 220));
    source = SourcePhoto(
      bytes: img.encodePng(image),
      width: width,
      height: height,
    );
    jpeg = RedactedJpeg(
      bytes: img.encodeJpg(image),
      width: width,
      height: height,
    );
  }
  late SourcePhoto source;
  late RedactedJpeg jpeg;
  List<HideRegion>? received;
  List<PlacedStamp>? receivedStamps;
  bool fail = false;
  bool failLoad = false;
  Completer<RedactedJpeg>? pending;

  @override
  Future<SourcePhoto> normalize(Uint8List bytes) async {
    if (failLoad) throw StateError('load');
    return source;
  }

  @override
  Future<RedactedJpeg> redact(
    SourcePhoto photo,
    List<HideRegion> regions, {
    List<PlacedStamp> stamps = const [],
  }) async {
    expect(identical(photo, source), isTrue);
    received = List.of(regions);
    receivedStamps = List.of(stamps);
    if (fail) throw StateError('processing');
    return pending == null ? jpeg : pending!.future;
  }
}

class FakeSharer implements PhotoSharer {
  final shared = <RedactedJpeg>[];
  int opened = 0;
  bool result = true;
  @override
  Future<bool> share(RedactedJpeg jpeg) async {
    shared.add(jpeg);
    return result;
  }

  @override
  Future<bool> open() async {
    opened++;
    return result;
  }
}

class FakeSaver implements PhotoSaver {
  SaveResult result = const SaveSucceeded();
  int calls = 0;
  RedactedJpeg? received;
  Completer<SaveResult>? pending;
  @override
  Future<SaveResult> save(RedactedJpeg jpeg) async {
    calls++;
    received = jpeg;
    return pending == null ? result : pending!.future;
  }
}

SelectionPainter painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is CustomPaint && widget.painter is SelectionPainter,
              ),
            )
            .painter!
        as SelectionPainter;

class FakeDetector implements RegionDetector {
  int calls = 0;
  bool fail = false;
  bool truncated = false;
  bool partial = false;
  Completer<RegionDetection>? pending;
  final List<RegionCandidate> candidates = [];
  @override
  Future<RegionDetection> detect(SourcePhoto source) async {
    calls++;
    if (fail) throw const RegionDetectionException();
    return pending == null
        ? RegionDetection(
            candidates: candidates,
            truncated: truncated,
            partial: partial,
          )
        : pending!.future;
  }
}

HideRegion region(Rect r) =>
    HideRegion.fromRect(r, imageWidth: 200, imageHeight: 100)!;
RegionCandidate candidate(CandidateKind kind, Rect r) =>
    RegionCandidate(kind: kind, region: region(r));
CandidateOverlay overlay(WidgetTester tester) =>
    tester.widget<CandidateOverlay>(find.byType(CandidateOverlay));

/// Fakes for everything the editor reaches; nothing touches the platform.
AppServices editorServices(
  PhotoProcessor processor, {
  PhotoSaver? saver,
  PhotoFaceDetector? faces,
  PhotoSharer? sharer,
  RegionDetector? addresses,
  StampRenderer? stamps,
  PhotoPickerService? picker,
}) => AppServices(
  processor: processor,
  saver: saver ?? FakeSaver(),
  faces: faces ?? NoFaces(),
  sharer: sharer ?? FakeSharer(),
  textDetector: (_) => addresses ?? NoRegions(),
  previewer: FrostedPreviewer.none,
  stamps: stamps ?? FakeStamps(),
  picker: picker ?? FakePicker(),
);

Future<void> open(
  WidgetTester tester,
  FakeProcessor processor,
  FakeSaver saver, {
  PhotoFaceDetector? faces,
  PhotoSharer? sharer,
  bool settle = true,
  List<RegionCandidate> Function(SourcePhoto)? initialCandidates,
  RegionDetector? addresses,
  Set<CandidateKind>? autoHideKinds,
}) async {
  await tester.pumpWidget(
    withServices(
      MaterialApp(
        home: PhotoEditorScreen(
          photo: XFile.fromData(processor.source.bytes),
          initialCandidates: initialCandidates,
          autoHideKinds: autoHideKinds ?? const AppSettings().autoHideKinds,
        ),
      ),
      services: editorServices(
        processor,
        saver: saver,
        faces: faces,
        sharer: sharer,
        addresses: addresses,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
}

Future<void> tapText(WidgetTester tester, String label) async {
  final text = find.text(label);
  final target = text.evaluate().isNotEmpty ? text : find.byTooltip(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> tapPixel(
  WidgetTester tester,
  Offset point, {
  int width = 200,
  int height = 100,
}) async {
  final rect = tester.getRect(find.bySemanticsLabel('撮影した写真'));
  await tester.tapAt(
    rect.topLeft +
        Offset(point.dx / width * rect.width, point.dy / height * rect.height),
  );
  await tester.pumpAndSettle();
}

Finder kindChip(CandidateKind kind) =>
    find.byKey(ValueKey('kind-chip-${kind.name}'));

Future<void> tapKind(WidgetTester tester, CandidateKind kind) async {
  await tester.ensureVisible(kindChip(kind));
  await tester.tap(kindChip(kind));
  await tester.pumpAndSettle();
}

/// Drags one finger across the photo, in image pixels.
Future<void> paint(
  WidgetTester tester,
  List<Offset> points, {
  int width = 200,
  int height = 100,
}) async {
  final rect = tester.getRect(find.bySemanticsLabel('撮影した写真'));
  Offset screen(Offset p) =>
      rect.topLeft +
      Offset(p.dx / width * rect.width, p.dy / height * rect.height);
  final gesture = await tester.startGesture(screen(points.first));
  for (final p in points.skip(1)) {
    await gesture.moveTo(screen(p));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

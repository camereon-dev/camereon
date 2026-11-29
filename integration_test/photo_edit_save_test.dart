import 'dart:io';
import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camereon/app.dart';
import 'package:camereon/core/photo/android_photo_saver.dart';
import 'package:camereon/core/photo/flutter_photo_processor.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_saver.dart';
import 'package:camereon/features/camera/captured_photo_screen.dart';
import 'package:camereon/features/detection/candidate_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import '../test/support/photo_fixtures.dart';
import 'editor_support.dart';

class RecordingSaver implements PhotoSaver {
  final delegate = AndroidPhotoSaver();
  RedactedJpeg? saved;
  @override
  Future<SaveResult> save(RedactedJpeg jpeg) async {
    final result = await delegate.save(jpeg);
    if (result is SaveSucceeded) saved = jpeg;
    return result;
  }
}

class _UnavailableCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => const [];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'sample: open without camera, redact, confirm and save to Photos',
    (tester) async {
      final camera = CameraPlatform.instance;
      CameraPlatform.instance = _UnavailableCamera();
      addTearDown(() => CameraPlatform.instance = camera);
      await tester.pumpWidget(const CamereonApp());
      await tester.pumpAndSettle();
      expect(find.text('カメラが見つかりません'), findsOneWidget);
      await tester.tap(find.byTooltip('メニュー'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('サンプルで試す'));
      await tester.pumpAndSettle();
      final candidates = tester
          .widget<CandidateOverlay>(find.byType(CandidateOverlay))
          .candidates;
      expect(candidates.length, greaterThanOrEqualTo(2));
      await tapCandidate(tester, candidates[0]);
      await tapCandidate(tester, candidates[1]);
      await editorAction(tester, '取り消す');
      expect(
        tester
            .widget<CandidateOverlay>(find.byType(CandidateOverlay))
            .selectedCandidates
            .length,
        1,
      );
      await editorAction(tester, '保存前に確認');
      expect(find.bySemanticsLabel('保存する加工済み写真'), findsOneWidget);
      await tester.tap(find.text('写真に保存'));
      // Photos completion can arrive after Flutter animations settle.
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('写真を保存しました').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(find.text('写真を保存しました'), findsOneWidget);
      await tester.tap(find.text('もう一枚'));
      await tester.pumpAndSettle();
      // The saved, redacted photo now sits on the library button.
      expect(find.byKey(const ValueKey('library-thumbnail')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final repeatedExif in [false, true]) {
    testWidgets(
      '${repeatedExif ? 'camera metadata' : 'oriented photograph'}: edit, confirm, save JPEG, retake and clean up',
      (tester) async {
        final directory = await getTemporaryDirectory();
        final file = File('${directory.path}/CAP-integration.jpg');
        var bytes = metadataJpeg(orientation: 6);
        if (repeatedExif) {
          final image = colorGrid();
          image.exif.imageIfd.orientation = 6;
          final jpeg = img.encodeJpg(image);
          final exif = jpegSegments(jpeg).firstWhere((s) => s.marker == 0xe1);
          bytes = Uint8List.fromList([
            ...jpeg.take(2),
            ...segment(0xe1, exif.data),
            ...jpeg.skip(2),
          ]);
        }
        await file.writeAsBytes(bytes);
        final decoded = await instantiateDecodedSize(bytes);
        expect((decoded.width, decoded.height), (32, 48));
        final saver = RecordingSaver();
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CapturedPhotoScreen(
                        includeOtherCandidates: true,
                        photo: XFile(file.path),
                        saver: saver,
                        detector: CoordinateFixtureDetector(),
                      ),
                    ),
                  ),
                  child: const Text('テスト写真を開く'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('テスト写真を開く'));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('撮影した写真'), findsOneWidget);
        final candidate = tester
            .widget<CandidateOverlay>(find.byType(CandidateOverlay))
            .candidates
            .first;
        await tapCandidate(tester, candidate);
        final painter =
            tester
                    .widget<CustomPaint>(
                      find.byWidgetPredicate(
                        (widget) =>
                            widget is CustomPaint &&
                            widget.painter is SelectionPainter,
                      ),
                    )
                    .painter!
                as SelectionPainter;
        final HideRegion region = painter.regions.single;
        expect((painter.imageWidth, painter.imageHeight), (32, 48));
        await editorAction(tester, '保存前に確認');
        expect(find.bySemanticsLabel('保存する加工済み写真'), findsOneWidget);
        await tester.tap(find.text('写真に保存'));
        // Native Photos writes can finish after Flutter has no pending frames.
        // Wait for the observable outcome, rather than only animation settling.
        for (var i = 0; i < 300; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('写真を保存しました').evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();
        expect(find.text('写真を保存しました'), findsOneWidget);
        final jpeg = saver.saved!;
        expect((jpeg.width, jpeg.height), (32, 48));
        final image = img.decodeJpg(jpeg.bytes)!;
        expect(image.exif.isEmpty, isTrue);
        expect(image.exif.thumbnailData, isNull);
        // Frosted from the surroundings: not black, not the original colour.
        final normalized = img.decodePng(
          (await FlutterPhotoProcessor().normalize(bytes)).bytes,
        )!;
        final cx = (region.left + region.right) ~/ 2;
        final cy = (region.top + region.bottom) ~/ 2;
        final hidden = image.getPixel(cx, cy);
        final was = normalized.getPixel(cx, cy);
        expect(hidden.luminance, greaterThan(10));
        expect(
          (hidden.r - was.r).abs() +
              (hidden.g - was.g).abs() +
              (hidden.b - was.b).abs(),
          greaterThan(40),
        );
        expect(image.getPixel(28, 44).luminance, greaterThan(10));
        expect(
          jpegSegments(jpeg.bytes).map((s) => s.marker),
          everyElement(isIn([0xe0, 0xdb, 0xc0, 0xc4, 0xda])),
        );
        await tester.tap(find.text('もう一枚'));
        await tester.pumpAndSettle();
        expect(find.text('テスト写真を開く'), findsOneWidget);
        expect(await file.exists(), isFalse);
      },
    );
  }
}

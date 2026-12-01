import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camereon/app.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/features/editor/widgets/candidate_overlay.dart';
import 'package:camereon/repositories/settings_repository.dart';
import 'package:camereon/services/settings_store.dart';
import 'package:camereon/services/app_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// [child] with the real app services, except those [services] replaces.
Widget withServices(Widget child, [AppServices? services]) => AppScope(
  services: services ?? AppServices(),
  settings: SettingsRepository(MemorySettingsStore()),
  child: child,
);

Future<void> editorAction(WidgetTester tester, String label) async {
  final text = find.text(label);
  final target = text.evaluate().isNotEmpty ? text : find.byTooltip(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> tapCandidate(
  WidgetTester tester,
  RegionCandidate candidate,
) async {
  final overlay = tester.widget<CandidateOverlay>(
    find.byType(CandidateOverlay),
  );
  final image = tester.getRect(find.bySemanticsLabel('撮影した写真'));
  final center = candidate.region.toRect().center;
  await tester.tapAt(
    image.topLeft +
        Offset(
          center.dx / overlay.imageWidth * image.width,
          center.dy / overlay.imageHeight * image.height,
        ),
  );
  await tester.pumpAndSettle();
}

/// Isolate oriented-coordinate/save testing from model accuracy on a color grid.
class CoordinateFixtureDetector implements RegionDetector {
  @override
  Future<RegionDetection> detect(SourcePhoto source) async => RegionDetection(
    candidates: [
      RegionCandidate(
        kind: CandidateKind.address,
        region: HideRegion.fromRect(
          Rect.fromLTRB(
            source.width * .1,
            source.height * .1,
            source.width * .6,
            source.height * .6,
          ),
          imageWidth: source.width,
          imageHeight: source.height,
        )!,
      ),
    ],
  );
}

/// Size Flutter itself gets when it decodes [bytes] (EXIF orientation applied).
Future<({int width, int height})> instantiateDecodedSize(
  Uint8List bytes,
) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      return (width: frame.image.width, height: frame.image.height);
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

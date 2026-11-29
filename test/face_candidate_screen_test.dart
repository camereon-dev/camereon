import 'dart:async';

import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/photo_editor.dart' as editor;

class ControlledFaces implements PhotoFaceDetector {
  final result = Completer<List<FaceCandidate>>();
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) => result.future;
}

void main() {
  testWidgets('late face frames appear and support tap, undo and save', (
    tester,
  ) async {
    final processor = editor.FakeProcessor(200, 100);
    final saver = editor.FakeSaver();
    final faces = ControlledFaces();
    await editor.open(
      tester,
      processor,
      saver,
      faces: faces,
      autoHideKinds: const {},
      settle: false,
    );
    final r = editor.region(const Rect.fromLTRB(20, 20, 60, 60));
    faces.result.complete([FaceCandidate('one', r)]);
    await tester.pumpAndSettle();
    await editor.tapPixel(tester, const Offset(40, 40));
    expect(editor.painter(tester).regions, [r]);
    await editor.tapPixel(tester, const Offset(40, 40));
    expect(editor.painter(tester).regions, isEmpty);
    await editor.tapText(tester, '取り消す');
    expect(editor.painter(tester).regions, [r]);
    await editor.tapText(tester, '写真に保存');
    expect(processor.received, [r]);
    expect(saver.calls, 1);
  });

  testWidgets('saving waits for face detection, then hides the late face', (
    tester,
  ) async {
    final processor = editor.FakeProcessor(200, 100);
    final saver = editor.FakeSaver();
    final faces = ControlledFaces();
    await editor.open(tester, processor, saver, faces: faces, settle: false);
    // Nothing is written while a face could still be missing its mask.
    await tester.tap(find.byTooltip('写真に保存'), warnIfMissed: false);
    await tester.pump();
    expect(saver.calls, 0);
    final face = editor.region(const Rect.fromLTRB(20, 20, 60, 60));
    faces.result.complete([FaceCandidate('late', face)]);
    await tester.pumpAndSettle();
    expect(editor.painter(tester).regions, [face]);
    await editor.tapText(tester, '写真に保存');
    expect(processor.received, [face]);
    expect(saver.calls, 1);
  });
}

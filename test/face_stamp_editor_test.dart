import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/photo_editor.dart' as editor;

class _Faces implements PhotoFaceDetector {
  _Faces(this.found);
  final List<FaceCandidate> found;
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async => found;
}

void main() {
  final first = editor.region(const Rect.fromLTRB(20, 20, 60, 60));
  final second = editor.region(const Rect.fromLTRB(120, 20, 160, 60));

  Future<void> openWithFaces(WidgetTester tester) => editor.open(
    tester,
    editor.FakeProcessor(200, 100),
    editor.FakeSaver(),
    faces: _Faces([FaceCandidate('a', first), FaceCandidate('b', second)]),
  );

  testWidgets('顔の置き換えを開き、絵文字を押すと顔に重ねる', (tester) async {
    await openWithFaces(tester);
    expect(find.bySemanticsLabel('顔を置き換える'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('顔を置き換える'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stamp-tray')), findsOneWidget);
    expect(find.bySemanticsLabel('すべての顔を置き換え中'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('😀にする'));
    await tester.pumpAndSettle();
    expect(editor.painter(tester).stamps, hasLength(2));
    expect(editor.overlay(tester).focused, hasLength(2));

    // 顔をタップすると、その顔だけを選んで置き換えられる
    await editor.tapPixel(tester, const Offset(140, 40));
    expect(editor.overlay(tester).focused.single.region, second);
    expect(editor.painter(tester).regions, containsAll([first, second]));
    await tester.tap(find.bySemanticsLabel('すりガラスで隠す'));
    await tester.pumpAndSettle();
    expect(editor.painter(tester).stamps.single.rect.center.dx, closeTo(40, 1));

    await tester.tap(find.byTooltip('置き換えを終える'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stamp-tray')), findsNothing);
    expect(editor.overlay(tester).focused, isEmpty);
  });

  testWidgets('顔がなければ置き換えのボタンは出さない', (tester) async {
    await editor.open(
      tester,
      editor.FakeProcessor(200, 100),
      editor.FakeSaver(),
    );
    expect(find.bySemanticsLabel('顔を置き換える'), findsNothing);
  });

  testWidgets('置き換えの一覧は小さな画面と大きな文字でも崩れない', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openWithFaces(tester);
    await tester.tap(find.bySemanticsLabel('顔を置き換える'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stamp-tray')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

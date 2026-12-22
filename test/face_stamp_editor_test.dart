import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/detection/region_detector.dart';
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

  testWidgets('文字だけの写真で、置き換え中のタップはマスクを外さず対象を選ぶ', (tester) async {
    final first = editor.candidate(
      CandidateKind.address,
      const Rect.fromLTRB(20, 20, 165, 40),
    );
    final second = editor.candidate(
      CandidateKind.address,
      const Rect.fromLTRB(20, 60, 165, 80),
    );
    await editor.open(
      tester,
      editor.FakeProcessor(200, 100),
      editor.FakeSaver(),
      addresses: editor.FakeDetector()..candidates.addAll([first, second]),
    );
    await tester.tap(find.bySemanticsLabel('隠し方を選ぶ'));
    await tester.pumpAndSettle();
    await editor.tapPixel(tester, const Offset(80, 30));
    expect(editor.overlay(tester).focused, {first});
    expect(editor.overlay(tester).selectedCandidates, {first, second});
    await tester.tap(find.bySemanticsLabel('😀にする'));
    await tester.pumpAndSettle();
    expect(editor.painter(tester).stamps.single.region, first.region);
    await tester.tap(find.bySemanticsLabel('すりガラスで隠す'));
    await tester.pumpAndSettle();
    expect(editor.painter(tester).stamps, isEmpty);
    expect(editor.overlay(tester).selectedCandidates, {first, second});
  });

  testWidgets('候補がなければ置き換えのボタンは出さない', (tester) async {
    await editor.open(
      tester,
      editor.FakeProcessor(200, 100),
      editor.FakeSaver(),
    );
    expect(find.byKey(const ValueKey('stamp-chip')), findsNothing);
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

  for (final size in [
    const Size(320, 568),
    const Size(375, 667),
    const Size(430, 932),
    const Size(568, 320),
    const Size(844, 390),
    const Size(768, 1024),
    const Size(1024, 768),
  ]) {
    testWidgets('画面 $size で全種類の候補と置き換え・保存が写真にかぶらない', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final wide = size.width > size.height;
      final padding = wide
          ? const FakeViewPadding(left: 36, right: 36, bottom: 20)
          : const FakeViewPadding(top: 44, bottom: 34);
      tester.view.padding = padding;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      final text = editor.FakeDetector();
      for (final kind in CandidateKind.values.where(
        (k) => k != CandidateKind.face,
      )) {
        text.candidates.add(
          editor.candidate(kind, const Rect.fromLTRB(15, 70, 190, 90)),
        );
      }
      await editor.open(
        tester,
        editor.FakeProcessor(200, 100),
        editor.FakeSaver(),
        faces: _Faces([FaceCandidate('a', first), FaceCandidate('b', second)]),
        addresses: text,
      );
      final picture = tester.getRect(find.bySemanticsLabel('撮影した写真'));
      expect(picture.height, greaterThan(140));
      final save = tester.getRect(find.byTooltip('写真に保存'));
      expect(save.bottom, lessThanOrEqualTo(size.height - padding.bottom));
      expect(save.right, lessThanOrEqualTo(size.width - padding.right));
      expect(save.top, greaterThanOrEqualTo(picture.bottom));
      final open = find.byKey(const ValueKey('stamp-chip'));
      expect(tester.getSize(open).height, greaterThanOrEqualTo(48));
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.bySemanticsLabel('撮影した写真')), picture);
      await editor.tapPixel(tester, const Offset(140, 40));
      expect(editor.overlay(tester).focused.single.region, second);
      await tester.tap(find.byTooltip('置き換えを終える'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

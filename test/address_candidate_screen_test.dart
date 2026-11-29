import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/photo_saver.dart';

import 'support/sample_address_candidates.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/photo_editor.dart' as editor;

void main() {
  for (final revealBeforeSave in [false, true]) {
    testWidgets('address starts hidden, toggles and saves selection '
        '(revealed: $revealBeforeSave)', (tester) async {
      final processor = editor.FakeProcessor(200, 100);
      final saver = editor.FakeSaver();
      final addresses = [
        editor.candidate(
          CandidateKind.address,
          const Rect.fromLTRB(20, 20, 90, 40),
        ),
        editor.candidate(
          CandidateKind.address,
          const Rect.fromLTRB(110, 60, 190, 80),
        ),
      ];
      await editor.open(
        tester,
        processor,
        saver,
        initialCandidates: (_) => addresses,
      );
      expect(editor.overlay(tester).selectedCandidates, addresses.toSet());
      expect(
        editor.painter(tester).regions,
        addresses.map((candidate) => candidate.region),
      );

      await editor.tapPixel(tester, const Offset(50, 30));
      expect(editor.overlay(tester).selectedCandidates, {addresses.last});
      await editor.tapText(tester, '取り消す');
      expect(editor.overlay(tester).selectedCandidates, addresses.toSet());
      await editor.tapPixel(tester, const Offset(50, 30));
      await editor.tapPixel(tester, const Offset(50, 30));
      expect(editor.overlay(tester).selectedCandidates, addresses.toSet());
      if (revealBeforeSave) {
        await editor.tapPixel(tester, const Offset(50, 30));
      }
      saver.result = const SaveFailed(SaveFailureReason.failed);
      await editor.tapText(tester, '写真に保存');
      expect(
        processor.received,
        unorderedEquals([
          if (!revealBeforeSave) addresses.first.region,
          addresses.last.region,
        ]),
      );
      expect(saver.received, same(processor.jpeg));
      expect(find.text('保存できませんでした。もう一度お試しください'), findsOneWidget);
      // A failed save keeps every edit; the next attempt can succeed.
      expect(editor.overlay(tester).selectedCandidates, {
        if (!revealBeforeSave) addresses.first,
        addresses.last,
      });
      saver.result = const SaveSucceeded();
      await editor.tapText(tester, '写真に保存');
      expect(saver.calls, 2);
      expect(find.byTooltip('共有'), findsOneWidget);
    });
  }

  testWidgets('late OCR and retry do not reapply a revealed address', (
    tester,
  ) async {
    final processor = editor.FakeProcessor(200, 100);
    final address = editor.candidate(
      CandidateKind.address,
      const Rect.fromLTRB(20, 20, 90, 40),
    );
    // The first scan fails part way and finds nothing new.
    final detector = editor.FakeDetector()..partial = true;
    await editor.open(
      tester,
      processor,
      editor.FakeSaver(),
      addresses: detector,
      initialCandidates: (_) => [address],
    );
    expect(editor.painter(tester).regions, [address.region]);
    await editor.tapPixel(tester, const Offset(50, 30));
    expect(editor.painter(tester).regions, isEmpty);
    // The retry finds the same address again; it stays revealed.
    detector
      ..partial = false
      ..candidates.add(
        editor.candidate(
          CandidateKind.address,
          const Rect.fromLTRB(20, 20, 90, 40),
        ),
      );
    await editor.tapText(tester, '一部を検出できませんでした');
    expect(editor.overlay(tester).candidates, [address]);
    expect(editor.painter(tester).regions, isEmpty);
    await editor.tapPixel(tester, const Offset(50, 30));
    expect(editor.painter(tester).regions, [address.region]);
  });

  testWidgets('sample address supports clearing all and saving no masks', (
    tester,
  ) async {
    final processor = editor.FakeProcessor(640, 640);
    final saver = editor.FakeSaver();
    await editor.open(
      tester,
      processor,
      saver,
      initialCandidates: sampleAddressCandidates,
    );
    expect(
      editor.painter(tester).regions.single.toRect(),
      const Rect.fromLTRB(76, 325, 431, 360),
    );
    await editor.tapKind(tester, CandidateKind.address);
    expect(editor.painter(tester).regions, isEmpty);
    await editor.tapText(tester, '写真に保存');
    expect(processor.received, isEmpty);
    expect(saver.received, same(processor.jpeg));
  });
}

import 'dart:ui';

import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/features/editor/candidate_hits.dart';
import 'package:camereon/features/editor/mask_history.dart';
import 'package:flutter_test/flutter_test.dart';

RegionCandidate frame(CandidateKind kind, Rect r) => RegionCandidate(
  kind: kind,
  region: HideRegion.fromRect(r, imageWidth: 200, imageHeight: 100)!,
);

HideRegion stroke(Offset p, {bool reveal = false}) => HideRegion.stroke(
  [p],
  5,
  imageWidth: 200,
  imageHeight: 100,
  reveal: reveal,
)!;

void main() {
  final address = frame(
    CandidateKind.address,
    const Rect.fromLTRB(10, 10, 60, 30),
  );
  final face = frame(CandidateKind.face, const Rect.fromLTRB(100, 20, 140, 70));

  test('toggle hides, then shows again when all are hidden', () {
    final history = MaskHistory()..reset([]);
    history.toggle({address, face});
    expect(history.selected, {address, face});
    history.toggle({address});
    expect(history.selected, {face});
    history.toggle({address, face});
    expect(history.selected, {face, address});
    history.toggle({address, face});
    expect(history.selected, isEmpty);
    expect(history.canUndo, isTrue);
  });

  test('undo and redo step through user changes only', () {
    final history = MaskHistory()..reset([address]);
    expect(history.edited, isFalse);
    history.toggle({address});
    expect(history.regions, isEmpty);
    expect(history.undo(), isTrue);
    expect(history.regions, [address.region]);
    expect(history.undo(), isFalse);
    expect(history.redo(), isTrue);
    expect(history.regions, isEmpty);
  });

  test('a frame found later stays hidden through undo and redo', () {
    final history = MaskHistory()..reset([]);
    history.addStroke(stroke(const Offset(150, 80)));
    expect(history.hideAutomatically(face), isTrue);
    expect(history.hideAutomatically(face), isFalse);
    history.undo();
    expect(history.selected, {face});
    history.redo();
    expect(history.selected, {face});
  });

  test('an eraser stroke over nothing hidden is dropped', () {
    final history = MaskHistory()..reset([]);
    expect(
      history.addStroke(stroke(const Offset(20, 20), reveal: true)),
      isFalse,
    );
    expect(history.canUndo, isFalse);
    history.toggle({address});
    expect(
      history.addStroke(stroke(const Offset(20, 20), reveal: true)),
      isTrue,
    );
    expect(history.regions.last.reveal, isTrue);
  });

  test('taps prefer a containing frame, then the smallest', () {
    final outer = frame(
      CandidateKind.address,
      const Rect.fromLTRB(0, 0, 200, 100),
    );
    final inner = frame(
      CandidateKind.phone,
      const Rect.fromLTRB(40, 40, 60, 60),
    );
    expect(candidatesAt(const Offset(50, 50), 1, [outer, inner]), [
      inner,
      outer,
    ]);
    expect(candidatesAt(const Offset(150, 50), 1, [outer, inner]), [outer]);
    // Near but outside a frame, within the touch tolerance on screen.
    expect(candidatesAt(const Offset(64, 50), 1, [inner]), [inner]);
    expect(candidatesAt(const Offset(64, 50), 4, [inner]), isEmpty);
  });
}

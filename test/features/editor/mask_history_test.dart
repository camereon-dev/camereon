import 'dart:ui';

import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/features/editor/candidate_hits.dart';
import 'package:camereon/features/editor/mask_history.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stamp_images.dart';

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
    expect(history.hideAutomatically([face]), isTrue);
    expect(history.hideAutomatically([face]), isFalse);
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
    // 枠の外側でも画面上の許容幅の中なら選べる。
    expect(candidatesAt(const Offset(64, 50), 1, [inner]), [inner]);
    expect(candidatesAt(const Offset(64, 50), 4, [inner]), isEmpty);
  });

  group('stamps', () {
    final other = frame(
      CandidateKind.face,
      const Rect.fromLTRB(20, 40, 60, 90),
    );

    test('置き換えると顔を隠して画像を重ね、取り消しで戻せる', () {
      final cat = testStamp(emoji: '🐱');
      addTearDown(cat.dispose);
      final history = MaskHistory()..reset([]);
      expect(history.stamp({face}, cat), isTrue);
      expect(history.selected, {face});
      expect(history.stamps, {face: cat});
      expect(history.stamp({face}, cat), isFalse, reason: '同じなら手を増やさない');
      history.undo();
      expect(history.selected, isEmpty);
      expect(history.stamps, isEmpty);
      history.redo();
      expect(history.stamps, {face: cat});
    });

    test('すりガラスを再選択すると、その枠に使った消しゴムを覆い直す', () {
      final history = MaskHistory()..reset([address, face]);
      history.addStroke(stroke(const Offset(20, 20), reveal: true));
      expect(history.stamp({face}, null), isFalse);
      expect(history.stamp({address}, null), isTrue);
      expect(history.regions.last, address.region);
      expect(history.stamp({address}, null), isFalse);
      history.undo();
      expect(history.regions.last.reveal, isTrue);
    });

    test('消しゴムを使った後にすりガラスに戻しても穴が開かない', () {
      final cat = testStamp();
      addTearDown(cat.dispose);
      final history = MaskHistory()..reset([face]);
      history.stamp({face}, cat);
      history.addStroke(stroke(const Offset(120, 40), reveal: true));
      history.stamp({face}, null);
      expect(history.regions.last, face.region);
      expect(history.stamps, isEmpty);
    });

    test('顔ごとに違う画像を付け、すりガラスに戻せる', () {
      final cat = testStamp(emoji: '🐱');
      final dog = testStamp(emoji: '🐶');
      addTearDown(cat.dispose);
      addTearDown(dog.dispose);
      final history = MaskHistory()..reset([face, other]);
      history.stamp({face, other}, cat);
      history.stamp({other}, dog);
      expect(history.stamps, {face: cat, other: dog});
      history.stamp({face}, null);
      expect(history.stamps, {other: dog});
      expect(history.selected, {face, other}, reason: 'すりガラスで隠したまま');
    });

    test('見せた顔からは画像も外れ、隠し直すとすりガラスになる', () {
      final cat = testStamp();
      addTearDown(cat.dispose);
      final history = MaskHistory()..reset([face]);
      history.stamp({face}, cat);
      history.toggle({face});
      expect(history.selected, isEmpty);
      expect(history.stamps, isEmpty);
      history.toggle({face});
      expect(history.stamps, isEmpty);
    });

    test('線を描いても、後から見つけた枠を隠しても画像は残る', () {
      final cat = testStamp();
      addTearDown(cat.dispose);
      final history = MaskHistory()..reset([]);
      history.stamp({face}, cat);
      history.addStroke(stroke(const Offset(150, 80)));
      history.hideAutomatically([address]);
      expect(history.stamps, {face: cat});
      history.undo();
      expect(history.stamps, {face: cat});
    });
  });
}

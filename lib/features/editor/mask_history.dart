import 'package:flutter/foundation.dart';

import '../../core/detection/region_detector.dart';
import '../../core/photo/stamp_image.dart';
import '../../core/photo/hide_region.dart';

/// 適用した1つの隠す範囲。検出した枠（[candidate] がある）かペンの線。
typedef Mask = ({RegionCandidate? candidate, HideRegion region});

/// 選んだ枠とペンの線を、適用した順に持つ。枠に重ねる画像も一緒に持ち、取り消せるようにする。
@immutable
class MaskSnapshot {
  MaskSnapshot(
    Iterable<Mask> masks, [
    Map<RegionCandidate, StampImage> stamps = const {},
  ]) : masks = List.unmodifiable(masks),
       stamps = Map.unmodifiable(stamps);

  static final empty = MaskSnapshot(const []);

  final List<Mask> masks;

  /// 隠した枠の上に重ねる画像。隠している枠にだけ付く。
  final Map<RegionCandidate, StampImage> stamps;

  /// [stamps] を描く位置。範囲を塗った後に、この順に重ねる。
  late final List<PlacedStamp> placedStamps = List.unmodifiable([
    for (final MapEntry(:key, :value) in stamps.entries)
      PlacedStamp(value, key.region, text: key.kind != CandidateKind.face),
  ]);
  late final Set<RegionCandidate> selected = {
    for (final mask in masks) ?mask.candidate,
  };

  /// 描いて保存する範囲（この順に重ねる）。同じ位置の枠も別々に切り替えられる。
  /// 形はいちばん新しい位置で描くので、枠を選び直すとそれより前の消しゴムを隠し直す。
  late final List<HideRegion> regions = _regions();

  List<HideRegion> _regions() {
    final seen = <HideRegion>{};
    return [
      for (final mask in masks.reversed)
        if (mask.candidate == null || seen.add(mask.region)) mask.region,
    ].reversed.toList(growable: false);
  }

  /// 後から使った消しゴムで穴が開いた可能性のある枠は、隠し直せるようにする。
  late final Set<RegionCandidate> erased = _erasedFrames();

  Set<RegionCandidate> _erasedFrames() {
    final erasers = <HideRegion>[];
    final affected = <RegionCandidate>{};
    for (final mask in masks.reversed) {
      if (mask.region.reveal) {
        erasers.add(mask.region);
      } else if (mask.candidate case final candidate?) {
        if (erasers.any((e) => e.toRect().overlaps(mask.region.toRect()))) {
          affected.add(candidate);
        }
      }
    }
    return affected;
  }

  MaskSnapshot hide(Iterable<RegionCandidate> candidates) => MaskSnapshot([
    ...masks,
    for (final candidate in candidates)
      if (!selected.contains(candidate))
        (candidate: candidate, region: candidate.region),
  ], stamps);

  MaskSnapshot replaceFrames(
    Map<RegionCandidate, RegionCandidate> replacements,
  ) => MaskSnapshot(
    [
      for (final mask in masks)
        if (replacements[mask.candidate] case final replacement?)
          (candidate: replacement, region: replacement.region)
        else
          mask,
    ],
    {
      for (final entry in stamps.entries)
        replacements[entry.key] ?? entry.key: entry.value,
    },
  );

  /// 見せる枠からは重ねた画像も外す。隠し直したときはすりガラスから始まる。
  MaskSnapshot show(Set<RegionCandidate> candidates) => MaskSnapshot(
    masks.where((mask) => !candidates.contains(mask.candidate)),
    {
      for (final MapEntry(:key, :value) in stamps.entries)
        if (!candidates.contains(key)) key: value,
    },
  );

  MaskSnapshot add(HideRegion stroke) =>
      MaskSnapshot([...masks, (candidate: null, region: stroke)], stamps);

  /// [targets] を隠し、上に [stamp] を重ねる。null ならすりガラスだけに戻す。
  MaskSnapshot stamp(Set<RegionCandidate> targets, StampImage? stamp) {
    // すりガラスに戻した後も、それ以前の消しゴムで穴が開かないようにする。
    final hidden = show(targets).hide(targets);
    return MaskSnapshot(hidden.masks, {
      for (final MapEntry(:key, :value) in stamps.entries)
        if (!targets.contains(key)) key: value,
      if (stamp != null)
        for (final target in targets) target: stamp,
    });
  }
}

/// 利用者の隠す範囲と、取り消し・やり直し。利用者の変更はそれぞれ1手になる。
/// 新しく検出した枠を自動で隠すのは1手にせず履歴全体に入れ、取り消しで後から見つけたものを見せない。
class MaskHistory {
  MaskSnapshot _current = MaskSnapshot.empty;
  final List<MaskSnapshot> _undo = [];
  final List<MaskSnapshot> _redo = [];

  Set<RegionCandidate> get selected => _current.selected;
  List<HideRegion> get regions => _current.regions;
  Map<RegionCandidate, StampImage> get stamps => _current.stamps;
  List<PlacedStamp> get placedStamps => _current.placedStamps;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// 破棄する前に確かめるのは、利用者自身の変更だけ。
  bool get edited => _undo.isNotEmpty;

  /// [hidden] を隠した状態で、履歴なしにやり直す。
  void reset(Iterable<RegionCandidate> hidden) {
    _current = MaskSnapshot.empty.hide(hidden);
    _undo.clear();
    _redo.clear();
  }

  /// 新しく見つけた枠を履歴のすべてで隠す。描くものが変わったかを返す。
  bool hideAutomatically(List<RegionCandidate> candidates) {
    final previous = regions;
    _updateSnapshots((snapshot) => snapshot.hide(candidates));
    return !listEquals(previous, regions);
  }

  /// 再検出で広がった枠にも、それぞれの手の選択状態と描画順を引き継ぐ。
  void replaceFrames(Map<RegionCandidate, RegionCandidate> replacements) =>
      _updateSnapshots((snapshot) => snapshot.replaceFrames(replacements));

  void _updateSnapshots(MaskSnapshot Function(MaskSnapshot) change) {
    _current = change(_current);
    for (final stack in [_undo, _redo]) {
      for (var i = 0; i < stack.length; i++) {
        stack[i] = change(stack[i]);
      }
    }
  }

  /// [frames] を隠す。すべて隠れていれば、すべて見せる。
  void toggle(Set<RegionCandidate> frames) {
    if (frames.isEmpty) return;
    _apply(
      frames.every(selected.contains)
          ? _current.show(frames)
          : _current.hide(frames),
    );
  }

  /// ペンか消しゴムの線を足す。何も隠れていない場所の消しゴムは、取り消しの手が
  /// 増えて紛らわしいだけなので足さない。足したかを返す。
  bool addStroke(HideRegion stroke) {
    if (stroke.reveal &&
        !regions.any(
          (r) => !r.reveal && r.toRect().overlaps(stroke.toRect()),
        )) {
      return false;
    }
    _apply(_current.add(stroke));
    return true;
  }

  bool isFrosted(RegionCandidate frame) =>
      selected.contains(frame) &&
      !stamps.containsKey(frame) &&
      !_current.erased.contains(frame);

  /// [targets] を隠して [stamp] を重ねる（null ならすりガラスに戻す）。
  /// すでにそのとおりなら取り消しの手を増やさない。変わったかを返す。
  bool stamp(Set<RegionCandidate> targets, StampImage? stamp) {
    if (targets.isEmpty ||
        targets.every(
          (f) => stamp == null ? isFrosted(f) : stamps[f] == stamp,
        )) {
      return false;
    }
    _apply(_current.stamp(targets, stamp));
    return true;
  }

  bool undo() => _step(_undo, _redo);
  bool redo() => _step(_redo, _undo);

  void _apply(MaskSnapshot next) {
    _undo.add(_current);
    _redo.clear();
    _current = next;
  }

  bool _step(List<MaskSnapshot> from, List<MaskSnapshot> to) {
    if (from.isEmpty) return false;
    to.add(_current);
    _current = from.removeLast();
    return true;
  }
}

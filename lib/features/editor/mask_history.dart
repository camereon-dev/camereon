import 'package:flutter/foundation.dart';

import '../../core/detection/region_detector.dart';
import '../../core/photo/hide_region.dart';

/// 適用した1つの隠す範囲。検出した枠（[candidate] がある）かペンの線。
typedef Mask = ({RegionCandidate? candidate, HideRegion region});

/// 選んだ枠とペンの線を、適用した順に持つ。
@immutable
class MaskSnapshot {
  MaskSnapshot(Iterable<Mask> masks) : masks = List.unmodifiable(masks);

  static final empty = MaskSnapshot(const []);

  final List<Mask> masks;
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

  MaskSnapshot hide(Iterable<RegionCandidate> candidates) => MaskSnapshot([
    ...masks,
    for (final candidate in candidates)
      if (!selected.contains(candidate))
        (candidate: candidate, region: candidate.region),
  ]);

  MaskSnapshot show(Set<RegionCandidate> candidates) =>
      MaskSnapshot(masks.where((mask) => !candidates.contains(mask.candidate)));

  MaskSnapshot add(HideRegion stroke) =>
      MaskSnapshot([...masks, (candidate: null, region: stroke)]);
}

/// 利用者の隠す範囲と、取り消し・やり直し。利用者の変更はそれぞれ1手になる。
/// 新しく検出した枠を自動で隠すのは1手にせず履歴全体に入れ、取り消しで後から見つけたものを見せない。
class MaskHistory {
  MaskSnapshot _current = MaskSnapshot.empty;
  final List<MaskSnapshot> _undo = [];
  final List<MaskSnapshot> _redo = [];

  Set<RegionCandidate> get selected => _current.selected;
  List<HideRegion> get regions => _current.regions;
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
  bool hideAutomatically(RegionCandidate candidate) {
    final previous = regions;
    _current = _current.hide([candidate]);
    for (final stack in [_undo, _redo]) {
      for (var i = 0; i < stack.length; i++) {
        stack[i] = stack[i].hide([candidate]);
      }
    }
    return !listEquals(previous, regions);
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

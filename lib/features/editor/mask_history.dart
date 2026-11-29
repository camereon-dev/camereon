import 'package:flutter/foundation.dart';

import '../../core/detection/region_detector.dart';
import '../../core/photo/hide_region.dart';

/// One applied mask: a detected frame ([candidate] set) or a brush stroke.
typedef Mask = ({RegionCandidate? candidate, HideRegion region});

/// Selected frames and brush strokes in the order they were applied.
@immutable
class MaskSnapshot {
  MaskSnapshot(Iterable<Mask> masks) : masks = List.unmodifiable(masks);

  static final empty = MaskSnapshot(const []);

  final List<Mask> masks;
  late final Set<RegionCandidate> selected = {
    for (final mask in masks) ?mask.candidate,
  };

  /// What to draw and save, in order. Coincident frames still toggle
  /// independently; their shape is drawn at its most recent position so
  /// reselecting a frame hides earlier erasures.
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

/// The user's masks with undo and redo. Every user change is one step;
/// automatic hiding of newly detected frames is not, and is applied to the
/// whole history so undoing never reveals something found later.
class MaskHistory {
  MaskSnapshot _current = MaskSnapshot.empty;
  final List<MaskSnapshot> _undo = [];
  final List<MaskSnapshot> _redo = [];

  Set<RegionCandidate> get selected => _current.selected;
  List<HideRegion> get regions => _current.regions;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Only the user's own changes ask before being thrown away.
  bool get edited => _undo.isNotEmpty;

  /// Starts over with [hidden] already hidden and no history.
  void reset(Iterable<RegionCandidate> hidden) {
    _current = MaskSnapshot.empty.hide(hidden);
    _undo.clear();
    _redo.clear();
  }

  /// Hides a newly found frame everywhere in the history. Returns whether
  /// what is drawn changed.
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

  /// Hides [frames], or shows them all again when all are hidden.
  void toggle(Set<RegionCandidate> frames) {
    if (frames.isEmpty) return;
    _apply(
      frames.every(selected.contains)
          ? _current.show(frames)
          : _current.hide(frames),
    );
  }

  /// Adds a pen or eraser stroke. An eraser stroke over nothing hidden would
  /// only be a confusing undo step, so it is dropped; returns whether added.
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

import '../../core/detection/region_detector.dart';
import '../../core/photo/stamp_image.dart';
import 'mask_history.dart';

/// 置き換える対象と準備中の操作。編集履歴とは独立して切り替える。
class StampSelection {
  StampSelection(this._history);

  final MaskHistory _history;
  CandidateKind? _kind;
  RegionCandidate? _target;
  Object? _request;

  bool get pending => _request != null;
  bool get all => _target == null;

  /// 顔があるときは顔から始め、ほかの種類を選ぶまでまとめて扱う。
  List<RegionCandidate> group(List<RegionCandidate> candidates) {
    final kind =
        _kind ??
        (candidates.any((c) => c.kind == CandidateKind.face)
            ? CandidateKind.face
            : candidates.firstOrNull?.kind);
    return candidates.where((c) => c.kind == kind).toList();
  }

  Set<RegionCandidate> targets(List<RegionCandidate> group) {
    final target = _target;
    if (target != null && group.contains(target)) return {target};
    return group.toSet();
  }

  StampImage? current(Set<RegionCandidate> targets) {
    final values = {for (final c in targets) _history.stamps[c]};
    return values.length == 1 ? values.single : null;
  }

  bool frosted(Set<RegionCandidate> targets) =>
      targets.every(_history.isFrosted);

  void replaceFrames(Map<RegionCandidate, RegionCandidate> replacements) {
    _target = replacements[_target] ?? _target;
  }

  void select(RegionCandidate? target) {
    cancel();
    if (target != null) _kind = target.kind;
    _target = _target == target ? null : target;
  }

  /// 操作ごとに識別し、連打しても最後に選んだものだけを反映する。
  Object begin() => _request = Object();

  void cancel() => _request = null;

  bool finish(Object request) {
    if (!identical(request, _request)) return false;
    cancel();
    return true;
  }
}

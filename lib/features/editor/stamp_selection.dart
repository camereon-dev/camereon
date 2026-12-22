import '../../core/detection/region_detector.dart';
import '../../core/photo/stamp_image.dart';
import 'mask_history.dart';

/// 置き換える対象と準備中の操作。編集履歴とは独立して切り替える。
class StampSelection {
  StampSelection(this._history);

  final MaskHistory _history;
  RegionCandidate? _target;
  Object? _request;

  bool get pending => _request != null;
  bool get all => _target == null;

  Set<RegionCandidate> targets(List<RegionCandidate> faces) {
    final target = _target;
    if (target != null && faces.contains(target)) return {target};
    return faces.toSet();
  }

  StampImage? current(Set<RegionCandidate> targets) {
    final values = {for (final c in targets) _history.stamps[c]};
    return values.length == 1 ? values.single : null;
  }

  bool frosted(Set<RegionCandidate> targets) => targets.every(
    (c) => _history.selected.contains(c) && !_history.stamps.containsKey(c),
  );

  void select(RegionCandidate? target) {
    cancel();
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

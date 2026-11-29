import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/photo/frosted_preview.dart';
import '../../core/photo/hide_region.dart';
import '../../core/photo/photo_images.dart';

/// One frosted texture per hidden region, computed off the UI thread and
/// drawn as-is while zooming. Regions no longer hidden release theirs.
class FrostedPatchCache extends ChangeNotifier {
  FrostedPatchCache(this._previewer);

  final FrostedPreviewer _previewer;
  final Map<HideRegion, FrostedPatch> _patches = {};
  final Set<HideRegion> _pending = {};
  Set<HideRegion> _wanted = {};
  Timer? _timer;
  bool _disposed = false;

  Map<HideRegion, FrostedPatch> get patches => Map.unmodifiable(_patches);

  /// Prepares the previewer for [photo], then builds what is already wanted.
  Future<void> load(SourcePhoto photo) async {
    await _previewer.load(photo);
    _refresh();
  }

  /// Asks for textures for the hidden ones among [regions], shortly: quick
  /// successive edits only build the final set.
  void update(Iterable<HideRegion> regions) {
    _wanted = {
      for (final r in regions)
        if (!r.reveal) r,
    };
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 120), _refresh);
  }

  void _refresh() {
    if (_disposed) return;
    final stale = _patches.keys.where((r) => !_wanted.contains(r)).toList();
    if (stale.isNotEmpty) {
      for (final region in stale) {
        _patches.remove(region)?.dispose();
      }
      notifyListeners();
    }
    for (final region in _wanted) {
      if (_patches.containsKey(region) || !_pending.add(region)) continue;
      unawaited(
        _previewer.patch(region).then((patch) {
          _pending.remove(region);
          if (patch == null) return;
          if (_disposed || !_wanted.contains(region)) {
            patch.dispose();
            return;
          }
          _patches[region] = patch;
          notifyListeners();
        }),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final patch in _patches.values) {
      patch.dispose();
    }
    _previewer.dispose();
    super.dispose();
  }
}

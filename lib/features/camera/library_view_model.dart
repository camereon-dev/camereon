import 'package:flutter/foundation.dart';

import '../../services/photo_library.dart';

/// The library grid's ViewModel: the photo ids loaded so far, newest first,
/// a page at a time, and each photo's thumbnail.
class LibraryViewModel extends ChangeNotifier {
  LibraryViewModel(this._library, {this.pageSize = 120});

  final PhotoLibrary _library;
  final int pageSize;

  final _ids = <String>[];
  bool _loading = false;
  bool _done = false;
  bool _failed = false;
  bool _disposed = false;

  List<String> get ids => List.unmodifiable(_ids);
  bool get loading => _loading;

  /// Every photo is loaded.
  bool get done => _done;

  /// The last page failed to load; [loadMore] tries again.
  bool get failed => _failed;

  /// Loads the next page. Does nothing while loading or when done.
  Future<void> loadMore() async {
    if (_loading || _done) return;
    _loading = true;
    _failed = false;
    notifyListeners();
    try {
      final page = await _library.recent(offset: _ids.length, limit: pageSize);
      if (_disposed) return;
      _ids.addAll(page.ids);
      _done = page.ids.length < pageSize;
    } catch (_) {
      if (_disposed) return;
      _failed = true;
    } finally {
      if (!_disposed) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Whether showing [index] should load the next page: it is close to the
  /// end of what is loaded.
  bool needsMore(int index) => index > _ids.length - 40 && !_loading && !_done;

  /// A thumbnail already in memory, shown without waiting.
  Uint8List? cachedThumbnail(String id) => _library.cachedThumbnail(id);

  /// A thumbnail [size] pixels on its shorter side; null if it cannot load.
  Future<Uint8List?> thumbnail(String id, int size) =>
      _library.thumbnail(id, size: size).catchError((Object _) => null);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

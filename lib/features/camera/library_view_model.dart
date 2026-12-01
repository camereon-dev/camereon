import 'package:flutter/foundation.dart';

import '../../services/photo_library_service.dart';

/// アプリ内の写真一覧の ViewModel。新しい順に1ページずつ読んだ写真の ID とサムネイルを渡す。
class LibraryViewModel extends ChangeNotifier {
  LibraryViewModel(this._library, {this.pageSize = 120});

  final PhotoLibraryService _library;
  final int pageSize;

  final _ids = <String>[];
  bool _loading = false;
  bool _done = false;
  bool _failed = false;
  bool _disposed = false;

  List<String> get ids => List.unmodifiable(_ids);
  bool get loading => _loading;

  /// すべての写真を読み終えた。
  bool get done => _done;

  /// 最後のページを読めなかった。[loadMore] でやり直せる。
  bool get failed => _failed;

  /// 次のページを読む。読み込み中や読み終えたあとは何もしない。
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

  /// [index] が読んだ分の終わりに近く、次のページを読むべきか。
  bool needsMore(int index) => index > _ids.length - 40 && !_loading && !_done;

  /// メモリにあり、待たずに出せるサムネイル。
  Uint8List? cachedThumbnail(String id) => _library.cachedThumbnail(id);

  /// 短い辺が [size] ピクセルのサムネイル。読めなければ null。
  Future<Uint8List?> thumbnail(String id, int size) =>
      _library.thumbnail(id, size: size).catchError((Object _) => null);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

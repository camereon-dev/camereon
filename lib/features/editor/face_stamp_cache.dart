import 'dart:async';

import '../../core/photo/face_stamp.dart';
import '../../services/photo_picker_service.dart';

/// 写真を選んだ結果。[stamp] は選んだ写真を読めたときだけある。
typedef PickedStamp = ({bool cancelled, FaceStamp? stamp});

/// 編集画面で顔に重ねる画像を作って持つ。絵文字は1回だけ作り、選んだ写真は残す。
/// 取り消しの履歴からも描くので、画面を閉じる（[dispose]）まで手放さない。
class FaceStampCache {
  FaceStampCache(this._renderer, this._picker);

  final StampRenderer _renderer;
  final PhotoPickerService _picker;
  final Map<String, Future<FaceStamp>> _emoji = {};
  final List<FaceStamp> _photos = [];
  bool _picking = false;
  bool _disposed = false;

  /// この画面で選んだ写真。新しいものが先。
  List<FaceStamp> get photos => List.unmodifiable(_photos.reversed);

  /// 端末の写真選択画面を開いている。
  bool get picking => _picking;

  /// [emoji] の画像。作れなかったときは null。
  Future<FaceStamp?> emoji(String emoji) async {
    final pending = _emoji[emoji] ??= Future.sync(() => _renderer.emoji(emoji));
    try {
      final stamp = await pending;
      return _disposed ? null : stamp;
    } catch (_) {
      // 次に押したときに作り直せるよう、失敗は覚えない
      _emoji.removeWhere((_, value) => identical(value, pending));
      return null;
    }
  }

  /// 端末の選択画面で写真を1枚選び、丸く切り抜いた画像にする。
  /// 選択画面を開けない・読めない写真は、キャンセルではない null で返す。
  Future<PickedStamp> pickPhoto() async {
    if (_picking || _disposed) return (cancelled: true, stamp: null);
    _picking = true;
    try {
      final bytes = await _picker.pick();
      if (bytes == null || _disposed) return (cancelled: true, stamp: null);
      final stamp = await _renderer.photo(bytes);
      if (stamp == null) return (cancelled: false, stamp: null);
      if (_disposed) {
        stamp.dispose();
        return (cancelled: true, stamp: null);
      }
      _photos.add(stamp);
      return (cancelled: false, stamp: stamp);
    } catch (_) {
      return (cancelled: false, stamp: null);
    } finally {
      _picking = false;
    }
  }

  void dispose() {
    _disposed = true;
    for (final pending in _emoji.values) {
      unawaited(pending.then((stamp) => stamp.dispose(), onError: (_) {}));
    }
    _emoji.clear();
    for (final stamp in _photos) {
      stamp.dispose();
    }
    _photos.clear();
  }
}

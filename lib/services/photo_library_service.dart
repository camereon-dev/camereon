import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// アプリが写真ライブラリを読み取れる範囲。
enum LibraryAccess { granted, limited, denied, unknown }

/// 写真ライブラリを新しい順に表示し、選ばれた写真を編集用に読み取る。
class PhotoLibraryService {
  PhotoLibraryService({MethodChannel? channel})
    : _channel =
          channel ??
          (defaultTargetPlatform == TargetPlatform.android
              ? null
              : const MethodChannel('dev.camereon/photo_library'));

  final MethodChannel? _channel;

  // スクロールで同じ写真を何度も読み込まないようにする。
  final _thumbnails = <String, Uint8List>{};
  static const _cachedThumbnails = 400;

  static LibraryAccess _access(Object? value) => switch (value) {
    'granted' => LibraryAccess.granted,
    'limited' => LibraryAccess.limited,
    'denied' => LibraryAccess.denied,
    _ => LibraryAccess.unknown,
  };

  /// 一覧ボタンに表示する最新写真を読み取り、初回は [request] に応じて許可を求める。
  Future<({LibraryAccess access, Uint8List? bytes})> latestThumbnail({
    required int size,
    required bool request,
  }) async {
    final reply = await _channel?.invokeMapMethod<String, Object?>(
      'latestThumbnail',
      {'size': size, 'request': request},
    );
    final bytes = reply?['bytes'];
    return (
      access: _access(reply?['access']),
      bytes: bytes is Uint8List ? bytes : null,
    );
  }

  Future<({LibraryAccess access, List<String> ids})> recent({
    int offset = 0,
    int limit = 120,
  }) async {
    final reply = await _channel?.invokeMapMethod<String, Object?>('recent', {
      'offset': offset,
      'limit': limit,
    });
    return (
      access: _access(reply?['access']),
      ids: [for (final id in reply?['ids'] as List? ?? const []) '$id'],
    );
  }

  Uint8List? cachedThumbnail(String id) => _thumbnails[id];

  Future<Uint8List?> thumbnail(String id, {int size = 256}) async {
    final cached = _thumbnails.remove(id);
    if (cached != null) return _thumbnails[id] = cached;
    final bytes = await _channel?.invokeMethod<Uint8List>('thumbnail', {
      'id': id,
      'size': size,
    });
    if (bytes == null) return null;
    _thumbnails[id] = bytes;
    if (_thumbnails.length > _cachedThumbnails) {
      _thumbnails.remove(_thumbnails.keys.first);
    }
    return bytes;
  }

  Future<Uint8List> image(String id) async {
    final bytes = await _channel?.invokeMethod<Uint8List>('image', {'id': id});
    if (bytes == null || bytes.isEmpty) {
      throw PlatformException(code: 'failed', message: 'Photo is empty');
    }
    return bytes;
  }
}

/// 編集画面をすぐ開けるように、バイト列が必要になってから写真を読み取る。
class LibraryPhoto extends XFile {
  LibraryPhoto(this.library, this.id) : super('', name: 'library_photo');

  final PhotoLibraryService library;
  final String id;

  late final Future<Uint8List> _bytes = library.image(id);

  @override
  Future<Uint8List> readAsBytes() => _bytes;
}

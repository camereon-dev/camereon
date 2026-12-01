import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 撮影した加工前の写真（一時ファイル）を消す。端末に残すのは隠した写真だけにするため。
class CaptureFilesService {
  CaptureFilesService({Future<Directory> Function()? directory})
    : _directory = directory ?? _captureDirectory;

  final Future<Directory> Function() _directory;

  // camera プラグインの書き出し先: Android はキャッシュ、iOS は tmp/camera/pictures
  static Future<Directory> _captureDirectory() async => Platform.isIOS
      ? Directory('${Directory.systemTemp.path}/camera/pictures')
      : await getTemporaryDirectory();

  // 利用者の写真を消さないよう、プラグインが付ける名前のファイルだけを対象にする
  static bool _isCapture(String name) =>
      name.startsWith('CAP') && name.endsWith('.jpg');

  /// 撮影した写真なら消す。写真一覧や選択画面の写真（パスがない）には何もしない。
  Future<void> delete(XFile photo) async {
    if (photo.path.isEmpty || !_isCapture(photo.name)) return;
    try {
      await File(photo.path).delete();
    } catch (e) {
      debugPrint('camera: failed to delete a capture: ${e.runtimeType}');
    }
  }

  /// 前回の異常終了や撮影直後の画面の破棄で残った撮影ファイルを消す。
  Future<void> deleteLeftovers() async {
    try {
      final captures = await _directory();
      if (!await captures.exists()) return;
      await for (final entity in captures.list(followLinks: false)) {
        if (entity is File && _isCapture(entity.uri.pathSegments.last)) {
          await entity.delete();
        }
      }
    } catch (e) {
      debugPrint(
        'camera: failed to delete leftover captures: ${e.runtimeType}',
      );
    }
  }
}

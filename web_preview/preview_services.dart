import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/photo/image_photo_processor.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_saver.dart';
import 'package:camereon/core/photo/photo_sharer.dart';
import 'package:camereon/services/app_info_service.dart';
import 'package:camereon/services/app_services.dart';
import 'package:camereon/services/capture_files_service.dart';
import 'package:camereon/services/photo_library_service.dart';
import 'package:camereon/services/photo_picker_service.dart';
import 'package:flutter/foundation.dart';

import 'sample_text_recognizer.dart';

/// Web プレビューで端末の機能の代わりに使うもの。写真の入口はすべてサンプル写真になり、
/// 保存・共有した画像は [onOutput] に渡す。隠す範囲の焼き込みと検出の判定はアプリと同じものを使う。
AppServices previewServices({
  required Uint8List sample,
  required ValueChanged<RedactedJpeg> onOutput,
  required String version,
}) => AppServices(
  captures: _NoCaptureFiles(),
  picker: _SamplePicker(sample),
  library: _SampleLibrary(sample),
  saver: _OutputSaver(onOutput),
  sharer: _OutputSharer(onOutput),
  faces: const _NoFaces(),
  text: const SampleTextRecognizer(),
  // Web の画像デコーダーは寸法を先に読めないので、読み込みも書き出しと同じ Dart の処理にする
  processor: ImagePhotoProcessor(),
  appInfo: _PreviewAppInfo(version),
);

// 撮影結果はメモリ上のサンプル写真なので、消す一時ファイルがない
class _NoCaptureFiles extends CaptureFilesService {
  @override
  Future<void> delete(XFile photo) async {}

  @override
  Future<void> deleteLeftovers() async {}
}

class _SamplePicker extends PhotoPickerService {
  const _SamplePicker(this._photo);
  final Uint8List _photo;

  @override
  Future<Uint8List?> pick() async => _photo;
}

/// 写真一覧の並びを確かめられるよう、サンプル写真を数枚並べる。
class _SampleLibrary extends PhotoLibraryService {
  _SampleLibrary(this._photo);
  final Uint8List _photo;
  static const _count = 6;

  @override
  Future<({LibraryAccess access, Uint8List? bytes})> latestThumbnail({
    required int size,
    required bool request,
  }) async => (access: LibraryAccess.granted, bytes: _photo);

  @override
  Future<({LibraryAccess access, List<String> ids})> recent({
    int offset = 0,
    int limit = 120,
  }) async => (
    access: LibraryAccess.granted,
    ids: [
      for (var i = offset; i < _count && i < offset + limit; i++) 'sample-$i',
    ],
  );

  @override
  Uint8List? cachedThumbnail(String id) => _photo;

  @override
  Future<Uint8List?> thumbnail(String id, {int size = 256}) async => _photo;

  @override
  Future<Uint8List> image(String id) async => _photo;
}

class _OutputSaver implements PhotoSaver {
  const _OutputSaver(this._onOutput);
  final ValueChanged<RedactedJpeg> _onOutput;

  @override
  Future<SaveResult> save(RedactedJpeg jpeg) async {
    _onOutput(jpeg);
    return const SaveSucceeded();
  }
}

class _OutputSharer implements PhotoSharer {
  const _OutputSharer(this._onOutput);
  final ValueChanged<RedactedJpeg> _onOutput;

  @override
  Future<bool> share(RedactedJpeg jpeg) async {
    _onOutput(jpeg);
    return true;
  }

  // 保存した画像はプレビューの「書き出した画像」の欄に出ている
  @override
  Future<bool> open() async => true;
}

// ML Kit を使えないので顔は見つけない。顔の隠し方は手で塗って確かめる
class _NoFaces implements PhotoFaceDetector {
  const _NoFaces();

  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async => const [];
}

class _PreviewAppInfo extends AppInfoService {
  const _PreviewAppInfo(this._name);
  final String _name;

  @override
  Future<(String, String)> version() async => (_name, 'web');
}

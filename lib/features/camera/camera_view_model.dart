import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../../core/photo/photo_images.dart';
import '../../core/settings/app_settings.dart';
import '../../repositories/settings_repository.dart';
import '../../services/app_services.dart';
import '../../services/camera_service.dart';
import '../../services/capture_files_service.dart';
import '../../services/device_rotation_service.dart';
import '../../services/photo_library_service.dart';
import '../../services/photo_picker_service.dart';
import '../../services/sample_photo_service.dart';
import '../../services/system_settings_service.dart';
import 'library_thumbnail.dart';

export '../../services/camera_service.dart' show CameraIssue;

/// [photo] の編集画面を開き、閉じたら完了する。開けなかったら false を返す。
/// 画面遷移は画面にしかできないので、画面から渡す。
typedef EditPhoto = Future<bool> Function(
  XFile photo, {
  Uint8List? placeholder,
});

/// 撮影・写真一覧・選択画面・サンプルから写真を受け取り、編集画面へ渡す。
/// 一度に1つしか動かさず（[busy]）、編集中はカメラを閉じておく。
class CameraViewModel extends ChangeNotifier {
  CameraViewModel({
    required this._camera,
    required this._thumbnail,
    required this.rotation,
    required this._library,
    required this._picker,
    required this._sample,
    required this._captures,
    required this._systemSettings,
    required this._settings,
  }) {
    _camera.addListener(notifyListeners);
    _thumbnail.addListener(notifyListeners);
    _settings.addListener(_settingsChanged);
  }

  /// [thumbnailSide] は写真一覧ボタンの画像の一辺（ピクセル）。
  factory CameraViewModel.of(
    AppServices services,
    SettingsRepository settings, {
    required int thumbnailSide,
  }) => CameraViewModel(
    camera: services.camera(resolution: settings.value.resolution),
    thumbnail: LibraryThumbnail(services.library, side: thumbnailSide),
    rotation: services.rotation(),
    library: services.library,
    picker: services.picker,
    sample: services.sample,
    captures: services.captures,
    systemSettings: services.systemSettings,
    settings: settings,
  );

  final CameraSessionService _camera;
  final LibraryThumbnail _thumbnail;

  /// 端末の持ち方。アイコンをこれに合わせて回す。
  final DeviceRotationService rotation;
  final PhotoLibraryService _library;
  final PhotoPickerService _picker;
  final SamplePhotoService _sample;
  final CaptureFilesService _captures;
  final SystemSettingsService _systemSettings;
  final SettingsRepository _settings;

  bool _busy = false;
  bool _editing = false;
  bool _resumed = true;
  bool _disposed = false;

  // --- 状態 ---

  /// プレビューに使う開いたカメラ。閉じている・開く途中・失敗のときは null。
  CameraController? get preview => _camera.controller;
  CameraIssue? get issue => _camera.issue;
  bool get canSwitch => _camera.canSwitch;

  /// 撮影・選択・編集の途中。この間はほかの操作を始めない。
  bool get busy => _busy;
  bool get canTakePicture => preview != null && !_busy;

  /// 写真一覧ボタンの画像。null ならふつうのアイコンを出す。
  ui.Image? get thumbnail => _thumbnail.image;

  /// 写真の一覧を読む権限があり、アプリ内の写真一覧を開ける。
  bool get canBrowse => _thumbnail.canBrowse;
  AppSettings get settings => _settings.value;

  // --- カメラ ---

  /// カメラを開いてから写真一覧ボタンを更新する。権限の確認を2つ同時に出さないため。
  void openCamera() {
    unawaited(
      _camera.open().then((current) {
        if (!_disposed && current) unawaited(_thumbnail.refresh());
      }),
    );
  }

  /// アプリが隠れたらカメラを閉じ、戻ったら開く。
  /// 権限の確認でも inactive になるので、inactive では何もしない。
  void lifecycleChanged(ui.AppLifecycleState state) {
    _resumed = state == ui.AppLifecycleState.resumed;
    switch (state) {
      case ui.AppLifecycleState.hidden:
      case ui.AppLifecycleState.paused:
        if (!_camera.closed) _camera.close();
      case ui.AppLifecycleState.resumed:
        if (_camera.closed && !_editing) openCamera();
      case ui.AppLifecycleState.inactive:
      case ui.AppLifecycleState.detached:
        break;
    }
  }

  void switchLens() {
    if (!_busy) _camera.switchLens();
  }

  /// カメラの権限を変えてもらうため、端末の設定でアプリのページを開く。
  Future<void> openSystemSettings() => _systemSettings.open();

  void _settingsChanged() {
    // 権限の確認を出し直さないよう、閉じた・失敗したカメラはここでは開き直さない
    if (_camera.setResolution(_settings.value.resolution) &&
        _camera.issue == null &&
        !_camera.closed &&
        !_editing) {
      openCamera();
      return;
    }
    notifyListeners();
  }

  // --- 写真の受け取り（失敗したら false を返す） ---

  /// 撮影して編集画面を開く。
  Future<bool> takePicture(EditPhoto edit) => _run(() async {
    if (preview == null) return true;
    final XFile photo;
    try {
      // Android は画面を縦に固定していてプラグインが常に縦とみなすので、持っている向きを渡す
      // iOS は向きを返さないが、プラグインが端末の向きに合わせて撮る
      photo = await _camera.takePicture(
        orientation: rotation.known ? rotation.captureOrientation : null,
      );
    } catch (e) {
      debugPrint('camera: failed to take picture: $e');
      if (e is TimeoutException && !_disposed) openCamera();
      return false;
    }
    await _edit(photo, edit);
    return true;
  });

  /// アプリ内の写真一覧で選んだ写真を編集する。
  Future<void> editLibraryPhoto(
    String id,
    EditPhoto edit, {
    Uint8List? placeholder,
  }) async {
    await _run(() async {
      await _edit(LibraryPhoto(_library, id), edit, placeholder: placeholder);
      return true;
    });
  }

  /// 端末の写真選択画面で選んだ写真を編集する。
  Future<bool> pickElsewhere(EditPhoto edit) => _run(() async {
    final Uint8List? bytes;
    try {
      bytes = await _picker.pick();
    } catch (_) {
      return false;
    }
    if (bytes == null) return true;
    await _edit(XFile.fromData(bytes, name: 'selected_photo'), edit);
    return true;
  });

  /// 同梱のサンプル写真を編集する。
  Future<bool> openSample(EditPhoto edit) => _run(() async {
    final XFile photo;
    try {
      photo = await _sample.load();
    } catch (e) {
      debugPrint('camera: failed to open sample: $e');
      return false;
    }
    await _edit(photo, edit);
    return true;
  });

  /// 編集画面で保存した写真を、写真一覧ボタンに出す。
  void showSaved(RedactedJpeg jpeg) => unawaited(
    _thumbnail.show(jpeg.bytes, portrait: jpeg.width <= jpeg.height),
  );

  /// 写真の受け取りを1つずつ動かす。動いている間のほかの呼び出しは何もしない。
  Future<bool> _run(Future<bool> Function() work) async {
    if (_busy) return true;
    _busy = true;
    notifyListeners();
    try {
      return await work();
    } finally {
      if (!_disposed) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> _edit(
    XFile photo,
    EditPhoto edit, {
    Uint8List? placeholder,
  }) async {
    // 編集画面が受け取らなかった撮影は、加工前の写真が残らないようここで消す
    if (_disposed) return _captures.delete(photo);
    // 開く途中のカメラも閉じる。閉じ終わりを待つと遅いので、編集画面はすぐ開く
    final hadCamera = _camera.issue == null && !_camera.closed;
    if (hadCamera) _camera.close();
    _editing = true;
    var opened = false;
    try {
      opened = await edit(photo, placeholder: placeholder);
    } finally {
      if (!opened) unawaited(_captures.delete(photo));
      _editing = false;
      if (!_disposed && (hadCamera || _camera.closed) && _resumed) {
        openCamera();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(_settingsChanged);
    _camera
      ..removeListener(notifyListeners)
      ..dispose();
    _thumbnail
      ..removeListener(notifyListeners)
      ..dispose();
    rotation.dispose();
    super.dispose();
  }
}

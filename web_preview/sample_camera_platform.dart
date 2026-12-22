import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 端末のカメラの代わりに、サンプル写真を映して撮影結果として返す。
/// ブラウザのカメラ許可を求めず、誰が開いても同じ写真で確かめられるようにする。
class SampleCameraPlatform extends CameraPlatform {
  SampleCameraPlatform(this._photo);

  final Uint8List _photo;
  int _nextId = 0;

  static const _back = CameraDescription(
    name: 'sample',
    lensDirection: CameraLensDirection.back,
    sensorOrientation: 90,
  );

  @override
  Future<List<CameraDescription>> availableCameras() async => const [_back];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async => _nextId++;

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  // 端末のセンサーと同じ横長の大きさを伝え、縦持ちの 3:4 で映す
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          1600,
          1200,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  // camera プラグインが最初のエラーを待ち続けるので、閉じないストリームを返す
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>().stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Future<void> lockCaptureOrientation(
    int cameraId,
    DeviceOrientation orientation,
  ) async {}

  @override
  Future<void> unlockCaptureOrientation(int cameraId) async {}

  @override
  Widget buildPreview(int cameraId) =>
      Image.memory(_photo, fit: BoxFit.cover, gaplessPlayback: true);

  @override
  Future<XFile> takePicture(int cameraId) async => XFile.fromData(
    _photo,
    name: 'camereon_preview.png',
    mimeType: 'image/png',
  );

  @override
  Future<void> dispose(int cameraId) async {}
}

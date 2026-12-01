import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const backCamera = CameraDescription(
  name: 'back',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);
const frontCamera = CameraDescription(
  name: 'front',
  lensDirection: CameraLensDirection.front,
  sensorOrientation: 270,
);

/// 端末のカメラの代わりに、プレビューと撮影結果を返す
class FakeCameraPlatform extends CameraPlatform {
  FakeCameraPlatform({
    this.cameras = const [backCamera, frontCamera],
    this.error,
  });

  final List<CameraDescription> cameras;
  final CameraException? error;
  final opened = <String>[];
  // One entry per attempt to open a camera, including failed attempts.
  final presets = <ResolutionPreset?>[];
  final captureOrientations = <DeviceOrientation>[];
  final orientationChanges =
      StreamController<DeviceOrientationChangedEvent>.broadcast();
  int pictures = 0;
  final disposed = <int>[];
  int _nextId = 0;

  @override
  Future<List<CameraDescription>> availableCameras() async => cameras;

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async {
    presets.add(mediaSettings?.resolutionPreset);
    if (error != null) throw error!;
    opened.add(cameraDescription.name);
    return _nextId++;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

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

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>().stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      orientationChanges.stream;

  @override
  Future<void> lockCaptureOrientation(
    int cameraId,
    DeviceOrientation orientation,
  ) async {
    captureOrientations.add(orientation);
  }

  @override
  Widget buildPreview(int cameraId) =>
      ColoredBox(color: Colors.grey, key: ValueKey('preview-$cameraId'));

  @override
  Future<XFile> takePicture(int cameraId) async {
    pictures++;
    return XFile('/nonexistent/camereon-test.jpg');
  }

  @override
  Future<void> dispose(int cameraId) async {
    disposed.add(cameraId);
  }
}

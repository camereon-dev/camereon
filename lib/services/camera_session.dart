import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/settings/app_settings.dart';

const _presets = {
  CameraResolution.hd: ResolutionPreset.high,
  CameraResolution.fullHd: ResolutionPreset.veryHigh,
  CameraResolution.uhd: ResolutionPreset.ultraHigh,
};

/// Why the camera could not open.
enum CameraIssue {
  permissionDenied,
  permissionSettingsRequired,
  permissionRestricted,
  noCamera,
  failed,
}

/// The live camera: which lens, opening and closing it, and taking a picture.
///
/// Opening and closing a camera fail if they overlap, so they run one after
/// another; each open or close starts a new session and the results of older
/// ones are dropped. All use of the camera plugin is here.
class CameraSession extends ChangeNotifier {
  CameraSession({required this._resolution});

  List<CameraDescription> _cameras = const [];
  CameraDescription? _selected;
  CameraController? _controller;
  CameraIssue? _issue;
  CameraResolution _resolution;
  int _session = 0;
  Future<void> _task = Future.value();
  bool _closed = false;
  bool _disposed = false;

  /// The open camera, or null while closed, opening or failed.
  CameraController? get controller => _controller;
  CameraIssue? get issue => _issue;

  /// Closed on purpose (in the background or while editing), not failed.
  bool get closed => _closed;

  /// There is a lens facing the other way to switch to.
  bool get canSwitch =>
      _cameras.map((camera) => camera.lensDirection).toSet().length > 1;

  /// Uses [resolution] from the next open. Returns whether it changed.
  bool setResolution(CameraResolution resolution) {
    if (resolution == _resolution) return false;
    _resolution = resolution;
    return true;
  }

  /// Opens the camera, closing any open one first. Completes once this open
  /// has finished or failed, with whether it is still the latest request.
  Future<bool> open() {
    final session = ++_session;
    _closed = false;
    final previous = _controller;
    _controller = null;
    _issue = null;
    notifyListeners();
    _release(previous);
    _task = _task.then((_) => _start(session));
    return _task.then((_) => !_disposed && session == _session);
  }

  /// Releases the camera, e.g. while the app is hidden or a photo is edited.
  void close() {
    _session++;
    _closed = true;
    final previous = _controller;
    _controller = null;
    notifyListeners();
    _release(previous);
  }

  /// Switches between the front and back camera.
  void switchLens() {
    final current = _selected;
    if (current == null || !canSwitch) return;
    _selected = _cameras.firstWhere(
      (camera) => camera.lensDirection != current.lensDirection,
    );
    unawaited(open());
  }

  /// Takes a picture with the open camera. [orientation] fixes the capture
  /// orientation first when the platform reports how the phone is held.
  /// Throws a [TimeoutException] if the camera stops responding.
  Future<XFile> takePicture({DeviceOrientation? orientation}) async {
    final controller = _controller;
    if (controller == null) throw StateError('Camera is not open');
    if (orientation != null) {
      try {
        await controller.lockCaptureOrientation(orientation);
      } catch (e) {
        debugPrint('camera: could not set capture orientation: $e');
      }
    }
    // The shutter must never stay disabled because the camera hung.
    return controller.takePicture().timeout(const Duration(seconds: 10));
  }

  void _release(CameraController? controller) {
    if (controller == null) return;
    _task = _task.then((_) => controller.dispose()).catchError((Object e) {
      debugPrint('camera: failed to dispose: $e');
    });
  }

  Future<void> _start(int session) async {
    if (session != _session) return;
    CameraController? controller;
    try {
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (session != _session) return;
      if (_cameras.isEmpty) {
        _issue = CameraIssue.noCamera;
        notifyListeners();
        return;
      }
      final description = _selected ??= _cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );
      controller = CameraController(
        description,
        _presets[_resolution]!,
        enableAudio: false,
      );
      await controller.initialize();
      if (session != _session) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      notifyListeners();
    } catch (e) {
      debugPrint('camera: failed to open: $e');
      try {
        await controller?.dispose();
      } catch (_) {
        // A camera that failed to open may also fail to close; nothing shows.
      }
      if (session != _session) return;
      _issue = switch (e) {
        CameraException(code: 'CameraAccessDenied') =>
          CameraIssue.permissionDenied,
        CameraException(code: 'CameraAccessDeniedWithoutPrompt') =>
          CameraIssue.permissionSettingsRequired,
        CameraException(code: 'CameraAccessRestricted') =>
          CameraIssue.permissionRestricted,
        _ => CameraIssue.failed,
      };
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _session++;
    _release(_controller);
    _controller = null;
    super.dispose();
  }
}

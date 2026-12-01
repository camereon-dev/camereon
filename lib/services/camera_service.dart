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

/// カメラを開けなかった理由。
enum CameraIssue {
  permissionDenied,
  permissionSettingsRequired,
  permissionRestricted,
  noCamera,
  failed,
}

/// カメラの開け閉め・レンズの切り替え・撮影。camera プラグインはここでだけ使う。
/// 開け閉めが重なると失敗するので順に動かし、古い要求の結果は捨てる。
class CameraSessionService extends ChangeNotifier {
  CameraSessionService({required this._resolution});

  List<CameraDescription> _cameras = const [];
  CameraDescription? _selected;
  CameraController? _controller;
  CameraIssue? _issue;
  CameraResolution _resolution;
  int _session = 0;
  Future<void> _task = Future.value();
  bool _closed = false;
  bool _disposed = false;

  /// 開いたカメラ。閉じている・開く途中・失敗のときは null。
  CameraController? get controller => _controller;
  CameraIssue? get issue => _issue;

  /// 失敗ではなく、裏に回ったときや編集中にわざと閉じている。
  bool get closed => _closed;

  /// 反対向きのレンズがあり、切り替えられる。
  bool get canSwitch =>
      _cameras.map((camera) => camera.lensDirection).toSet().length > 1;

  /// 次に開くときから [resolution] を使う。変わったら true を返す。
  bool setResolution(CameraResolution resolution) {
    if (resolution == _resolution) return false;
    _resolution = resolution;
    return true;
  }

  /// 開いているカメラを閉じてから開く。
  /// 開き終わるか失敗したら、これがまだ最新の要求かどうかを返す。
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

  /// アプリが隠れたときや編集中に、カメラを手放す。
  void close() {
    _session++;
    _closed = true;
    final previous = _controller;
    _controller = null;
    notifyListeners();
    _release(previous);
  }

  /// 前と後ろのカメラを切り替える。
  void switchLens() {
    final current = _selected;
    if (current == null || !canSwitch) return;
    _selected = _cameras.firstWhere(
      (camera) => camera.lensDirection != current.lensDirection,
    );
    unawaited(open());
  }

  /// 開いているカメラで撮る。[orientation] があれば、撮る前にその向きに固定する。
  /// カメラが応答しなくなったら [TimeoutException] を投げる。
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
    // カメラが固まってもシャッターが押せないままにならないよう、時間を区切る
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
        // 開けなかったカメラは閉じるのにも失敗しうるが、利用者に見せることはない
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

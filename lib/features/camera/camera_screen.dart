import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/detection/japanese_address_detector.dart';
import '../../core/detection/region_detector.dart';
import '../../core/photo/photo_images.dart';
import '../../services/app_services.dart';
import '../../services/device_rotation.dart';
import '../../services/photo_library.dart';
import '../editor/photo_editor_screen.dart';
import '../settings/settings_screen.dart';
import '../settings/settings_store.dart';
import 'camera_session.dart';
import 'library_screen.dart';
import 'library_thumbnail.dart';
import 'widgets/camera_buttons.dart';
import 'widgets/camera_layout.dart';
import 'widgets/camera_message.dart';

/// 起動直後に表示するカメラ画面。開いたらすぐにプレビューを始めて撮影できる。
///
/// カメラの起動・終了は [CameraSession]、左下のサムネイルは
/// [LibraryThumbnail] が持つ。この画面は写真の入口（撮影・写真一覧・
/// システムの選択画面・サンプル）から編集画面へ渡すことと、配置を担当する。
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.settings, this.services});

  /// 起動をまたいで保存される設定。渡さない場合はこの起動の間だけ既定値を使う。
  final SettingsController? settings;

  /// 端末の機能（写真ライブラリ・保存・検出など）。渡さない場合は実機のもの。
  final AppServices? services;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  SettingsController? _ownedSettings;
  late final SettingsController _settings =
      widget.settings ??
      (_ownedSettings = SettingsController(MemorySettingsStore()));
  late final AppServices _services = widget.services ?? AppServices();
  late final _camera = CameraSession(resolution: _settings.value.resolution);
  final _rotation = DeviceRotation();
  late final PhotoLibrary _library = _services.library;
  late final _thumbnail = LibraryThumbnail(
    _library,
    side: (3 * LibraryButton.size).round(),
  );
  bool _isCapturing = false;
  bool _editingPhoto = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_settingsChanged);
    _camera.addListener(_changed);
    _thumbnail.addListener(_changed);
    _openCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settings.removeListener(_settingsChanged);
    _ownedSettings?.dispose();
    _camera
      ..removeListener(_changed)
      ..dispose();
    _thumbnail
      ..removeListener(_changed)
      ..dispose();
    _rotation.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _settingsChanged() {
    // 閉じている・開けなかったカメラは、次に開くときに新しい解像度を使う。
    // 権限の確認を出し直さないよう、ここでは開き直さない。
    if (_camera.setResolution(_settings.value.resolution) &&
        _camera.issue == null &&
        !_camera.closed &&
        !_editingPhoto) {
      _openCamera();
      return;
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      // 権限ダイアログでも inactive・resumed になるため、
      // 画面が隠れたときだけ解放し、戻ってきたら開き直す
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (!_camera.closed) _camera.close();
      case AppLifecycleState.resumed:
        if (_camera.closed && !_editingPhoto) _openCamera();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Opens the camera, then refreshes the library button: after the camera's
  /// own permission prompt, never alongside it.
  void _openCamera() {
    unawaited(
      _camera.open().then((current) {
        if (mounted && current) unawaited(_thumbnail.refresh());
      }),
    );
  }

  void _switchCamera() {
    if (!_isCapturing) _camera.switchLens();
  }

  /// Runs one way of getting a photo; only one runs at a time.
  Future<void> _capturing(Future<void> Function() work) async {
    if (_isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  void _notify(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _takePicture() => _capturing(() async {
    if (_camera.controller == null) return;
    try {
      // Android は画面が縦固定なので、カメラプラグインの向きは常に縦になる。
      // 実際に持っている向きで撮るよう、撮影直前にセンサーの向きを指定する。
      // 向きが届かない iOS はプラグインが実際の向きで撮るので固定しない。
      final photo = await _camera.takePicture(
        orientation: _rotation.known ? _rotation.captureOrientation : null,
      );
      if (!mounted) return;
      await _editPhoto(photo);
    } catch (e) {
      debugPrint('camera: failed to take picture: $e');
      if (!mounted) return;
      _notify('撮影できませんでした。もう一度お試しください。');
      if (e is TimeoutException) _openCamera();
    }
  });

  Future<void> _openSample() => _capturing(() async {
    try {
      final data = await rootBundle.load('assets/sample/parcel_ja.png');
      if (!mounted) return;
      await _editPhoto(
        XFile.fromData(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          mimeType: 'image/png',
          name: 'camereon_sample.png',
        ),
      );
    } catch (e) {
      debugPrint('camera: failed to open sample: $e');
      if (mounted) _notify('サンプルを開けませんでした。もう一度お試しください。');
    }
  });

  /// Opens the in-app library grid when the app may list photos, otherwise
  /// (or on request from the grid) the system picker.
  Future<void> _openPhoto() async {
    if (_isCapturing) return;
    if (_thumbnail.canBrowse) {
      final choice = await Navigator.of(context).push<LibraryChoice>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => LibraryScreen(library: _library),
        ),
      );
      if (!mounted || _isCapturing) return;
      switch (choice) {
        case LibraryPick(:final id, :final thumbnail):
          await _capturing(
            () =>
                _editPhoto(LibraryPhoto(_library, id), placeholder: thumbnail),
          );
          return;
        case LibraryPickElsewhere():
          break;
        case null:
          return;
      }
    }
    await _pickWithSystemPicker();
  }

  Future<void> _pickWithSystemPicker() => _capturing(() async {
    try {
      final bytes = await _services.picker.pick();
      if (bytes == null || !mounted) return;
      await _editPhoto(XFile.fromData(bytes, name: 'selected_photo'));
    } catch (_) {
      if (mounted) _notify('写真を開けませんでした。別の写真でお試しください。');
    }
  });

  Future<void> _editPhoto(
    XFile photo, {
    List<RegionCandidate> Function(SourcePhoto)? initialCandidates,
    Uint8List? placeholder,
  }) async {
    var hadCamera = false;
    _editingPhoto = true;
    try {
      // Release the live stream, including a camera still opening, but open
      // the editor right away: closing the camera can take a moment.
      hadCamera = _camera.issue == null && !_camera.closed;
      if (hadCamera) _camera.close();
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PhotoEditorScreen(
            photo: photo,
            placeholder: placeholder,
            initialCandidates: initialCandidates,
            saver: _services.saver,
            sharer: _services.sharer,
            faceDetector: _services.faces,
            addressDetector: JapaneseAddressDetector(
              recognizer: _services.text,
              addressMode: _settings.value.addressMode,
            ),
            systemSettings: _services.systemSettings,
            autoHideKinds: _settings.value.autoHideKinds,
            onSaved: (jpeg) => _thumbnail.show(
              jpeg.bytes,
              portrait: jpeg.width <= jpeg.height,
            ),
          ),
        ),
      );
    } finally {
      _editingPhoto = false;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (mounted &&
          (hadCamera || _camera.closed) &&
          (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
        _openCamera();
      }
    }
  }

  Future<void> _openSettings() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SettingsScreen(
        settings: _settings,
        appInfo: _services.appInfo,
        onOpenSample: () => unawaited(_openSample()),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final controller = _camera.controller;
    final issue = _camera.issue;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: CameraLayout(
            previewAspectRatio: issue == null && controller != null
                ? 1 / controller.value.aspectRatio
                : null,
            preview: issue != null
                ? CameraMessage(
                    issue: issue,
                    onRetry: _openCamera,
                    onOpenSettings: _services.systemSettings.open,
                  )
                : controller == null
                ? const SizedBox.expand()
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      controller.buildPreview(),
                      if (_settings.value.showGrid)
                        const IgnorePointer(
                          child: CustomPaint(
                            key: ValueKey('camera-grid'),
                            painter: CameraGridPainter(),
                          ),
                        ),
                    ],
                  ),
            topBar: ValueListenableBuilder<int>(
              valueListenable: _rotation,
              builder: (context, _, _) => Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: RoundButton(
                    label: '設定',
                    icon: Icons.settings_outlined,
                    size: 44,
                    turns: _rotation.iconTurns,
                    onPressed: _isCapturing ? null : _openSettings,
                  ),
                ),
              ),
            ),
            controls: ValueListenableBuilder<int>(
              valueListenable: _rotation,
              builder: (context, _, _) => Row(
                children: [
                  Expanded(
                    child: Center(
                      child: LibraryButton(
                        thumbnail: _thumbnail.image,
                        turns: _rotation.iconTurns,
                        onPressed: _isCapturing ? null : _openPhoto,
                      ),
                    ),
                  ),
                  ShutterButton(
                    onPressed: controller != null && !_isCapturing
                        ? _takePicture
                        : null,
                  ),
                  Expanded(
                    child: Center(
                      child: RoundButton(
                        label: 'カメラを切り替える',
                        icon: Icons.cameraswitch_rounded,
                        iconKey: const ValueKey('camera-switch-icon'),
                        turns: _rotation.iconTurns,
                        onPressed:
                            issue == null && _camera.canSwitch && !_isCapturing
                            ? _switchCamera
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

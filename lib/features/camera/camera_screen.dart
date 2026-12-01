import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/app_services.dart';
import '../editor/photo_editor_screen.dart';
import '../settings/settings_screen.dart';
import '../../repositories/settings_repository.dart';
import 'camera_view_model.dart';
import 'library_screen.dart';
import 'widgets/camera_buttons.dart';
import 'widgets/camera_layout.dart';
import 'widgets/camera_message.dart';

/// 起動直後に表示するカメラ画面。開いたらすぐにプレビューを始めて撮影できる。
///
/// 状態と段取り（カメラの開閉、撮影、写真の入口、編集中のカメラの解放）は
/// [CameraViewModel] が持つ。この画面は配置、メッセージ、画面遷移だけを担当する。
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  late final _camera = CameraViewModel.of(
    context.read<AppServices>(),
    context.read<SettingsRepository>(),
    thumbnailSide: (3 * LibraryButton.size).round(),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera.addListener(_changed);
    _camera.openCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _camera.lifecycleChanged(state);

  void _notify(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _edit(XFile photo, {Uint8List? placeholder}) async {
    if (!mounted) return;
    final settings = _camera.settings;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(
          photo: photo,
          placeholder: placeholder,
          addressMode: settings.addressMode,
          autoHideKinds: settings.autoHideKinds,
          onSaved: _camera.showSaved,
        ),
      ),
    );
  }

  Future<void> _takePicture() async {
    if (!await _camera.takePicture(_edit) && mounted) {
      _notify('撮影できませんでした。もう一度お試しください。');
    }
  }

  Future<void> _openSample() async {
    if (!await _camera.openSample(_edit) && mounted) {
      _notify('サンプルを開けませんでした。もう一度お試しください。');
    }
  }

  /// Opens the in-app library grid when the app may list photos, otherwise
  /// (or on request from the grid) the system picker.
  Future<void> _openPhoto() async {
    if (_camera.busy) return;
    if (_camera.canBrowse) {
      final choice = await Navigator.of(context).push<LibraryChoice>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const LibraryScreen(),
        ),
      );
      if (!mounted || _camera.busy) return;
      switch (choice) {
        case LibraryPick(:final id, :final thumbnail):
          await _camera.editLibraryPhoto(id, _edit, placeholder: thumbnail);
          return;
        case LibraryPickElsewhere():
          break;
        case null:
          return;
      }
    }
    if (!await _camera.pickElsewhere(_edit) && mounted) {
      _notify('写真を開けませんでした。別の写真でお試しください。');
    }
  }

  Future<void> _openSettings() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          SettingsScreen(onOpenSample: () => unawaited(_openSample())),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final controller = _camera.preview;
    final issue = _camera.issue;
    final rotation = _camera.rotation;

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
                    onRetry: _camera.openCamera,
                    onOpenSettings: _camera.openSystemSettings,
                  )
                : controller == null
                ? const SizedBox.expand()
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      controller.buildPreview(),
                      if (_camera.settings.showGrid)
                        const IgnorePointer(
                          child: CustomPaint(
                            key: ValueKey('camera-grid'),
                            painter: CameraGridPainter(),
                          ),
                        ),
                    ],
                  ),
            topBar: ValueListenableBuilder<int>(
              valueListenable: rotation,
              builder: (context, _, _) => Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: RoundButton(
                    label: '設定',
                    icon: Icons.settings_outlined,
                    size: 44,
                    turns: rotation.iconTurns,
                    onPressed: _camera.busy ? null : _openSettings,
                  ),
                ),
              ),
            ),
            controls: ValueListenableBuilder<int>(
              valueListenable: rotation,
              builder: (context, _, _) => Row(
                children: [
                  Expanded(
                    child: Center(
                      child: LibraryButton(
                        thumbnail: _camera.thumbnail,
                        turns: rotation.iconTurns,
                        onPressed: _camera.busy ? null : _openPhoto,
                      ),
                    ),
                  ),
                  ShutterButton(
                    onPressed: _camera.canTakePicture ? _takePicture : null,
                  ),
                  Expanded(
                    child: Center(
                      child: RoundButton(
                        label: 'カメラを切り替える',
                        icon: Icons.cameraswitch_rounded,
                        iconKey: const ValueKey('camera-switch-icon'),
                        turns: rotation.iconTurns,
                        onPressed:
                            issue == null && _camera.canSwitch && !_camera.busy
                            ? _camera.switchLens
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

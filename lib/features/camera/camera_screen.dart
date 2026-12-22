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

/// 起動直後に開き、すぐ撮影できるカメラ画面。
/// 状態と段取りは [CameraViewModel] が持ち、この画面は配置・メッセージ・画面遷移だけ。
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
    _camera.openCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _camera.lifecycleChanged(state);

  void _notify(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<bool> _edit(XFile photo, {Uint8List? placeholder}) async {
    if (!mounted) return false;
    final settings = _camera.settings;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(
          photo: photo,
          placeholder: placeholder,
          addressMode: settings.addressMode,
          customWords: settings.customWords,
          autoHideKinds: settings.autoHideKinds,
          onSaved: _camera.showSaved,
        ),
      ),
    );
    return true;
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

  /// 権限があればアプリ内の写真一覧を、なければ（または一覧で頼まれたら）端末の選択画面を開く。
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
    final preview = Builder(builder: _buildPreview);
    final topBar = Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _rotatingButton(_buildSettingsButton),
      ),
    );
    final controls = LayoutBuilder(
      builder: (context, layout) => Flex(
        direction: layout.maxHeight > layout.maxWidth
            ? Axis.vertical
            : Axis.horizontal,
        children: [
          Expanded(child: Center(child: _rotatingButton(_buildLibraryButton))),
          Builder(
            builder: (context) => ShutterButton(
              onPressed: context.cameraValue((c) => c.canTakePicture)
                  ? _takePicture
                  : null,
            ),
          ),
          Expanded(child: Center(child: _rotatingButton(_buildSwitchButton))),
        ],
      ),
    );
    return ChangeNotifierProvider.value(
      value: _camera,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Builder(
              builder: (context) {
                final ratio = context.cameraValue((c) {
                  final controller = c.preview;
                  return c.issue == null && controller != null
                      ? 1 / controller.value.aspectRatio
                      : null;
                });
                return CameraLayout(
                  previewAspectRatio: ratio,
                  preview: preview,
                  topBar: topBar,
                  controls: controls,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    final issue = context.cameraValue((c) => c.issue);
    if (issue != null) {
      return CameraMessage(
        issue: issue,
        onRetry: _camera.openCamera,
        onOpenSettings: _camera.openSystemSettings,
      );
    }
    final controller = context.cameraValue((c) => c.preview);
    if (controller == null) return const SizedBox.expand();
    return Stack(
      fit: StackFit.expand,
      children: [
        controller.buildPreview(),
        Builder(
          builder: (context) => context.cameraValue((c) => c.settings.showGrid)
              ? const IgnorePointer(
                  child: CustomPaint(
                    key: ValueKey('camera-grid'),
                    painter: CameraGridPainter(),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _rotatingButton(Widget Function(BuildContext, double) buildButton) =>
      ValueListenableBuilder<int>(
        valueListenable: _camera.rotation,
        builder: (context, _, _) =>
            buildButton(context, _camera.rotation.iconTurns),
      );

  Widget _buildSettingsButton(BuildContext context, double turns) =>
      RoundButton(
        label: '設定',
        icon: Icons.settings_outlined,
        size: 48,
        turns: turns,
        onPressed: context.cameraValue((c) => c.busy) ? null : _openSettings,
      );

  Widget _buildLibraryButton(BuildContext context, double turns) =>
      LibraryButton(
        thumbnail: context.cameraValue((c) => c.thumbnail),
        turns: turns,
        onPressed: context.cameraValue((c) => c.busy) ? null : _openPhoto,
      );

  Widget _buildSwitchButton(BuildContext context, double turns) => RoundButton(
    label: 'カメラを切り替える',
    icon: Icons.cameraswitch_rounded,
    iconKey: const ValueKey('camera-switch-icon'),
    turns: turns,
    onPressed:
        context.cameraValue((c) => c.issue == null && c.canSwitch && !c.busy)
        ? _camera.switchLens
        : null,
  );
}

extension on BuildContext {
  T cameraValue<T>(T Function(CameraViewModel) selectValue) =>
      select(selectValue);
}

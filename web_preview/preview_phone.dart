import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camereon/app.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/features/camera/library_screen.dart';
import 'package:camereon/features/editor/photo_editor_screen.dart';
import 'package:camereon/features/settings/settings_screen.dart';
import 'package:camereon/repositories/settings_repository.dart';
import 'package:camereon/services/settings_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'preview_services.dart';

/// 並べる画面。どれもカメラ画面の上に開き、閉じるとカメラに戻る。
enum PreviewScreen {
  camera('撮影'),
  editor('編集'),
  settings('設定'),
  library('写真一覧');

  const PreviewScreen(this.label);
  final String label;
}

/// アプリ1台分。サービスと設定を端末ごとに持ち、カメラ画面の上に [screen] を開く。
class PreviewPhone extends StatefulWidget {
  const PreviewPhone({
    super.key,
    required this.screen,
    required this.sample,
    required this.onOutput,
    required this.version,
  });

  final PreviewScreen screen;
  final Uint8List sample;
  final ValueChanged<RedactedJpeg> onOutput;

  /// 設定画面に出すバージョンの名前。
  final String version;

  @override
  State<PreviewPhone> createState() => _PreviewPhoneState();
}

class _PreviewPhoneState extends State<PreviewPhone> {
  late final _services = previewServices(
    sample: widget.sample,
    onOutput: widget.onOutput,
    version: widget.version,
  );
  final _settings = SettingsRepository(MemorySettingsStore());
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open(widget.screen));
  }

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  Future<void> _open(PreviewScreen screen) async {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    switch (screen) {
      case PreviewScreen.camera:
        return;
      case PreviewScreen.editor:
        final settings = _settings.value;
        await navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => PhotoEditorScreen(
              photo: XFile.fromData(
                widget.sample,
                name: 'camereon_sample.png',
                mimeType: 'image/png',
              ),
              addressMode: settings.addressMode,
              customWords: settings.customWords,
              autoHideKinds: settings.autoHideKinds,
            ),
          ),
        );
      case PreviewScreen.settings:
        await navigator.push<void>(
          MaterialPageRoute(
            builder: (_) =>
                SettingsScreen(onOpenSample: () => _open(PreviewScreen.editor)),
          ),
        );
      case PreviewScreen.library:
        final choice = await navigator.push<LibraryChoice>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const LibraryScreen(),
          ),
        );
        // 一覧の写真も選択画面の写真もサンプルなので、どちらでも編集画面を開く
        if (choice != null && mounted) await _open(PreviewScreen.editor);
    }
  }

  @override
  Widget build(BuildContext context) => CamereonApp(
    services: _services,
    settings: _settings,
    navigatorKey: _navigator,
  );
}

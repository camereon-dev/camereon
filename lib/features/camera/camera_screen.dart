import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/detection/region_detector.dart';
import '../../core/photo/photo_images.dart';
import '../settings/app_settings.dart';
import '../settings/settings_screen.dart';
import '../settings/settings_store.dart';
import 'captured_photo_screen.dart';
import 'device_rotation.dart';
import 'glass_photo_chrome.dart';
import 'library_screen.dart';
import 'photo_library.dart';

enum _CameraIssue {
  permissionDenied,
  permissionSettingsRequired,
  permissionRestricted,
  noCamera,
  failed,
}

const _appSettings = MethodChannel('dev.camereon/app_settings');
const _photoPicker = MethodChannel('dev.camereon/photo_picker');

/// 起動直後に表示するカメラ画面。開いたらすぐにプレビューを始めて撮影できる。
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.settings});

  /// 起動をまたいで保存される設定。渡さない場合はこの起動の間だけ既定値を使う。
  final SettingsController? settings;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraDescription? _selected;
  CameraController? _controller;
  _CameraIssue? _issue;
  bool _isCapturing = false;
  bool _editingPhoto = false;
  final _rotation = DeviceRotation();
  SettingsController? _ownedSettings;
  late final SettingsController _settings =
      widget.settings ??
      (_ownedSettings = SettingsController(MemorySettingsStore()));
  // カメラを開くときの解像度。設定で変わったらカメラを開き直す。
  late CameraResolution _resolution = _settings.value.resolution;

  /// The newest photo in the library, decoded at thumbnail size.
  ui.Image? _thumbnail;
  // Ask for library access once per launch; the platform remembers the answer.
  bool _askedLibrary = false;
  final _library = PhotoLibrary();
  LibraryAccess _libraryAccess = LibraryAccess.unknown;
  int _thumbnailRequest = 0;

  // カメラを開く・閉じるたびに進める。古い起動処理の結果を捨てるために使う。
  int _session = 0;
  // カメラの起動と解放は重ねると失敗するため、順番に実行する
  Future<void> _cameraTask = Future.value();
  bool _closedInBackground = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_settingsChanged);
    _openCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settings.removeListener(_settingsChanged);
    _ownedSettings?.dispose();
    _session++;
    _disposeController(_controller);
    _rotation.dispose();
    _thumbnail?.dispose();
    super.dispose();
  }

  void _settingsChanged() {
    final resolution = _settings.value.resolution;
    if (resolution != _resolution) {
      _resolution = resolution;
      // 閉じている・開けなかったカメラは、次に開くときに新しい解像度を使う。
      // 権限の確認を出し直さないよう、ここでは開き直さない。
      if (_issue == null && !_closedInBackground && !_editingPhoto) {
        _openCamera();
        return;
      }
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
        if (!_closedInBackground) _closeCamera();
      case AppLifecycleState.resumed:
        if (_closedInBackground && !_editingPhoto) _openCamera();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  void _disposeController(CameraController? controller) {
    if (controller == null) return;
    _cameraTask = _cameraTask.then((_) => controller.dispose()).catchError((
      Object e,
    ) {
      debugPrint('camera: failed to dispose: $e');
    });
  }

  void _closeCamera() {
    _session++;
    _closedInBackground = true;
    final controller = _controller;
    setState(() => _controller = null);
    _disposeController(controller);
  }

  void _openCamera() {
    final session = ++_session;
    _closedInBackground = false;
    final previous = _controller;
    setState(() {
      _controller = null;
      _issue = null;
    });
    _disposeController(previous);
    _cameraTask = _cameraTask.then((_) => _startCamera(session));
    // After the camera's own permission prompt, never alongside it.
    unawaited(
      _cameraTask.then((_) {
        if (mounted && session == _session) _refreshLibraryThumbnail();
      }),
    );
  }

  Future<void> _startCamera(int session) async {
    if (session != _session) return;

    CameraController? controller;
    try {
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (session != _session) return;
      if (_cameras.isEmpty) {
        setState(() => _issue = _CameraIssue.noCamera);
        return;
      }

      final description = _selected ??= _cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );
      controller = CameraController(
        description,
        _resolution.preset,
        enableAudio: false,
      );
      await controller.initialize();
      if (session != _session) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (e) {
      debugPrint('camera: failed to open: $e');
      try {
        await controller?.dispose();
      } catch (_) {
        // 起動に失敗したカメラの解放エラーは表示に影響しないため無視する
      }
      if (session != _session) return;
      setState(() {
        _issue = switch (e) {
          CameraException(code: 'CameraAccessDenied') =>
            _CameraIssue.permissionDenied,
          CameraException(code: 'CameraAccessDeniedWithoutPrompt') =>
            _CameraIssue.permissionSettingsRequired,
          CameraException(code: 'CameraAccessRestricted') =>
            _CameraIssue.permissionRestricted,
          _ => _CameraIssue.failed,
        };
      });
    }
  }

  bool get _canSwitchCamera =>
      _cameras.map((camera) => camera.lensDirection).toSet().length > 1;

  void _switchCamera() {
    final current = _selected;
    if (current == null || !_canSwitchCamera || _isCapturing) return;
    _selected = _cameras.firstWhere(
      (camera) => camera.lensDirection != current.lensDirection,
    );
    _openCamera();
  }

  Future<void> _takePicture() async {
    final controller = _controller;
    if (controller == null || _isCapturing) return;

    setState(() => _isCapturing = true);
    try {
      // Android は画面が縦固定なので、カメラプラグインの向きは常に縦になる。
      // 実際に持っている向きで撮るよう、撮影直前にセンサーの向きを指定する。
      // 向きが届かない iOS はプラグインが実際の向きで撮るので固定しない。
      if (_rotation.known) {
        try {
          await controller.lockCaptureOrientation(_rotation.captureOrientation);
        } catch (e) {
          debugPrint('camera: could not set capture orientation: $e');
        }
      }
      // カメラが応答しなくなっても撮影ボタンが押せないままにならないようにする
      final photo = await controller.takePicture().timeout(
        const Duration(seconds: 10),
      );
      if (!mounted) return;
      await _editPhoto(photo);
    } catch (e) {
      debugPrint('camera: failed to take picture: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('撮影できませんでした。もう一度お試しください。')));
      if (e is TimeoutException) _openCamera();
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  Future<void> _openSample() async {
    if (_isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      final data = await rootBundle.load(
        'tools/vlm-eval/fixtures/parcel_ja.png',
      );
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('サンプルを開けませんでした。もう一度お試しください。')),
      );
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  /// Opens the in-app library grid when the app may list photos, otherwise
  /// (or on request from the grid) the system picker.
  Future<void> _openPhoto() async {
    if (_isCapturing) return;
    if (_libraryAccess == LibraryAccess.granted ||
        _libraryAccess == LibraryAccess.limited) {
      final choice = await Navigator.of(context).push<LibraryChoice>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => LibraryScreen(library: _library),
        ),
      );
      if (!mounted || _isCapturing) return;
      switch (choice) {
        case LibraryPick(:final id, :final thumbnail):
          setState(() => _isCapturing = true);
          try {
            await _editPhoto(
              LibraryPhoto(_library, id),
              placeholder: thumbnail,
            );
          } finally {
            if (mounted) setState(() => _isCapturing = false);
          }
          return;
        case LibraryPickElsewhere():
          break;
        case null:
          return;
      }
    }
    await _pickWithSystemPicker();
  }

  Future<void> _pickWithSystemPicker() async {
    setState(() => _isCapturing = true);
    try {
      final bytes = await _photoPicker.invokeMethod<Uint8List>('pick');
      if (bytes == null || !mounted) return;
      await _editPhoto(XFile.fromData(bytes, name: 'selected_photo'));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('写真を開けませんでした。別の写真でお試しください。')),
      );
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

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
      hadCamera = _issue == null && !_closedInBackground;
      if (hadCamera) _closeCamera();
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CapturedPhotoScreen(
            photo: photo,
            placeholder: placeholder,
            initialCandidates: initialCandidates,
            addressMode: _settings.value.addressMode,
            autoHideKinds: _settings.value.autoHideKinds,
            onSaved: (jpeg) =>
                _showThumbnail(jpeg.bytes, portrait: jpeg.width <= jpeg.height),
          ),
        ),
      );
    } finally {
      _editingPhoto = false;
      if (mounted &&
          (hadCamera || _closedInBackground) &&
          (WidgetsBinding.instance.lifecycleState == null ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)) {
        _openCamera();
      }
    }
  }

  Future<void> _openSettings() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SettingsScreen(
        settings: _settings,
        onOpenSample: () => unawaited(_openSample()),
      ),
    ),
  );

  /// Puts the newest library photo on the library button, as phone cameras
  /// do. Asks for library access the first time; without it the button keeps
  /// its icon, or the last photo saved here.
  Future<void> _refreshLibraryThumbnail() async {
    final request = ++_thumbnailRequest;
    final ask = !_askedLibrary;
    _askedLibrary = true;
    try {
      final latest = await _library.latestThumbnail(
        size: (3 * _LibraryButton.size).round(),
        request: ask,
      );
      _libraryAccess = latest.access;
      final bytes = latest.bytes;
      if (bytes == null || request != _thumbnailRequest) return;
      await _showThumbnail(bytes);
    } catch (e) {
      // Platforms without the channel, such as widget tests, keep the icon.
      debugPrint('camera: could not read the photo library: $e');
    }
  }

  /// Decodes [bytes] at thumbnail size, so only a small image stays in memory.
  Future<void> _showThumbnail(Uint8List bytes, {bool? portrait}) async {
    const side = 3 * _LibraryButton.size;
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: portrait == true ? side.round() : null,
        targetHeight: portrait == false ? side.round() : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      final previous = _thumbnail;
      setState(() => _thumbnail = frame.image);
      // RawImage keeps its own handle, so the old one can go now.
      previous?.dispose();
    } catch (e) {
      debugPrint('camera: could not show the thumbnail: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final issue = _issue;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: _CameraLayout(
            previewAspectRatio: issue == null && controller != null
                ? 1 / controller.value.aspectRatio
                : null,
            preview: issue != null
                ? _CameraMessage(issue: issue, onRetry: _openCamera)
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
                            painter: _GridPainter(),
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
                  child: _RoundButton(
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
                      child: _LibraryButton(
                        thumbnail: _thumbnail,
                        turns: _rotation.iconTurns,
                        onPressed: _isCapturing ? null : _openPhoto,
                      ),
                    ),
                  ),
                  _ShutterButton(
                    onPressed: controller != null && !_isCapturing
                        ? _takePicture
                        : null,
                  ),
                  Expanded(
                    child: Center(
                      child: _RoundButton(
                        label: 'カメラを切り替える',
                        icon: Icons.cameraswitch_rounded,
                        iconKey: const ValueKey('camera-switch-icon'),
                        turns: _rotation.iconTurns,
                        onPressed:
                            issue == null && _canSwitchCamera && !_isCapturing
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

/// 撮影される範囲を縦横3分割する線。
class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .45)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => false;
}

/// Lays the screen out like a phone camera: the preview at full width under
/// the top bar when it fits, otherwise as high as possible with the bars
/// drawn translucently over its edges. The preview is never cropped, so the
/// whole area that will be captured stays visible.
class _CameraLayout extends StatelessWidget {
  const _CameraLayout({
    required this.previewAspectRatio,
    required this.preview,
    required this.topBar,
    required this.controls,
  });

  static const topBarHeight = 64.0;
  static const controlsHeight = 148.0;

  /// Width / height of the upright preview, or null when there is none.
  final double? previewAspectRatio;
  final Widget preview;
  final Widget topBar;
  final Widget controls;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final free = math.max(0.0, size.height - topBarHeight - controlsHeight);
      final ratio = previewAspectRatio;
      final Rect area;
      if (ratio == null) {
        area = Rect.fromLTWH(0, topBarHeight, size.width, free);
      } else {
        final width = math.min(size.width, size.height * ratio);
        final height = width / ratio;
        final top = height <= free
            ? topBarHeight + (free - height) / 2
            : math.max(0.0, size.height - controlsHeight - height);
        area = Rect.fromLTWH((size.width - width) / 2, top, width, height);
      }
      const scrim = Color(0x66000000);
      return Stack(
        children: [
          Positioned.fromRect(rect: area, child: preview),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topBarHeight,
            child: ColoredBox(color: scrim, child: topBar),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: controlsHeight,
            child: ColoredBox(color: scrim, child: controls),
          ),
        ],
      );
    },
  );
}

/// Tap target that shrinks slightly while pressed and dims when disabled.
class _Pressable extends StatefulWidget {
  const _Pressable({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.tooltip = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget child;
  final bool tooltip;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onTapDown: enabled ? (_) => _press(true) : null,
        onTapUp: enabled ? (_) => _press(false) : null,
        onTapCancel: enabled ? () => _press(false) : null,
        child: AnimatedScale(
          scale: _down ? .9 : 1,
          duration: const Duration(milliseconds: 100),
          child: AnimatedOpacity(
            opacity: enabled ? 1 : .4,
            duration: const Duration(milliseconds: 150),
            child: widget.child,
          ),
        ),
      ),
    );
    return widget.tooltip
        ? Tooltip(
            message: widget.label,
            excludeFromSemantics: true,
            child: button,
          )
        : button;
  }
}

/// Circular button on a faint fill: grey on black, frosted over the preview.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.label,
    required this.icon,
    required this.turns,
    required this.onPressed,
    this.size = 56,
    this.iconKey,
  });

  final String label;
  final IconData icon;
  final double turns;
  final VoidCallback? onPressed;
  final double size;
  final Key? iconKey;

  @override
  Widget build(BuildContext context) => _Pressable(
    label: label,
    onPressed: onPressed,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: .16),
      ),
      child: AnimatedRotation(
        key: iconKey,
        turns: turns,
        duration: const Duration(milliseconds: 200),
        child: Icon(icon, color: Colors.white, size: size * .5),
      ),
    ),
  );
}

/// Opens the photo library to edit a photo. Shows the newest library photo,
/// and a pencil badge so it reads as "pick a photo and edit it".
class _LibraryButton extends StatelessWidget {
  const _LibraryButton({
    required this.thumbnail,
    required this.turns,
    required this.onPressed,
  });

  static const size = 56.0;

  final ui.Image? thumbnail;
  final double turns;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final image = thumbnail;
    return _Pressable(
      key: const ValueKey('pick-photo'),
      label: '写真を選んで編集',
      onPressed: onPressed,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: ClipOval(
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: .16),
                    child: AnimatedRotation(
                      turns: turns,
                      duration: const Duration(milliseconds: 200),
                      child: image == null
                          ? const Icon(
                              Icons.photo_library_outlined,
                              color: Colors.white,
                              size: 26,
                            )
                          : TweenAnimationBuilder<double>(
                              key: ObjectKey(image),
                              tween: Tween(begin: .6, end: 1),
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutBack,
                              builder: (context, scale, child) =>
                                  Transform.scale(scale: scale, child: child),
                              child: SizedBox.expand(
                                child: RawImage(
                                  key: const ValueKey('library-thumbnail'),
                                  image: image,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: glassMint,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black, width: 2),
                ),
                child: const Icon(
                  Icons.edit_rounded,
                  size: 12,
                  color: Color(0xFF142A25),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  const _ShutterButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _Pressable(
    label: '撮影する',
    tooltip: false,
    onPressed: onPressed,
    child: Container(
      width: 80,
      height: 80,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      ),
    ),
  );
}

class _CameraMessage extends StatelessWidget {
  const _CameraMessage({required this.issue, required this.onRetry});

  final _CameraIssue issue;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, title, body) = switch (issue) {
      _CameraIssue.permissionDenied => (
        Icons.no_photography_rounded,
        'カメラの使用が許可されていません',
        '撮影するには、カメラへのアクセスを許可してください。'
            '許可を求める画面が出ない場合は、設定から許可できます。',
      ),
      _CameraIssue.permissionSettingsRequired => (
        Icons.no_photography_rounded,
        'カメラの使用が許可されていません',
        '設定を開いて、camereonのカメラへのアクセスをオンにしてください。',
      ),
      _CameraIssue.noCamera => (
        Icons.videocam_off_rounded,
        'カメラが見つかりません',
        'この端末で使えるカメラがありません。',
      ),
      _CameraIssue.failed => (
        Icons.error_outline_rounded,
        'カメラを起動できませんでした',
        '他のアプリがカメラを使っていないか確認して、もう一度お試しください。',
      ),
      _CameraIssue.permissionRestricted => (
        Icons.lock_outline_rounded,
        'カメラの利用が制限されています',
        '端末の利用制限を確認してください。写真の選択やサンプルは利用できます。',
      ),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const SizedBox(height: 48),
          Icon(icon, size: 48, color: Colors.white70),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: Colors.white70,
              height: 1.6,
            ),
          ),
          if (issue != _CameraIssue.noCamera &&
              issue != _CameraIssue.permissionRestricted &&
              issue != _CameraIssue.permissionSettingsRequired) ...[
            const SizedBox(height: 28),
            FilledButton(
              onPressed: onRetry,
              child: Text(
                issue == _CameraIssue.permissionDenied ? '許可する' : 'もう一度試す',
              ),
            ),
          ],
          if (issue == _CameraIssue.permissionDenied ||
              issue == _CameraIssue.permissionSettingsRequired) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _appSettings.invokeMethod<void>('open'),
              child: const Text('設定を開く'),
            ),
          ],
        ],
      ),
    );
  }
}

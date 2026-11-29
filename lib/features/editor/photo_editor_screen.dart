import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/analysis/face_detection.dart';
import '../../core/detection/address_detection_mode.dart';
import '../../core/detection/japanese_address_detector.dart';
import '../../core/detection/region_detector.dart';
import '../../core/photo/flutter_photo_processor.dart';
import '../../core/photo/frosted_preview.dart';
import '../../core/photo/photo_images.dart';
import '../../core/photo/photo_processor.dart';
import '../../core/photo/photo_saver.dart';
import '../../core/photo/photo_sharer.dart';
import '../../services/face_detector.dart';
import '../../services/photo_saver.dart';
import '../../services/photo_sharer.dart';
import '../../services/system_settings.dart';
import '../../services/text_recognizer.dart';
import '../../ui/glass_photo_chrome.dart';
import 'photo_editor_controller.dart';
import 'widgets/brush_loupe.dart';
import 'widgets/editor_canvas.dart';
import 'widgets/editor_dock.dart';
import 'widgets/editor_status_bar.dart';
import 'widgets/selection_painter.dart';

export 'widgets/editor_canvas.dart' show EditTool, brushScreenRadius;
export 'widgets/eraser_icon.dart';
export 'widgets/selection_painter.dart';

/// The editor opens right after capture with everything detected already
/// hidden, and saves from there. Frames toggle with a tap, one finger paints
/// with the current tool, two fingers zoom and pan. Every change can be undone
/// and redone, and nothing is written until the user saves.
///
/// State and outside effects live in [PhotoEditorController]; this widget
/// lays out the parts and reports results (dialogs, messages, haptics).
class PhotoEditorScreen extends StatefulWidget {
  const PhotoEditorScreen({
    super.key,
    required this.photo,
    this.onSourceLoaded,
    this.processor,
    this.saver,
    this.faceDetector,
    this.previewer,
    this.initialCandidates,
    this.addressDetector,
    this.addressMode = AddressDetectionMode.placeNames,
    this.sharer,
    this.autoHideKinds = const {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.face,
    },
    this.onSaved,
    this.placeholder,
    this.systemSettings = const SystemSettings(),
  });

  final XFile photo;
  final ValueChanged<SourcePhoto>? onSourceLoaded;
  final PhotoProcessor? processor;
  final PhotoSaver? saver;
  final PhotoFaceDetector? faceDetector;
  final RegionDetector? addressDetector;
  final AddressDetectionMode addressMode;

  /// Trusted candidates in normalized photo coordinates, hidden before display.
  /// Called once after loading; user choices are never reset by detection.
  final List<RegionCandidate> Function(SourcePhoto)? initialCandidates;

  /// Builds the frosted preview of selected areas; tests pass [FrostedPreviewer.none].
  final FrostedPreviewer? previewer;
  final PhotoSharer? sharer;

  /// Detected kinds that start hidden. Other kinds still get frames to tap.
  final Set<CandidateKind> autoHideKinds;

  /// Called with the redacted photo once it is in the photo library.
  final ValueChanged<RedactedJpeg>? onSaved;

  /// A small image of [photo] to show, blurred, while the photo loads.
  final Uint8List? placeholder;

  /// Opens the app's system settings when saving needs a permission.
  final SystemSettings systemSettings;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen>
    with WidgetsBindingObserver {
  late final _editor = PhotoEditorController(
    photo: widget.photo,
    processor: widget.processor ?? FlutterPhotoProcessor(),
    saver: widget.saver ?? PlatformPhotoSaver(),
    sharer: widget.sharer ?? PlatformPhotoSharer(),
    faceDetector: widget.faceDetector ?? PlatformFaceDetector(),
    textDetector:
        widget.addressDetector ??
        JapaneseAddressDetector(
          recognizer: PlatformTextRecognizer(),
          addressMode: widget.addressMode,
        ),
    previewer: widget.previewer ?? FrostedPreviewer(),
    autoHideKinds: widget.autoHideKinds,
    initialCandidates: widget.initialCandidates,
  );
  final _live = LiveStroke();
  EditTool _tool = EditTool.pen;
  bool _peeking = false;
  bool _allowPop = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _editor.addListener(_changed);
    _live.drawing.addListener(_changed);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    scheduleMicrotask(_startDetection);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _editor.pauseDetection();
    if (state == AppLifecycleState.resumed) _startDetection();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _editor
      ..removeListener(_changed)
      ..dispose();
    _live.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    await _editor.load();
    final source = _editor.source;
    if (!mounted || source == null) return;
    widget.onSourceLoaded?.call(source);
    _startDetection();
  }

  void _startDetection() {
    if (!mounted) return;
    final state = WidgetsBinding.instance.lifecycleState;
    _editor.startDetection(
      active: state == null || state == AppLifecycleState.resumed,
    );
  }

  void _retry() {
    if (!_live.active) _editor.retry();
  }

  /// Light feedback for each change the user makes.
  void _feedback(bool changed) {
    if (changed) unawaited(HapticFeedback.selectionClick());
  }

  void _toggle(RegionCandidate frame) => _feedback(_editor.toggle({frame}));

  void _tapFrames(List<RegionCandidate> hits) {
    final coincident = hits
        .where((c) => c.region == hits.first.region)
        .toList();
    if (coincident.length == 1) {
      _toggle(hits.first);
      return;
    }
    // Identical boxes remain independently selectable without a permanent list.
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: PhotoGlass(
            radius: 28,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final c in coincident)
                  ListTile(
                    title: Text(
                      '${c.kind.label}を${_editor.selected.contains(c) ? '表示する' : '隠す'}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    trailing: Icon(
                      _editor.selected.contains(c)
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      color: glassMint,
                    ),
                    onTap: () {
                      _toggle(c);
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _retake() async {
    if (_editor.busy) return;
    if (_editor.edited && !_editor.saved) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('編集を破棄しますか？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('編集を続ける'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('破棄する'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    _editor.close();
    setState(() => _allowPop = true);
    await Future<void>.delayed(Duration.zero);
    if (mounted) Navigator.of(context).pop();
  }

  bool get _canSave => _editor.canSave && !_live.active;
  bool get _canShare => _editor.canShare && !_live.active;

  Future<void> _save() async {
    if (!_canSave) return;
    if (_editor.scanIncomplete) {
      // Saving after a failed scan is allowed, but never by accident.
      final retryAvailable = _editor.canRetry;
      final choice = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('一部を検出できませんでした'),
          content: const Text('隠し忘れがないか確認してから保存してください。'),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, retryAvailable ? false : null),
              child: Text(retryAvailable ? 'もう一度検出' : '編集に戻る'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('このまま保存'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (choice == false) _retry();
      if (choice != true || !_canSave) return;
    }
    final outcome = await _editor.save();
    if (!mounted) return;
    switch (outcome) {
      case SaveOutcome.saved:
        unawaited(HapticFeedback.mediumImpact());
        widget.onSaved?.call(_editor.savedJpeg!);
      case SaveOutcome.processingFailed:
        _notify('加工できませんでした。編集内容はそのままです');
      case SaveOutcome.permissionDenied:
        _notify(
          '保存の許可を設定から確認してください',
          action: SnackBarAction(label: '設定を開く', onPressed: _openSettings),
        );
      case SaveOutcome.failed:
        _notify('保存できませんでした。もう一度お試しください');
      case null:
        break;
    }
  }

  Future<void> _share() async {
    if (!_canShare) return;
    final shared = await _editor.share();
    if (shared == false && mounted) _notify('共有できませんでした');
  }

  Future<void> _open() async {
    if (!await _editor.openSaved() && mounted) {
      _notify('写真を開けませんでした。写真アプリから確認してください');
    }
  }

  void _notify(String message, {SnackBarAction? action}) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            action: action,
            // Float above the dock: the save button stays reachable.
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 168),
          ),
        );

  Future<void> _openSettings() async {
    // On failure the edited photo stays, and saving can be tried again.
    await widget.systemSettings.open();
  }

  @override
  Widget build(BuildContext context) {
    final editor = _editor;
    final source = editor.source;
    final canEdit = editor.canEdit;
    return PopScope(
      canPop: !editor.busy && (_allowPop || !editor.edited || editor.saved),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _retake();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF070A0D),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (source != null) _Backdrop(source: source),
            SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (source == null)
                    _Loading(
                      error: editor.loadError,
                      placeholder: widget.placeholder,
                      onRetry: editor.busy ? null : _load,
                    )
                  else
                    EditorCanvas(
                      source: source,
                      regions: editor.regions,
                      patches: editor.patches,
                      candidates: editor.candidates,
                      selected: editor.selected,
                      scanning: editor.scanning,
                      enabled: canEdit,
                      peeking: _peeking,
                      tool: _tool,
                      live: _live,
                      onTapFrames: _tapFrames,
                      onToggle: _toggle,
                      onStroke: (stroke) => _feedback(editor.addStroke(stroke)),
                    ),
                  Positioned(
                    top: 16,
                    left: 16,
                    child: PhotoGlass(
                      child: GlassIconButton(
                        label: editor.saved ? 'もう一枚' : '撮り直す',
                        icon: editor.saved
                            ? Icons.photo_camera_outlined
                            : Icons.close_rounded,
                        onPressed: editor.busy ? null : _retake,
                      ),
                    ),
                  ),
                  if (source != null)
                    Positioned(
                      top: 16,
                      right: 16,
                      child: EditorStatusBar(
                        busy: editor.busy,
                        scanning: editor.scanning,
                        incomplete: editor.scanIncomplete,
                        saved: editor.saved,
                        truncated: editor.truncated,
                        canPeek: editor.regions.any((r) => !r.reveal),
                        peeking: _peeking,
                        onRetry: editor.canRetry && !_live.active
                            ? _retry
                            : null,
                        onOpen: _open,
                        onPeek: (peeking) => setState(() => _peeking = peeking),
                      ),
                    ),
                  if (source != null)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: EditorDock(
                            candidates: editor.candidates,
                            selected: editor.selected,
                            showChips: !editor.scanning,
                            tool: _tool,
                            saved: editor.saved,
                            onToggleKind: canEdit
                                ? (kind) => _feedback(editor.toggleKind(kind))
                                : null,
                            onTool: canEdit
                                ? (tool) => setState(() => _tool = tool)
                                : null,
                            onUndo: editor.canUndo
                                ? () => _feedback(editor.undo())
                                : null,
                            onRedo: editor.canRedo
                                ? () => _feedback(editor.redo())
                                : null,
                            onSave: _canSave ? _save : null,
                            onShare: _canShare ? _share : null,
                          ),
                        ),
                      ),
                    ),
                  BrushLoupe(live: _live),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The photo, heavily blurred and dimmed, behind everything.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.source});

  final SourcePhoto source;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Opacity(
        opacity: .22,
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 44, sigmaY: 44),
          // Heavily blurred: a small decode is indistinguishable.
          child: Image.memory(
            source.bytes,
            fit: BoxFit.cover,
            cacheWidth: 512,
            excludeFromSemantics: true,
          ),
        ),
      ),
    ),
  );
}

/// While the photo loads: a spinner over the blurred [placeholder] if any;
/// after a failure, the reason and a retry button.
class _Loading extends StatelessWidget {
  const _Loading({
    required this.error,
    required this.placeholder,
    required this.onRetry,
  });

  final String? error;
  final Uint8List? placeholder;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    final placeholder = this.placeholder;
    return Center(
      child: error != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error, style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 12),
                TextButton(onPressed: onRetry, child: const Text('再試行')),
              ],
            )
          : Stack(
              alignment: Alignment.center,
              children: [
                if (placeholder != null)
                  Positioned.fill(
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Image.memory(
                        placeholder,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: glassMint,
                  ),
                ),
              ],
            ),
    );
  }
}

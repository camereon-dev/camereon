import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:provider/provider.dart';

import '../../core/detection/address_detection_mode.dart';
import '../../core/detection/region_detector.dart';
import '../../core/photo/photo_images.dart';
import '../../services/app_services.dart';
import '../../ui/glass_photo_chrome.dart';
import 'live_stroke.dart';
import 'photo_editor_view_model.dart';
import 'widgets/brush_loupe.dart';
import 'widgets/editor_canvas.dart';
import 'widgets/editor_dock.dart';
import 'widgets/editor_status_bar.dart';
import 'widgets/stamp_tray.dart';

export 'widgets/editor_canvas.dart' show EditTool, brushScreenRadius;
export 'widgets/eraser_icon.dart';
export 'widgets/selection_painter.dart';

/// 検出したものを隠した状態で開く編集画面。保存するまで何も書き出さない。
/// タップで枠を切り替え、1本指で塗り、2本指で拡大・移動する。
class PhotoEditorScreen extends StatefulWidget {
  const PhotoEditorScreen({
    super.key,
    required this.photo,
    this.onSourceLoaded,
    this.initialCandidates,
    this.addressMode = AddressDetectionMode.placeNames,
    this.autoHideKinds = const {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.face,
    },
    this.onSaved,
    this.placeholder,
  });

  final XFile photo;
  final ValueChanged<SourcePhoto>? onSourceLoaded;
  final AddressDetectionMode addressMode;

  /// 最初から隠す種類。ほかの種類も枠は出て、タップで隠せる。
  final Set<CandidateKind> autoHideKinds;

  /// 表示より前に隠す確かな候補。座標は正規化した写真（[SourcePhoto]）の画素。
  /// 読み込み後に1回だけ呼ぶ。そのあとの検出で利用者の選択は戻さない。
  final List<RegionCandidate> Function(SourcePhoto)? initialCandidates;

  /// 隠した写真を写真ライブラリに保存したら、その写真を渡して呼ぶ。
  final ValueChanged<RedactedJpeg>? onSaved;

  /// 読み込み中にぼかして出す、[photo] の小さな画像。
  final Uint8List? placeholder;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen>
    with WidgetsBindingObserver {
  late final _editor = PhotoEditorViewModel.of(
    context.read<AppServices>(),
    photo: widget.photo,
    addressMode: widget.addressMode,
    autoHideKinds: widget.autoHideKinds,
    initialCandidates: widget.initialCandidates,
  );
  final _live = LiveStroke();
  EditTool _tool = EditTool.pen;
  bool _peeking = false;
  bool _allowPop = false;

  /// 顔の置き換えを開いている。この間、顔をタップすると置き換える顔を選ぶ。
  bool _stamping = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    scheduleMicrotask(_startDetection);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      // 通知を引き出しただけ（inactive）では止めない。裏に回ったときだけ止める
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _editor.pauseDetection();
      case AppLifecycleState.resumed:
        _startDetection();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _editor.dispose();
    _live.dispose();
    super.dispose();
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

  /// 利用者の操作で何か変わったら、軽く振動して伝える。
  void _feedback(bool changed) {
    if (changed) unawaited(HapticFeedback.selectionClick());
  }

  void _toggle(RegionCandidate frame) => _feedback(_editor.toggle({frame}));

  void _tapFrames(List<RegionCandidate> hits) {
    if (_stamping) {
      final face = hits.where((c) => c.kind == CandidateKind.face).firstOrNull;
      if (face != null) {
        _feedback(_editor.targetFace(face));
        return;
      }
    }
    final coincident = hits
        .where((c) => c.region == hits.first.region)
        .toList();
    if (coincident.length == 1) {
      _toggle(hits.first);
      return;
    }
    // 同じ位置に重なった枠も1つずつ選べるよう、そのときだけ一覧を出す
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

  void _openStamps() {
    _editor.targetAllFaces();
    setState(() => _stamping = true);
  }

  Future<void> _stampEmoji(String emoji) async =>
      _feedback(await _editor.stampEmoji(emoji));

  Future<void> _stampPhoto() async {
    final outcome = await _editor.stampPhoto();
    if (!mounted) return;
    switch (outcome) {
      case StampPhotoOutcome.applied:
        _feedback(true);
      case StampPhotoOutcome.unreadable:
        _notify('写真を読み込めませんでした');
      case StampPhotoOutcome.cancelled:
      case null:
        break;
    }
  }

  bool get _canSave => _editor.canSave && !_live.active;
  bool get _canShare => _editor.canShare && !_live.active;

  Future<void> _save() async {
    if (!_canSave) return;
    if (_editor.scanIncomplete) {
      // 検出に失敗しても保存はできるが、うっかり保存しないよう確かめる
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
            // 保存ボタンを隠さないよう、下の操作バーより上に浮かせる
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 168),
          ),
        );

  Future<void> _openSettings() async {
    // 開けなくても編集中の写真はそのままなので、もう一度保存できる
    await _editor.openSystemSettings();
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _editor,
    child: Selector<PhotoEditorViewModel, bool>(
      selector: (_, e) => !e.busy && (_allowPop || !e.edited || e.saved),
      builder: (_, canPop, child) => PopScope(
        canPop: canPop,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _retake();
        },
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF070A0D),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Builder(
              builder: (context) {
                final source = context.editorValue((e) => e.source);
                return source == null
                    ? const SizedBox.shrink()
                    : _Backdrop(source: source);
              },
            ),
            SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Builder(builder: _buildCanvas),
                  Positioned(
                    top: 16,
                    left: 16,
                    child: Builder(builder: _buildRetake),
                  ),
                  Positioned(
                    top: 16,
                    right: 16,
                    child: Builder(builder: _buildStatus),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Builder(builder: _buildDock),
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
    ),
  );

  Widget _buildCanvas(BuildContext context) {
    final source = context.editorValue((e) => e.source);
    if (source == null) {
      final error = context.editorValue((e) => e.loadError);
      return _Loading(
        error: switch (error) {
          LoadFailure.tooLarge => '写真のサイズが対応上限を超えています',
          LoadFailure.unreadable => '写真を読み込めませんでした',
          null => null,
        },
        placeholder: widget.placeholder,
        onRetry: context.editorValue((e) => e.busy) ? null : _load,
      );
    }
    return EditorCanvas(
      source: source,
      regions: context.editorValue((e) => e.regions),
      patches: context.editorValue((e) => e.patches),
      stamps: context.editorValue((e) => e.stamps),
      stamped: context.editorValue((e) => e.stampedFaces),
      focused: _stamping
          ? context.editorValue((e) => e.stampTargets)
          : const {},
      candidates: context.editorValue((e) => e.candidates),
      selected: context.editorValue((e) => e.selected),
      scanning: context.editorValue((e) => e.scanning),
      enabled: context.editorValue((e) => e.canEdit),
      peeking: _peeking,
      tool: _tool,
      live: _live,
      onTapFrames: _tapFrames,
      onToggle: (frame) => _tapFrames([frame]),
      onStroke: (stroke) => _feedback(_editor.addStroke(stroke)),
    );
  }

  Widget _buildRetake(BuildContext context) {
    final saved = context.editorValue((e) => e.saved);
    return PhotoGlass(
      child: GlassIconButton(
        label: saved ? 'もう一枚' : '撮り直す',
        icon: saved ? Icons.photo_camera_outlined : Icons.close_rounded,
        onPressed: context.editorValue((e) => e.busy) ? null : _retake,
      ),
    );
  }

  Widget _buildStatus(BuildContext context) {
    if (context.editorValue((e) => e.source == null)) {
      return const SizedBox.shrink();
    }
    final state = context.editorValue(
      (e) => (
        busy: e.busy,
        scanning: e.scanning,
        incomplete: e.scanIncomplete,
        saved: e.saved,
        truncated: e.truncated,
        canPeek: e.regions.any((r) => !r.reveal),
        canRetry: e.canRetry,
      ),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: _live.drawing,
      builder: (_, drawing, _) => EditorStatusBar(
        busy: state.busy,
        scanning: state.scanning,
        incomplete: state.incomplete,
        saved: state.saved,
        truncated: state.truncated,
        canPeek: state.canPeek,
        peeking: _peeking,
        onRetry: state.canRetry && !drawing ? _retry : null,
        onOpen: _open,
        onPeek: (peeking) => setState(() => _peeking = peeking),
      ),
    );
  }

  Widget _buildDock(BuildContext context) {
    if (context.editorValue((e) => e.source == null)) {
      return const SizedBox.shrink();
    }
    final candidates = context.editorValue((e) => e.candidates);
    final selected = context.editorValue((e) => e.selected);
    final state = context.editorValue(
      (e) => (
        scanning: e.scanning,
        saved: e.saved,
        canEdit: e.canEdit,
        canUndo: e.canUndo,
        canRedo: e.canRedo,
        canSave: e.canSave,
        canShare: e.canShare,
        canStamp: e.canStamp,
      ),
    );
    final tray = _stamping ? _buildStampTray(context, state.canStamp) : null;
    return ValueListenableBuilder<bool>(
      valueListenable: _live.drawing,
      builder: (_, drawing, _) => EditorDock(
        onOpenStamps: state.canStamp ? _openStamps : null,
        stampTray: tray,
        candidates: candidates,
        selected: selected,
        showChips: !state.scanning,
        tool: _tool,
        saved: state.saved,
        onToggleKind: state.canEdit
            ? (kind) => _feedback(_editor.toggleKind(kind))
            : null,
        onTool: state.canEdit ? (tool) => setState(() => _tool = tool) : null,
        onUndo: state.canUndo ? () => _feedback(_editor.undo()) : null,
        onRedo: state.canRedo ? () => _feedback(_editor.redo()) : null,
        onSave: state.canSave && !drawing ? _save : null,
        onShare: state.canShare && !drawing ? _share : null,
      ),
    );
  }

  Widget _buildStampTray(BuildContext context, bool canStamp) {
    final state = context.editorValue(
      (e) => (
        photos: e.photoStamps,
        current: e.targetStamp,
        frosted: e.targetsFrosted,
        allFaces: e.stampsAllFaces,
        faceCount: e.faces.length,
      ),
    );
    return StampTray(
      photos: state.photos,
      current: state.current,
      frosted: state.frosted,
      allFaces: state.allFaces,
      faceCount: state.faceCount,
      onClose: () {
        _editor.cancelStamp();
        setState(() => _stamping = false);
      },
      onTargetAll: canStamp ? () => _feedback(_editor.targetAllFaces()) : null,
      onFrost: canStamp ? () => _feedback(_editor.stampFaces(null)) : null,
      onPickPhoto: canStamp ? _stampPhoto : null,
      onStamp: canStamp
          ? (stamp) => _feedback(_editor.stampFaces(stamp))
          : null,
      onEmoji: canStamp ? _stampEmoji : null,
    );
  }
}

extension on BuildContext {
  T editorValue<T>(T Function(PhotoEditorViewModel) selectValue) =>
      select(selectValue);
}

/// いちばん後ろに敷く、強くぼかして暗くした写真。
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
          // 強くぼかすので、小さくデコードしても見た目は変わらない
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

/// 読み込み中はぼかした [placeholder] の上にスピナー、失敗したら理由と再試行ボタンを出す。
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

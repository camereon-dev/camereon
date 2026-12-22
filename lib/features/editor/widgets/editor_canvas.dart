import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/detection/region_detector.dart';
import '../../../core/photo/face_stamp.dart';
import '../../../core/photo/frosted_preview.dart';
import '../../../core/photo/hide_region.dart';
import '../../../core/photo/photo_images.dart';
import '../../../ui/glass_photo_chrome.dart';
import '../candidate_hits.dart';
import '../live_stroke.dart';
import 'candidate_overlay.dart';
import 'selection_painter.dart';

/// 編集画面で写真をデコードするときの長辺の上限。
const displayDecodeSide = 4096;

/// 画面上のペンの半径（論理ピクセル）。拡大すると細く塗れる。
const brushScreenRadius = 14.0;

/// ペンで隠し、消しゴムで元に戻す。どちらも指でなぞる。
enum EditTool { pen, eraser }

/// 隠す範囲と枠を重ねた写真。タップで指の下の枠を知らせ、1本指で [tool] で塗り、
/// 2本指で拡大・移動する。検出が終わるまで（[scanning]）写真はぼかし、枠も出さない。
class EditorCanvas extends StatefulWidget {
  const EditorCanvas({
    super.key,
    required this.source,
    required this.regions,
    required this.patches,
    this.stamps = const [],
    this.stamped = const {},
    this.focused = const {},
    required this.candidates,
    required this.selected,
    required this.scanning,
    required this.enabled,
    required this.peeking,
    required this.tool,
    required this.live,
    required this.onTapFrames,
    required this.onToggle,
    required this.onStroke,
  });

  final SourcePhoto source;
  final List<HideRegion> regions;
  final Map<HideRegion, FrostedPatch> patches;

  /// 隠した顔の上に重ねる画像と、画像を重ねた枠。
  final List<PlacedStamp> stamps;
  final Set<RegionCandidate> stamped;

  /// 顔の置き換えで対象として選んでいる枠。
  final Set<RegionCandidate> focused;
  final List<RegionCandidate> candidates;
  final Set<RegionCandidate> selected;
  final bool scanning;

  /// false の間はタップも塗りも効かない。始めた拡大は続けられる。
  final bool enabled;

  /// 隠す範囲も枠もない元の写真を見せる。
  final bool peeking;
  final EditTool tool;
  final LiveStroke live;

  /// タップした位置の枠を、近い順に渡す。枠がなければ呼ばない。
  final ValueChanged<List<RegionCandidate>> onTapFrames;

  /// 読み上げ機能の操作で選んだ枠。
  final ValueChanged<RegionCandidate> onToggle;
  final ValueChanged<HideRegion> onStroke;

  @override
  State<EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends State<EditorCanvas> {
  final _transform = TransformationController();
  // 写真に触れている指の数。2本触れたら、すべて離すまで塗らない
  int _pointers = 0;
  Offset? _strokeStart;
  bool _multiTouch = false;
  bool _pinching = false;
  // ピンチの間、指の下にある写真の点が指についてくるようにする
  Matrix4 _pinchStart = Matrix4.identity();
  Offset _pinchFocus = Offset.zero;
  double _pinchScale = 1;
  Size _viewport = Size.zero;

  LiveStroke get _live => widget.live;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Offset _toContent(Offset local) {
    final m = _transform.value;
    final zoom = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    return Offset((local.dx - t.x) / zoom, (local.dy - t.y) / zoom);
  }

  void _pointerDown(PointerDownEvent event) {
    _pointers++;
    if (_pointers == 1) {
      _strokeStart = event.localPosition;
      return;
    }
    // 2本目の指は拡大の操作なので、それまでの線は塗るつもりではなかった
    _multiTouch = true;
    _clearStroke();
  }

  void _pointerUp(PointerEvent _) {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers == 0) {
      _strokeStart = null;
      _multiTouch = false;
    }
  }

  void _pointerCancel(PointerCancelEvent event) {
    _clearStroke();
    _pointerUp(event);
  }

  void _clearStroke() {
    if (_live.active) _live.clear();
  }

  void _scaleStart(ScaleStartDetails d, Rect photo, double fit) {
    if (!widget.enabled) return;
    if (d.pointerCount >= 2) {
      _startPinch(d.localFocalPoint, 1);
      return;
    }
    final start = _strokeStart;
    if (_multiTouch || start == null) return;
    final content = _toContent(start);
    final radius =
        brushScreenRadius / (fit * _transform.value.getMaxScaleOnAxis());
    // 写真の上から始めた線だけを塗り、周りの余白は無視する
    if (!photo.inflate(radius * fit).contains(content)) return;
    _live.start(
      (content - photo.topLeft) / fit,
      radius,
      widget.tool == EditTool.eraser,
      d.localFocalPoint,
    );
    _live.extend(
      (_toContent(d.localFocalPoint) - photo.topLeft) / fit,
      d.localFocalPoint,
    );
  }

  void _scaleUpdate(ScaleUpdateDetails d, Rect photo, double fit) {
    if (!widget.enabled) return;
    if (d.pointerCount >= 2) {
      _clearStroke();
      if (!_pinching) _startPinch(d.localFocalPoint, d.scale);
      _updatePinch(d);
      return;
    }
    if (_multiTouch || !_live.active) return;
    final content = _toContent(d.localFocalPoint);
    _live.extend((content - photo.topLeft) / fit, d.localFocalPoint);
  }

  void _scaleEnd(ScaleEndDetails d) {
    _pinching = false;
    _commitStroke();
  }

  void _startPinch(Offset focus, double scale) {
    _pinching = true;
    _pinchStart = _transform.value.clone();
    _pinchFocus = focus;
    _pinchScale = scale;
  }

  void _updatePinch(ScaleUpdateDetails d) {
    final startZoom = _pinchStart.getMaxScaleOnAxis();
    final zoom = (startZoom * d.scale / _pinchScale).clamp(1.0, 8.0);
    final t = _pinchStart.getTranslation();
    final anchor = Offset(
      (_pinchFocus.dx - t.x) / startZoom,
      (_pinchFocus.dy - t.y) / startZoom,
    );
    var dx = d.localFocalPoint.dx - anchor.dx * zoom;
    var dy = d.localFocalPoint.dy - anchor.dy * zoom;
    // 拡大した写真が表示範囲からずれて余白が出ないようにする
    dx = dx.clamp(_viewport.width * (1 - zoom), 0.0);
    dy = dy.clamp(_viewport.height * (1 - zoom), 0.0);
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1);
  }

  void _commitStroke() {
    if (!_live.active || !widget.enabled) {
      _clearStroke();
      return;
    }
    final region = HideRegion.stroke(
      List.of(_live.points),
      _live.radius,
      imageWidth: widget.source.width,
      imageHeight: widget.source.height,
      reveal: _live.reveal,
    );
    _clearStroke();
    if (region != null) widget.onStroke(region);
  }

  void _tap(TapUpDetails event, Rect photo, double fit) {
    final content = _toContent(event.localPosition);
    if (!photo.contains(content)) return;
    final hits = candidatesAt(
      (content - photo.topLeft) / fit,
      fit * _transform.value.getMaxScaleOnAxis(),
      widget.candidates,
    );
    if (hits.isNotEmpty) widget.onTapFrames(hits);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final source = widget.source;
      _viewport = constraints.biggest;
      final available = Size(
        math.max(1, constraints.maxWidth - 24),
        math.max(1, constraints.maxHeight - 236),
      );
      final fit = math.min(
        available.width / source.width,
        available.height / source.height,
      );
      final photo = Alignment.center.inscribe(
        Size(source.width * fit, source.height * fit),
        Rect.fromLTWH(12, 76, available.width, available.height),
      );
      final scanning = widget.scanning;
      final image = RepaintBoundary(
        // 長辺 4096px までで8倍の拡大に足り、20MP の写真に 83MB のテクスチャを使わない
        child: Image.memory(
          excludeFromSemantics: scanning,
          source.bytes,
          fit: BoxFit.fill,
          cacheWidth: source.width >= source.height
              ? math.min(source.width, displayDecodeSide)
              : null,
          cacheHeight: source.width < source.height
              ? math.min(source.height, displayDecodeSide)
              : null,
          semanticLabel: scanning ? null : '撮影した写真',
        ),
      );
      return Listener(
        onPointerDown: _pointerDown,
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerCancel,
        child: GestureDetector(
          key: const ValueKey('photo-canvas'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: widget.enabled ? (event) => _tap(event, photo, fit) : null,
          onScaleStart: (d) => _scaleStart(d, photo, fit),
          onScaleUpdate: (d) => _scaleUpdate(d, photo, fit),
          onScaleEnd: _scaleEnd,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _transform,
              builder: (context, child) =>
                  Transform(transform: _transform.value, child: child),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fromRect(
                    rect: photo,
                    // 検出が終わるまで写真は読めないようにぼかす
                    child: scanning
                        ? ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 24,
                              sigmaY: 24,
                              tileMode: TileMode.decal,
                            ),
                            child: image,
                          )
                        : image,
                  ),
                  if (!scanning && !widget.peeking) ...[
                    Positioned.fromRect(
                      rect: photo,
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: SelectionPainter(
                            regions: List.unmodifiable(widget.regions),
                            patches: Map.unmodifiable(widget.patches),
                            stamps: widget.stamps,
                            imageWidth: source.width,
                            imageHeight: source.height,
                            live: _live,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: photo,
                      child: RepaintBoundary(
                        child: CandidateOverlay(
                          candidates: widget.candidates,
                          selectedCandidates: Set.unmodifiable(widget.selected),
                          stamped: widget.stamped,
                          focused: widget.focused,
                          imageWidth: source.width,
                          imageHeight: source.height,
                          onToggle: widget.enabled ? widget.onToggle : null,
                        ),
                      ),
                    ),
                  ],
                  Positioned.fromRect(
                    rect: photo,
                    child: RepaintBoundary(
                      child: PhotoScanEffect(active: scanning),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

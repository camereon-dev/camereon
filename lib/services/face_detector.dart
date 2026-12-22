import 'dart:isolate';

import 'package:flutter/services.dart';

import '../core/analysis/face_detection.dart';
import '../core/analysis/face_region.dart';
import '../core/analysis/shadow_boost.dart';
import '../core/photo/analysis_pixels.dart';
import '../core/photo/hide_region.dart';
import '../core/photo/photo_images.dart';

/// 端末内の顔検出（同梱の ML Kit / Vision）。文字の検出と同じデコード済みの画素を使い、
/// 写真を二度デコードしない。暗い部分の多い写真は、暗いところを持ち上げてもう一度探す。
class PlatformFaceDetector implements PhotoFaceDetector {
  PlatformFaceDetector({MethodChannel? channel, this._pixels = analysisPixels})
    : _channel = channel ?? defaultChannel;

  static const defaultChannel = MethodChannel('dev.camereon/face_detection');

  final MethodChannel _channel;
  final Future<RawPixels> Function(SourcePhoto) _pixels;

  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async {
    final pixels = await _pixels(source);
    final faces = await _detect(source, pixels);
    // スマホの画面などにうっすら写った顔は、元の明るさでは見つからない
    if (darkShare(pixels) >= minDarkShare) {
      final boosted = await Isolate.run(
        () => brightenShadows(pixels),
        debugName: 'shadow-boost',
      );
      faces.addAll(newFaces(await _detect(source, boosted), faces, (r) => r));
    }
    return List.unmodifiable([
      for (final (i, region) in faces.indexed) FaceCandidate('face-$i', region),
    ]);
  }

  Future<List<HideRegion>> _detect(SourcePhoto source, RawPixels pixels) async {
    final result = await _channel.invokeMapMethod<String, Object?>('detect', {
      'bytes': pixels.bytes,
      'width': pixels.width,
      'height': pixels.height,
    });
    if (result == null) throw const FormatException('Missing face result');
    // The native side may shrink the pixels further; boxes are in its size.
    final width = result['width'] as int;
    final height = result['height'] as int;
    if (width <= 0 || height <= 0) throw const FormatException('Invalid size');
    final regions = <HideRegion>[];
    for (final raw in result['faces'] as List<Object?>) {
      // Each face is its bounds, optionally with the face outline
      // ({bounds: [l, t, r, b], contour: [x0, y0, x1, y1, ...]}).
      final (bounds, contour) = switch (raw) {
        {'bounds': final List<Object?> b} => (
          b,
          raw['contour'] as List<Object?>?,
        ),
        final List<Object?> b => (b, null),
        _ => throw const FormatException('Invalid face'),
      };
      final values = bounds.cast<num>();
      if (values.length != 4) throw const FormatException('Invalid bounds');
      final outline = contour?.cast<num>();
      final region = restoreFaceRegion(
        Rect.fromLTRB(
          values[0].toDouble(),
          values[1].toDouble(),
          values[2].toDouble(),
          values[3].toDouble(),
        ),
        contour: outline == null || outline.length.isOdd
            ? null
            : [
                for (var i = 0; i < outline.length; i += 2)
                  Offset(outline[i].toDouble(), outline[i + 1].toDouble()),
              ],
        sourceWidth: source.width,
        sourceHeight: source.height,
        inputWidth: width,
        inputHeight: height,
      );
      if (region != null) regions.add(region);
    }
    return regions;
  }
}

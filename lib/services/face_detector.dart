import 'package:flutter/services.dart';

import '../core/analysis/face_detection.dart';
import '../core/analysis/face_region.dart';
import '../core/photo/analysis_pixels.dart';
import '../core/photo/photo_images.dart';

/// On-device face detection with the bundled ML Kit, on the same decoded
/// pixels text detection uses: the photo is not decoded or sent twice.
class PlatformFaceDetector implements PhotoFaceDetector {
  PlatformFaceDetector({MethodChannel? channel, this._pixels = analysisPixels})
    : _channel = channel ?? defaultChannel;

  static const defaultChannel = MethodChannel('dev.camereon/face_detection');

  final MethodChannel _channel;
  final Future<RawPixels> Function(SourcePhoto) _pixels;

  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async {
    final pixels = await _pixels(source);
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
    final candidates = <FaceCandidate>[];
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
      if (region != null) {
        candidates.add(FaceCandidate('face-${candidates.length}', region));
      }
    }
    return List.unmodifiable(candidates);
  }
}

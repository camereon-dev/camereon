import 'package:flutter/services.dart';

import '../core/detection/region_detector.dart';
import '../core/detection/text_recognizer.dart';
import '../core/detection/text_region.dart';
import '../core/photo/analysis_pixels.dart';

/// 端末内で認識した文字と枠を検査してから検出器に渡す。
class PlatformTextRecognizer implements TextRecognizer {
  PlatformTextRecognizer({
    MethodChannel? channel,
    this._timeout = const Duration(seconds: 60),
  }) : _channel = channel ?? const MethodChannel('dev.camereon/japanese_ocr');

  final MethodChannel _channel;
  final Duration _timeout;

  static const _maxLines = 1000;
  static const _maxGlyphs = 30000;

  @override
  Future<RecognizedText> recognize(RawPixels pixels) async {
    final response = await _channel
        .invokeMapMethod<String, dynamic>('detect', {
          'bytes': pixels.bytes,
          'width': pixels.width,
          'height': pixels.height,
        })
        .timeout(
          _timeout,
          onTimeout: () => throw const RegionDetectionException(),
        );
    final rawLines = response?['lines'];
    if (rawLines is! List || rawLines.length > _maxLines) {
      throw const RegionDetectionException();
    }
    final lines = <List<RecognizedGlyph>>[];
    var count = 0;
    for (final line in rawLines) {
      if (line is! List) throw const RegionDetectionException();
      final glyphs = <RecognizedGlyph>[];
      for (final item in line) {
        if (++count > _maxGlyphs ||
            item is! Map ||
            item['text'] is! String ||
            (item['text'] as String).length > 100 ||
            item['box'] is! List) {
          throw const RegionDetectionException();
        }
        final box = item['box'] as List;
        if (box.length != 4 || box.any((v) => v is! num || !v.isFinite)) {
          throw const RegionDetectionException();
        }
        final r = Rect.fromLTRB(
          (box[0] as num).toDouble(),
          (box[1] as num).toDouble(),
          (box[2] as num).toDouble(),
          (box[3] as num).toDouble(),
        );
        if (r.left < 0 ||
            r.top < 0 ||
            r.right > pixels.width ||
            r.bottom > pixels.height ||
            r.isEmpty) {
          throw const RegionDetectionException();
        }
        glyphs.add((
          text: item['text'] as String,
          box: _oriented(r, item['corners']),
        ));
      }
      lines.add(glyphs);
    }
    return RecognizedText(
      lines: lines,
      truncated: response!['truncated'] == true,
    );
  }

  // 四隅の欠損やつぶれで範囲が小さくならないよう、元の外接矩形を残す。
  Rect _oriented(Rect bounds, Object? raw) {
    if (raw is! List ||
        raw.length != 8 ||
        raw.any((v) => v is! num || !v.isFinite)) {
      return bounds;
    }
    final corners = [
      for (var i = 0; i < 8; i += 2)
        Offset((raw[i] as num).toDouble(), (raw[i + 1] as num).toDouble()),
    ];
    var extent = Rect.fromPoints(corners.first, corners.last);
    for (var i = 0; i < 4; i++) {
      final p = corners[i], q = corners[(i + 1) % 4], r = corners[(i + 2) % 4];
      final a = q - p, b = r - q;
      if (a.dx * b.dy - a.dy * b.dx <= 0 || !bounds.inflate(2).contains(p)) {
        return bounds;
      }
      extent = extent.expandToInclude(Rect.fromPoints(p, p));
    }
    final tolerance = extent.inflate(1);
    if (!tolerance.contains(bounds.topLeft) ||
        !tolerance.contains(bounds.bottomRight)) {
      return bounds;
    }
    return OrientedTextBox(bounds, corners);
  }
}

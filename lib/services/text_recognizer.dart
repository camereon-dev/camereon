import 'package:flutter/services.dart';

import '../core/detection/region_detector.dart';
import '../core/detection/text_recognizer.dart';
import '../core/photo/analysis_pixels.dart';

/// On-device OCR: bundled ML Kit Japanese on Android, Vision on iOS. Only
/// pixels go out and only characters with boxes come back; the reply is
/// checked against fixed limits before use.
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
        glyphs.add((text: item['text'] as String, box: r));
      }
      lines.add(glyphs);
    }
    return RecognizedText(
      lines: lines,
      truncated: response!['truncated'] == true,
    );
  }
}

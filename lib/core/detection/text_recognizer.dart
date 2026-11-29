import 'dart:ui';

import '../photo/analysis_pixels.dart';

/// One recognized character and its box, in the recognized pixels.
typedef RecognizedGlyph = ({String text, Rect box});

/// Text found in an image, line by line. Text is never logged or stored.
class RecognizedText {
  const RecognizedText({required this.lines, this.truncated = false});

  final List<List<RecognizedGlyph>> lines;

  /// The recognizer stopped at its limit; later lines are missing.
  final bool truncated;
}

/// Recognizes Japanese (and Latin) text. Implementations run on the device.
abstract interface class TextRecognizer {
  /// Throws [RegionDetectionException] when recognition fails or its result
  /// is malformed.
  Future<RecognizedText> recognize(RawPixels pixels);
}

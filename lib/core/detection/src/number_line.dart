import 'dart:math' as math;
import 'dart:ui';

/// One OCR line prepared for number detection.
///
/// [positions] holds the bounds of each character in [text]. Spaces and tabs
/// inserted between OCR observations have no bounds.
typedef NumberLine = ({String text, List<Rect?> positions, Rect bounds});

/// A number next to one of these characters is part of a word or an ID.
final wordChar = RegExp(r'[0-9A-Za-z+@\-]');

/// Eight-digit dates such as 2026-11-17 and 20261117.
final dateLike = RegExp(r'^(?:19|20)[0-9]{2}-?[0-9]{2}-?[0-9]{2}$');

/// The digits of a number-like run, reading OCR's O/o as 0. Null if the run has
/// no digit or contains other characters.
String? numberDigits(String raw) {
  // Correct O/o only inside number-like runs, never in the source OCR text.
  if (!RegExp(r'[0-9]').hasMatch(raw)) return null;
  final digits = raw
      .replaceAll(RegExp(r'[Oo]'), '0')
      .replaceAll(RegExp(r'[+ ()\-]'), '');
  return RegExp(r'^[0-9]+$').hasMatch(digits) ? digits : null;
}

bool sameRow(Rect a, Rect b) =>
    math.min(a.bottom, b.bottom) - math.max(a.top, b.top) >=
    math.min(a.height, b.height) * .5;

/// The bounds of the characters from [start] to [end] in [line].
Rect? rangeBounds(NumberLine line, int start, int end) {
  Rect? box;
  for (final position in line.positions.sublist(start, end)) {
    if (position != null) {
      box = box == null ? position : box.expandToInclude(position);
    }
  }
  return box;
}

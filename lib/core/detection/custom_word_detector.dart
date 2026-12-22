import 'dart:math' as math;
import 'dart:ui';

import 'region_detector.dart';
import 'text_region.dart';

typedef CustomWordGlyph = ({String text, Rect bounds});

int _normalizeUnit(int unit) {
  final halfWidth = unit >= 0xff01 && unit <= 0xff5e ? unit - 0xfee0 : unit;
  return halfWidth >= 0x41 && halfWidth <= 0x5a ? halfWidth + 0x20 : halfWidth;
}

String _normalize(String value) =>
    String.fromCharCodes(value.codeUnits.map(_normalizeUnit));

bool _separated(Rect previous, Rect current) {
  final height = math.max(previous.height, current.height);
  return (previous.center.dy - current.center.dy).abs() > height ||
      current.right < previous.left ||
      current.left - previous.right > height * .75;
}

/// OCR の同じ行から登録ワードの文字枠をまとめて返す。
List<RegionCandidate> customWordCandidates(
  List<List<CustomWordGlyph>> lines,
  Iterable<String> words,
  int width,
  int height,
) {
  final normalizedWords = words
      .map((word) => _normalize(word.trim()))
      .where((word) => word.isNotEmpty)
      .toSet();
  if (normalizedWords.isEmpty) return const [];

  final candidates = <RegionCandidate>[];
  for (final line in lines) {
    final text = StringBuffer();
    final positions = <Rect?>[];
    Rect? previous;
    for (final glyph in line) {
      final box = glyph.bounds;
      if (!box.isFinite || box.isEmpty || glyph.text.isEmpty) continue;
      if (previous != null && _separated(previous, box)) {
        text.write(' ');
        positions.add(null);
      }
      final normalized = _normalize(glyph.text);
      text.write(normalized);
      positions.addAll(List<Rect?>.filled(normalized.length, box));
      previous = box;
    }

    final lineText = text.toString();
    for (final word in normalizedWords) {
      var start = 0;
      while (start < lineText.length) {
        final match = lineText.indexOf(word, start);
        if (match < 0) break;
        final boxes = positions
            .getRange(match, match + word.length)
            .whereType<Rect>();
        final region = textRegion(boxes, width, height, padding: 0);
        if (region != null) {
          candidates.add(
            RegionCandidate(kind: CandidateKind.customWord, region: region),
          );
        }
        start = match + 1;
      }
    }
  }
  return candidates;
}

import 'dart:math' as math;
import 'dart:ui';

import '../settings/custom_word.dart';
import 'region_detector.dart';
import 'text_region.dart';

typedef CustomWordGlyph = ({String text, Rect bounds});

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
      .map(normalizeCustomWord)
      .where((word) => word.isNotEmpty)
      .toSet();
  if (normalizedWords.isEmpty) return const [];

  final candidates = <RegionCandidate>[];
  for (final line in lines) {
    final text = StringBuffer();
    final positions = <Rect>[];
    void finishSegment() {
      if (positions.isEmpty) return;
      final value = text.toString();
      // 同じ文字から始まる一致は最長の終端だけで全範囲を表せる。
      final ends = List.filled(value.length, 0);
      for (final word in normalizedWords) {
        var start = value.indexOf(word);
        while (start >= 0) {
          ends[start] = math.max(ends[start], start + word.length);
          start = value.indexOf(word, start + 1);
        }
      }
      for (var start = 0; start < ends.length; start++) {
        var end = ends[start];
        if (end == 0) continue;
        // 重なる一致をまとめてから、元の文字枠で一度だけ領域を作る。
        for (var i = start + 1; i < end; i++) {
          end = math.max(end, ends[i]);
        }
        final region = textRegion(
          positions.getRange(start, end),
          width,
          height,
          padding: 0,
        );
        if (region != null) {
          candidates.add(
            RegionCandidate(kind: CandidateKind.customWord, region: region),
          );
        }
        start = end - 1;
      }
      text.clear();
      positions.clear();
    }

    Rect? previous;
    for (final glyph in line) {
      final box = glyph.bounds;
      if (!box.isFinite || box.isEmpty) {
        finishSegment();
        previous = null;
        continue;
      }
      final normalized = normalizeCustomWord(glyph.text);
      if (normalized.isEmpty) continue;
      if (previous != null && _separated(previous, box)) finishSegment();
      text.write(normalized);
      positions.addAll(List.filled(normalized.length, box));
      previous = box;
    }
    finishSegment();
  }
  return candidates;
}

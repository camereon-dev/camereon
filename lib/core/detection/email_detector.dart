import 'dart:math' as math;
import 'dart:ui';

import 'text_region.dart';
import 'region_detector.dart';

const _atom = r'[a-zA-Z0-9_+\-]+';
const _label = r'[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?';
// 記号の前後に OCR が挿入する空白だけを許す。離れた列にはタブを挟む。
const _dot = r'[ 　]*\.[ 　]*';
const _at = r'[ 　]*@[ 　]*';
final _email = RegExp(
  '(?<![a-zA-Z0-9_+@.-])$_atom(?:$_dot$_atom)*$_at(?:$_label$_dot)+[a-zA-Z]{2,}'
  r'(?![a-zA-Z0-9_@-])',
);

// ドットや下線は背が低いため、隣り合う枠のうち高い方を基準にする。
bool _separated(Rect a, Rect b) {
  final height = math.max(a.height, b.height);
  return (a.center.dy - b.center.dy).abs() > height ||
      b.right < a.left ||
      b.left - a.right > height * .75;
}

/// 同じ行の近接した文字枠から、メールアドレスごとに独立した枠を作る。
List<RegionCandidate> emailCandidates(
  List<List<({String text, Rect bounds})>> lines,
  int width,
  int height,
) {
  final candidates = <RegionCandidate>[];
  for (final line in lines) {
    final text = StringBuffer();
    final positions = <Rect>[];
    Rect? previous;
    for (final glyph in line) {
      final box = glyph.bounds;
      if (previous != null && _separated(previous, box)) {
        text.write('\t');
        positions.add(Rect.zero);
      }
      // 全角の変換は1文字ずつ行い、一致位置と元の文字枠を対応させる。
      for (final unit in glyph.text.codeUnits) {
        text.writeCharCode(
          unit >= 0xff01 && unit <= 0xff5e ? unit - 0xfee0 : unit,
        );
        positions.add(box);
      }
      previous = box;
    }
    for (final match in _email.allMatches(text.toString())) {
      final region = textRegion(
        positions.getRange(match.start, match.end),
        width,
        height,
        padding: 0,
      );
      if (region != null) {
        candidates.add(
          RegionCandidate(kind: CandidateKind.email, region: region),
        );
      }
    }
  }
  return candidates;
}

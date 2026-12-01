import 'dart:math' as math;
import 'dart:ui';

import '../photo/hide_region.dart';
import 'region_detector.dart';
import 'src/financial_numbers.dart';
import 'src/number_line.dart';

/// The existing OCR supplies these glyphs; no extra native OCR call is made.
typedef PhoneGlyph = ({String text, Rect bounds});

/// Short, labelled local numbers are offered without being hidden by default.
class PhoneNumberCandidate extends RegionCandidate {
  const PhoneNumberCandidate({
    required super.region,
    required this.automaticallySelected,
  }) : super(kind: CandidateKind.phone);

  final bool automaticallySelected;
}

final _numbers = RegExp(
  r'(?:\+[0-9Oo]|\([0-9Oo]|[0-9Oo])(?:[0-9Oo ()-]*[0-9Oo])?',
);
const _phoneLabels = r'電話番号|携帯電話|携帯番号|電話|携帯|TEL(?:EPHONE)?|PHONE|連絡先';
final _phoneLabel = RegExp(
  '(?:$_phoneLabels)(?:は)?[ :：.]*\$',
  caseSensitive: false,
);
final _labelOnly = RegExp(
  '^[ ]*(?:$_phoneLabels)[ :：.]*\$',
  caseSensitive: false,
);
final _fixedLine = RegExp(r'^[0Oo][36][ -]+[0-9Oo]{4}[ -]+[0-9Oo]{4}$');
final _numberPunctuation = RegExp(r'^[ ()-]*$');

String _normalize(String text) => String.fromCharCodes([
  for (final unit in text.codeUnits)
    if (unit >= 0xff01 && unit <= 0xff5e)
      unit - 0xfee0
    else if ('‐‑‒–—―−﹣ー'.codeUnits.contains(unit))
      0x2d
    else if (unit == 0x3000 || unit == 0xa0)
      0x20
    else
      unit,
]);

NumberLine _line(List<PhoneGlyph> glyphs) {
  final text = StringBuffer();
  final positions = <Rect?>[];
  Rect? previous;
  Rect? bounds;
  for (final glyph in glyphs) {
    final r = glyph.bounds;
    if (r.isEmpty || !r.isFinite) continue;
    bounds = bounds == null ? r : bounds.expandToInclude(r);
    if (previous != null) {
      final height = math.max(r.height, previous.height);
      final gap = r.left - previous.right;
      if (!sameRow(previous, r) || gap > height) {
        text.write('\t');
        positions.add(null);
      } else if (gap > height * .55) {
        // Leave room for the side bearings of narrow and full-width digits.
        // Only larger gaps create numeric fragments when OCR omits spaces.
        text.write(' ');
        positions.add(null);
      }
    }
    final value = _normalize(glyph.text);
    text.write(value);
    positions.addAll(List<Rect?>.filled(value.length, r));
    previous = r;
  }
  return (
    text: text.toString(),
    positions: positions,
    bounds: bounds ?? Rect.zero,
  );
}

bool _nearby(Rect a, Rect b) =>
    sameRow(a, b) &&
    b.left >= a.right - 2 &&
    b.left - a.right <= math.max(a.height, b.height);

typedef _Fragment = ({String raw, String digits, Rect bounds});
typedef _JoinableLine = ({NumberLine line, _Fragment? head, _Fragment? tail});

_Fragment? _fragment(NumberLine line, RegExpMatch match) {
  final raw = match.group(0)!;
  final digits = numberDigits(raw);
  final bounds = rangeBounds(line, match.start, match.end);
  if (digits == null || bounds == null) return null;
  return (raw: raw, digits: digits, bounds: bounds);
}

_JoinableLine _joinable(NumberLine line) {
  final matches = _numbers.allMatches(line.text).toList();
  if (matches.isEmpty) return (line: line, head: null, tail: null);
  final first = matches.first;
  final last = matches.last;
  return (
    line: line,
    head:
        _numberPunctuation.hasMatch(line.text.substring(0, first.start)) &&
            line.text.substring(first.end).trim().isEmpty
        ? _fragment(line, first)
        : null,
    tail: _numberPunctuation.hasMatch(line.text.substring(last.end))
        ? _fragment(line, last)
        : null,
  );
}

_JoinableLine? _join(_JoinableLine left, _JoinableLine right) {
  final a = left.tail;
  final b = right.head;
  if (a == null || b == null || !_nearby(a.bounds, b.bounds)) return null;
  final international = a.raw.startsWith('+81');
  final fixedPrefix =
      (a.digits == '03' || a.digits == '06') &&
      (b.digits.length == 4 || _fixedLine.hasMatch('${a.raw} ${b.raw}'));
  if (!international &&
      !fixedPrefix &&
      (a.digits.length < 3 || b.digits.length < 3)) {
    return null;
  }
  return _joinable((
    text: '${left.line.text} ${right.line.text}',
    positions: [...left.line.positions, null, ...right.line.positions],
    bounds: left.line.bounds.expandToInclude(right.line.bounds),
  ));
}

// OCR may return parts of one printed row as separate observations. Cache the
// edge fragments so each nearby-line comparison avoids rescanning the text.
List<NumberLine> _joinNearbyLines(List<NumberLine> lines) {
  final edges = lines.map(_joinable).toList();
  final joined = <NumberLine>[];
  final consumed = <int>{};
  for (var i = 0; i < edges.length; i++) {
    if (consumed.contains(i)) continue;
    var current = edges[i];
    for (var j = i + 1; j < edges.length; j++) {
      if (consumed.contains(j)) continue;
      final other = edges[j];
      if (!sameRow(current.line.bounds, other.line.bounds)) continue;
      final merged = _join(current, other) ?? _join(other, current);
      if (merged == null) continue;
      current = merged;
      consumed.add(j);
      // The merged observation may now reach an earlier, skipped neighbor.
      j = i;
    }
    joined.add(current.line);
  }
  return joined;
}

// Spaces join nearby chunks of 3+ digits, with exceptions for +81, 03/06
// fixed-line notation, and card numbers with a valid check digit.
String _numberText(NumberLine line) {
  final units = line.text.codeUnits.toList();
  final shortChunkRuns = _numbers.allMatches(line.text).where((match) {
    final raw = match.group(0)!;
    return _fixedLine.hasMatch(raw) ||
        (raw.startsWith('+81') && (numberDigits(raw)?.length ?? 0) >= 11) ||
        isSplitCardNumber(raw);
  }).toList();
  for (final gap in RegExp(r' +').allMatches(line.text)) {
    final before = RegExp(r'[0-9Oo]+$')
        .firstMatch(line.text.substring(0, gap.start));
    final after = RegExp(r'^[0-9Oo]+').firstMatch(line.text.substring(gap.end));
    if (before == null || after == null) continue;
    final a = rangeBounds(line, before.start, gap.start);
    final b = rangeBounds(line, gap.end, gap.end + after.end);
    final allowShortChunk = shortChunkRuns.any(
      (run) => run.start <= gap.start && run.end >= gap.end,
    );
    if ((allowShortChunk ||
            (before.group(0)!.length >= 3 && after.group(0)!.length >= 3)) &&
        a != null &&
        b != null &&
        // Vision can return the same word bounds for multiple characters.
        (a == b || _nearby(a, b))) {
      continue;
    }
    for (var i = gap.start; i < gap.end; i++) {
      units[i] = 9;
    }
  }
  return String.fromCharCodes(units);
}

bool _automaticallyMaskNumber(String number) {
  // Prefer recall over exact telephone-format validation, including IDs.
  if (number.length >= 9) return true;
  return RegExp(r'^0(?:50|60|70|80|90)[0-9]{4,5}$').hasMatch(number);
}

typedef _NumberMatch = ({Match match, bool financial});

/// Labelled card and bank-account numbers first, then the other number runs
/// that they do not already cover.
Iterable<_NumberMatch> _numberMatches(
  NumberLine line,
  FinancialNumbers financialNumbers,
) sync* {
  final financial = financialNumbers.valuesIn(line);
  for (final match in financial) {
    yield (match: match, financial: true);
  }
  for (final match in _numbers.allMatches(_numberText(line))) {
    if (financial.any((f) => f.start <= match.start && match.end <= f.end)) {
      continue;
    }
    yield (match: match, financial: false);
  }
}

/// Long numbers, labelled card and bank-account numbers, and 7/8 digits with
/// a mobile/IP prefix are automatically selected. Labelled local phone numbers
/// remain optional.
/// OCR text is never retained in results.
List<PhoneNumberCandidate> japanesePhoneNumberCandidates(
  List<List<PhoneGlyph>> lines,
  int imageWidth,
  int imageHeight,
) {
  final result = <PhoneNumberCandidate>[];
  final prepared = _joinNearbyLines(lines.map(_line).toList());
  final financialNumbers = FinancialNumbers(prepared);
  for (var lineIndex = 0; lineIndex < prepared.length; lineIndex++) {
    final line = prepared[lineIndex];
    for (final (:match, :financial) in _numberMatches(line, financialNumbers)) {
      final prefix = line.text.substring(0, match.start);
      final sameLineLabel = _phoneLabel.hasMatch(prefix.split('\t').last);
      if (match.start > 0 &&
          wordChar.hasMatch(line.text[match.start - 1]) &&
          !sameLineLabel &&
          !financial) {
        continue;
      }
      if (match.end < line.text.length &&
          wordChar.hasMatch(line.text[match.end])) {
        continue;
      }
      final number = numberDigits(match.group(0)!);
      if (number == null) continue;
      final box = rangeBounds(line, match.start, match.end);
      if (box == null) continue;
      var labelled = sameLineLabel;
      if (!labelled && lineIndex > 0) {
        final previous = prepared[lineIndex - 1];
        final gap = box.top - previous.bounds.bottom;
        labelled =
            _labelOnly.hasMatch(previous.text) &&
            gap >= -2 &&
            gap <= previous.bounds.height * 2 &&
            (box.left - previous.bounds.left).abs() <=
                math.max(24, previous.bounds.height * 2);
      }
      final complete = financial || _automaticallyMaskNumber(number);
      // A guessed O/o correction must satisfy an automatic masking rule.
      if (RegExp(r'[Oo]').hasMatch(match.group(0)!) && !complete) continue;
      final local =
          labelled &&
          !match.group(0)!.startsWith('+') &&
          RegExp(r'^[1-9][0-9]{6,7}$').hasMatch(number) &&
          !dateLike.hasMatch(match.group(0)!.replaceAll(' ', ''));
      if (!complete && !local) continue;
      final region = HideRegion.fromRect(
        box.inflate(math.max(2, box.height * .15)),
        imageWidth: imageWidth,
        imageHeight: imageHeight,
      );
      if (region == null || result.any((c) => c.region == region)) continue;
      result.add(
        PhoneNumberCandidate(region: region, automaticallySelected: complete),
      );
      if (result.length == 100) return result;
    }
  }
  return result;
}

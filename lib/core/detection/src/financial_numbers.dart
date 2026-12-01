import 'dart:math' as math;
import 'dart:ui';

import 'number_line.dart';

// The shared normalization maps the long vowel mark in カード to a hyphen.
final _label = RegExp(
  r'(?<![A-Za-z0-9@])(?:(?<card>(?:クレジット *)?カ-ド *(?:会員 *)?(?:番号|No\.?)|'
  r'(?:CREDIT +)?CARD *(?:NUMBER|NO\.?|#))|'
  r'口座 *(?:番号|No\.?)|ACCOUNT *(?:NUMBER|NO\.?|#))[ :\t]*',
  caseSensitive: false,
);
final _digits = RegExp(r'[0-9Oo]+(?:[ -]+[0-9Oo]+(?![A-Za-z0-9@]))*');
final _amountSuffix = RegExp(r'^ *(?:円|%|件|人)');

/// Whether [raw], digit groups split by spaces, is a 14–19 digit card number
/// with a valid check digit (Luhn). Such groups may be joined even when they
/// are shorter than the usual three digits.
bool isSplitCardNumber(String raw) {
  if (!raw.contains(' ') || _digits.matchAsPrefix(raw)?.end != raw.length) {
    return false;
  }
  final number = numberDigits(raw);
  if (number == null || number.length < 14 || number.length > 19) return false;
  var sum = 0;
  for (final (i, unit) in number.codeUnits.reversed.indexed) {
    var digit = unit - 0x30;
    if (i.isOdd) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
  }
  return sum % 10 == 0;
}

/// The value is right of the label on the same row, or just below it.
bool _near(Rect label, Rect value) {
  final reach = math.max(24, label.height * 2);
  if (sameRow(label, value)) {
    final gap = value.left - label.right;
    return gap >= -2 && gap <= reach;
  }
  final gap = value.top - label.bottom;
  return gap >= -2 && gap <= reach && (value.left - label.left).abs() <= reach;
}

/// Cards have 14–19 digits; bank accounts 5–8, which must not be a date or an
/// amount.
bool _fits(RegExpMatch label, Match value) {
  final suffix = value.input.substring(value.end);
  if (suffix.isNotEmpty && wordChar.hasMatch(suffix[0])) return false;
  final raw = value.group(0)!;
  final length = numberDigits(raw)?.length ?? 0;
  if (label.namedGroup('card') != null) return length >= 14 && length <= 19;
  return length >= 5 &&
      length <= 8 &&
      !(raw.contains('-') && dateLike.hasMatch(raw)) &&
      !_amountSuffix.hasMatch(suffix);
}

typedef _Label = ({RegExpMatch match, Rect bounds});

/// Card and bank-account numbers that follow a label such as カード番号 or
/// 口座番号.
///
/// OCR may return a label and its value as separate observations, so labels
/// standing alone are collected from every line first.
class FinancialNumbers {
  FinancialNumbers(List<NumberLine> lines)
    : _standalone = [
        for (final line in lines)
          for (final match in _label.allMatches(line.text))
            if (line.text.substring(0, match.start).trim().isEmpty &&
                line.text.substring(match.end).trim().isEmpty)
              (match: match, bounds: line.bounds),
      ];

  final List<_Label> _standalone;

  /// The labelled values in [line], as matches on its text.
  List<Match> valuesIn(NumberLine line) {
    final values = <Match>[];
    for (final label in _label.allMatches(line.text)) {
      final value = _digits.matchAsPrefix(line.text, label.end);
      if (value == null || !_fits(label, value)) continue;
      if (label.group(0)!.contains('\t')) {
        final labelBounds = rangeBounds(line, label.start, label.end);
        final valueBounds = rangeBounds(line, value.start, value.end);
        if (labelBounds == null ||
            valueBounds == null ||
            !_near(labelBounds, valueBounds)) {
          continue;
        }
      }
      values.add(value);
    }

    // A value at the start of a line may belong to a label observed nearby.
    if (_standalone.isEmpty) return values;
    final offset = line.text.length - line.text.trimLeft().length;
    final leading = _digits.matchAsPrefix(line.text, offset);
    if (leading == null) return values;
    final bounds = rangeBounds(line, leading.start, leading.end);
    if (bounds != null &&
        _standalone.any(
          (label) => _near(label.bounds, bounds) && _fits(label.match, leading),
        )) {
      values.add(leading);
    }
    return values;
  }
}

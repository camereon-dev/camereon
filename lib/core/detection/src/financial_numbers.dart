import 'dart:math' as math;
import 'dart:ui';

import 'number_line.dart';

// The shared normalization maps the long vowel mark in カード to a hyphen, and
// full-width brackets and colons to ASCII.
const _cardLabel =
    r'(?:クレジット *)?カ-ド *(?:会員 *)?(?:番号|No\.?)|'
    r'(?:CREDIT +)?CARD *(?:NUMBER|NO\.?|#)';
const _accountLabel = r'口座 *(?:番号|No\.?)|ACCOUNT *(?:NUMBER|NO\.?|#)';
// A deposit type may follow the label or replace it, as in transfer details
// such as "○○支店 普通 1234567". A single 普 or 当 needs brackets so that
// 担当 1234567 is not read as an account.
const _depositType = r'(?:普通|当座|貯蓄)(?:預金)?(?:口座)?|\((?:普通?|当座?|貯蓄)(?:預金)?\)';
final _label = RegExp(
  '(?<![A-Za-z0-9@])(?:(?<card>$_cardLabel)|'
  '(?:$_accountLabel)(?:[ :\\t]*(?:$_depositType))?|$_depositType|'
  // Japan Post Bank accounts are written as 記号 12345 番号 12345678.
  '(?<mark>記号)|(?<number>番号))[ :\\t]*',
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

/// A 記号 line is left of the 番号 label on the same row, or just above it.
bool _follows(Rect mark, Rect label) {
  final reach = math.max(24, mark.height * 2);
  if (sameRow(mark, label)) {
    final gap = label.left - mark.right;
    return gap >= -2 && gap <= reach * 4;
  }
  final gap = label.top - mark.bottom;
  return gap >= -2 && gap <= reach && (label.left - mark.left).abs() <= reach;
}

typedef _Label = ({RegExpMatch match, Rect bounds});

/// Card and bank-account numbers that follow a label such as カード番号,
/// 口座番号, 普通 or 記号・番号.
///
/// OCR may return a label and its value as separate observations, so labels
/// standing alone, and lines that mention 記号, are collected from every line
/// first.
class FinancialNumbers {
  FinancialNumbers(List<NumberLine> lines) {
    for (final line in lines) {
      for (final match in _label.allMatches(line.text)) {
        if (match.namedGroup('mark') != null) _marks.add(line.bounds);
        if (line.text.substring(0, match.start).trim().isEmpty &&
            line.text.substring(match.end).trim().isEmpty) {
          _standalone.add((match: match, bounds: line.bounds));
        }
      }
    }
  }

  final List<_Label> _standalone = [];
  final List<Rect> _marks = [];

  /// 番号 alone also labels order and phone numbers (注文番号, 電話番号), so
  /// it counts only after 記号 in the same line or a line nearby.
  bool _allowed(RegExpMatch label, String text, Rect bounds) =>
      label.namedGroup('number') == null ||
      text.substring(0, label.start).contains('記号') ||
      _marks.any((mark) => _follows(mark, bounds));

  /// The labelled values in [line], as matches on its text.
  List<Match> valuesIn(NumberLine line) {
    final values = <Match>[];
    for (final label in _label.allMatches(line.text)) {
      if (!_allowed(label, line.text, line.bounds)) continue;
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
          (label) =>
              _allowed(label.match, label.match.input, label.bounds) &&
              _near(label.bounds, bounds) &&
              _fits(label.match, leading),
        )) {
      values.add(leading);
    }
    return values;
  }
}

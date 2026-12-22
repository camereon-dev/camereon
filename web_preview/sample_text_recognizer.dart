import 'dart:ui';

import 'package:camereon/core/detection/text_recognizer.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';

/// サンプル写真（assets/sample/parcel_ja.png）の一辺の画素数。
const _sampleSide = 640;

/// サンプル写真に書いた文字と行の枠。assets/sample/parcel_ja.json の正解データと同じ。
const _sampleLines = [
  ('お届け先', Rect.fromLTRB(80, 210, 192, 236)),
  ('山田 花子 様', Rect.fromLTRB(80, 269, 232, 296)),
  ('東京都サンプル区一丁目2-3', Rect.fromLTRB(80, 329, 427, 356)),
  ('電話 03-0000-1234', Rect.fromLTRB(80, 390, 310, 415)),
];

/// 端末の OCR の代わりに、サンプル写真の正解データを返す。
/// Web では ML Kit を使えないため。住所・番号の判定は本物の検出器が行う。
/// サンプル写真以外では何も読み取らない。
class SampleTextRecognizer implements TextRecognizer {
  const SampleTextRecognizer();

  @override
  Future<RecognizedText> recognize(RawPixels pixels) async {
    if (pixels.width != _sampleSide || pixels.height != _sampleSide) {
      return const RecognizedText(lines: []);
    }
    return RecognizedText(
      lines: [for (final (text, box) in _sampleLines) _glyphs(text, box)],
    );
  }
}

// 端末の OCR と同じく1文字ずつの枠にする。幅は全角を1、半角を0.55、空白を0.25として割り振る。
List<RecognizedGlyph> _glyphs(String text, Rect line) {
  double weight(String c) => c == ' '
      ? .25
      : c.codeUnitAt(0) > 0xff
      ? 1
      : .55;
  final characters = text.split('');
  final unit =
      line.width / characters.fold<double>(0, (sum, c) => sum + weight(c));
  final glyphs = <RecognizedGlyph>[];
  var left = line.left;
  for (final c in characters) {
    final right = left + weight(c) * unit;
    if (c != ' ') {
      glyphs.add((
        text: c,
        box: Rect.fromLTRB(left, line.top, right, line.bottom),
      ));
    }
    left = right;
  }
  return glyphs;
}

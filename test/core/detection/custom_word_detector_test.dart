import 'dart:typed_data';
import 'dart:ui';

import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/custom_word_detector.dart';
import 'package:camereon/core/detection/japanese_address_detector.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/detection/text_recognizer.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/services/app_services.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Glyph = CustomWordGlyph;

class _Recognizer implements TextRecognizer {
  _Recognizer(this.lines);
  final List<List<RecognizedGlyph>> lines;

  @override
  Future<RecognizedText> recognize(RawPixels pixels) async =>
      RecognizedText(lines: lines);
}

List<_Glyph> _glyphs(String value, {double left = 0, double top = 10}) => [
  for (var i = 0; i < value.length; i++)
    (text: value[i], bounds: Rect.fromLTWH(left + i * 10, top, 10, 16)),
];

void main() {
  test('重複した一致を端まで隠し、別の出現位置も残す', () {
    for (final (input, words, length) in [
      ('ABCDEFG', ['ABCDEF', 'BCDEFG'], 7),
      ('AAAAA', ['AAAA'], 5),
    ]) {
      final found = customWordCandidates(
        [_glyphs('$input/$input')],
        words,
        300,
        100,
      );
      expect(found.map((c) => c.region.toRect()), [
        Rect.fromLTWH(0, 10, length * 10.0, 16),
        Rect.fromLTWH((length + 1) * 10.0, 10, length * 10.0, 16),
      ]);
    }
  });

  test('登録語の空白をOCRが省いても位置を保ち、列や行をまたがない', () {
    for (final gap in ['', ' ', '　']) {
      final input = 'xＡ${gap}By';
      final found = customWordCandidates([_glyphs(input)], ['a　b'], 200, 100);
      expect(
        found.single.region.toRect(),
        Rect.fromLTRB(10, 10, (input.length - 1) * 10.0, 26),
      );
    }
    expect(
      customWordCandidates(
        [
          [..._glyphs('a'), ..._glyphs('b', left: 80)],
          _glyphs('a'),
          _glyphs('b', top: 40),
        ],
        ['a b'],
        200,
        100,
      ),
      isEmpty,
    );
  });

  test('登録語を大文字小文字と全角英数字を区別せずに見つける', () {
    final candidates = customWordCandidates(
      [_glyphs('連絡先：ＮＡＯＹＡ@example.com')],
      ['naoya@EXAMPLE.com'],
      500,
      100,
    );

    expect(candidates, hasLength(1));
    expect(candidates.single.kind, CandidateKind.customWord);
    expect(
      candidates.single.region.toRect(),
      const Rect.fromLTRB(40, 10, 210, 26),
    );
  });

  test('文字枠をまたいで探すが、離れた文字列や別の行はつながない', () {
    final candidates = customWordCandidates(
      [
        [..._glyphs('sec'), ..._glyphs('ret', left: 80)],
        _glyphs('ret', top: 60),
      ],
      ['secret'],
      300,
      100,
    );

    expect(candidates, isEmpty);
  });

  test('同じ行の登録語がある範囲だけを候補にする', () {
    final candidates = customWordCandidates(
      [_glyphs('メモ：secretです')],
      ['secret'],
      300,
      100,
    );

    expect(candidates, hasLength(1));
    expect(
      candidates.single.region.toRect(),
      const Rect.fromLTRB(30, 10, 90, 26),
    );
  });

  test('AppServices が設定の登録語を OCR 検出器へ渡す', () {
    const settings = AppSettings(customWords: ['架空の登録語']);
    final detector = AppServices().textDetector(
      settings.addressMode,
      customWords: settings.customWords,
    ) as JapaneseAddressDetector;
    expect(detector.customWords, settings.customWords);
  });

  test('住所・番号・メール検出と同じOCR結果から登録語を返す', () async {
    final detector = JapaneseAddressDetector(
      recognizer: _Recognizer([
        [
          for (var i = 0; i < 'secret'.length; i++)
            (text: 'secret'[i], box: Rect.fromLTWH(10 + i * 10, 20, 10, 16)),
        ],
      ]),
      pixels: (_) async => RawPixels(Uint8List(0), 100, 100),
      addressMode: AddressDetectionMode.off,
      customWords: ['secret'],
    );
    final result = await detector.detect(
      SourcePhoto(bytes: Uint8List(0), width: 200, height: 300),
    );

    expect(result.candidates, hasLength(1));
    expect(result.candidates.single.kind, CandidateKind.customWord);
    expect(
      result.candidates.single.region.toRect(),
      const Rect.fromLTRB(20, 60, 140, 108),
    );
  });
}

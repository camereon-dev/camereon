import 'dart:ui';

import 'package:camereon/core/detection/email_detector.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Glyph = ({String text, Rect bounds});

List<_Glyph> _glyphs(String value, {double left = 0}) => [
  for (var i = 0; i < value.length; i++)
    (text: value[i], bounds: Rect.fromLTWH(left + i * 8, 10, 8, 16)),
];

void main() {
  for (final address in [
    'user@example.com',
    'taro.yamada+shop@example.co.jp',
    'foo_bar-x2@example.com',
    'team . test ＠ example . com',
    'Ａ１．ｂ＋ｃ＠ｅｘａｍｐｌｅ．ｃｏ．ｊｐ',
  ]) {
    test('ラベルと句点を除き $address の文字枠をすべて覆う', () {
      final label = _glyphs('お問い合わせ：');
      final glyphs = _glyphs(address, left: label.last.bounds.right);
      final candidates = emailCandidates(
        [
          [
            ...label,
            ...glyphs,
            ..._glyphs('。', left: glyphs.last.bounds.right),
          ],
        ],
        1000,
        100,
      );
      expect(candidates.single.kind, CandidateKind.email);
      expect(
        candidates.single.region.toRect(),
        glyphs.first.bounds.expandToInclude(glyphs.last.bounds),
      );
    });
  }

  test('同じ行の2件を読点で区切り、それぞれの文字枠だけを隠す', () {
    const a = (text: 'one@example.com', bounds: Rect.fromLTRB(5, 10, 120, 28));
    const b = (
      text: 'two@example.co.jp',
      bounds: Rect.fromLTRB(134, 8, 270, 28),
    );
    final candidates = emailCandidates(
      [
        [a, (text: '、', bounds: const Rect.fromLTRB(121, 20, 130, 28)), b],
      ],
      300,
      40,
    );
    expect(candidates.map((c) => c.region.toRect()), [a.bounds, b.bounds]);
  });

  test('背の低いドットの後にもドメインが続く', () {
    final candidates = emailCandidates(
      [
        [
          (text: 'user@example', bounds: const Rect.fromLTRB(2, 8, 96, 24)),
          (text: '.', bounds: const Rect.fromLTRB(98, 22, 100, 24)),
          (text: 'com', bounds: const Rect.fromLTRB(103, 10, 127, 24)),
        ],
      ],
      150,
      40,
    );
    expect(
      candidates.single.region.toRect(),
      const Rect.fromLTRB(2, 8, 127, 24),
    );
  });

  test('不完全な表記や行・列をまたぐ組み合わせは候補にしない', () {
    expect(
      emailCandidates(
        [
          _glyphs('@user'),
          _glyphs('example.com'),
          _glyphs('user@'),
          _glyphs('example.com'),
          [..._glyphs('user@'), ..._glyphs('example.com', left: 200)],
        ],
        500,
        100,
      ),
      isEmpty,
    );
  });
}

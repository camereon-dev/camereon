import 'dart:ui';

import 'package:camereon/core/detection/email_detector.dart';
import 'package:camereon/core/detection/japanese_address_detector.dart';
import 'package:camereon/core/detection/japanese_phone_number_detector.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/image_photo_processor.dart';
import 'package:camereon/features/editor/candidate_hits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const email = 'account.test@example.com';
List<PhoneGlyph> row(String text, {double rise = 4, double y = 10}) => [
  for (var i = 0; i < text.length; i++)
    (text: text[i], bounds: Rect.fromLTWH(10 + i * 10, y + rise * i, 10, 16)),
];

void main() {
  for (final rise in [-4.0, 4.0]) {
    test('傾き $rise でも隣の行を巻き込まず、先頭と末尾を含む全画素を隠す', () {
      final glyphs = row(email, rise: rise, y: rise < 0 ? 102 : 10);
      final region = emailCandidates([glyphs], 260, 160).single.region;
      expect(region.shape, HideShape.polygon);
      for (final g in glyphs) {
        for (var y = g.bounds.top + .5; y < g.bounds.bottom; y++) {
          for (var x = g.bounds.left + .5; x < g.bounds.right; x++) {
            expect(region.contains(Offset(x, y)), isTrue);
          }
        }
      }
      expect(region.contains(const Offset(125, 106)), isFalse);
    });
  }

  test('住所・番号も同じように傾きに沿って隠す', () {
    final places = japaneseAddressCandidates(
      [
        [for (final g in row('東京都')) AddressGlyph(g.text, g.bounds)],
      ],
      260,
      160,
    );
    final numbers = japanesePhoneNumberCandidates(
      [row('09000000000')],
      260,
      160,
    );
    for (final candidate in [places.single, numbers.single]) {
      expect(candidate.region.shape, HideShape.polygon);
      expect(candidate.region.contains(const Offset(15, 18)), isTrue);
    }
  });

  test('写真の端で切れても枠が縮まず、横の空白はタップに反応しない', () {
    final glyphs = row(email, y: 0);
    final c = emailCandidates([glyphs], 238, 100).single;
    expect(c.region.contains(const Offset(10.5, .5)), isTrue);
    expect(c.region.contains(const Offset(237.5, 99.5)), isTrue);
    expect(candidatesAt(const Offset(40, 85), 1, [c]), isEmpty);
    expect(candidatesAt(const Offset(115, 47), 1, [c]), [c]);
  });

  test('隣り合う斜めのメールは別々に選べる', () {
    final found = emailCandidates([row(email), row(email, y: 42)], 260, 160);
    expect(found, hasLength(2));
    expect(candidatesAt(const Offset(115, 58), 1, found), [found.first]);
    expect(candidatesAt(const Offset(115, 90), 1, found), [found.last]);
  });

  test('保存した JPEG で文字の画素が消え、斜めの枠の外は残る', () async {
    final glyphs = row(email);
    final region = emailCandidates([glyphs], 260, 160).single.region;
    final photo = img.Image(width: 260, height: 160);
    final white = img.ColorRgb8(255, 255, 255);
    for (final g in glyphs) {
      final p = g.bounds.center;
      img.fillCircle(
        photo,
        x: p.dx.toInt(),
        y: p.dy.toInt(),
        radius: 3,
        color: white,
      );
    }
    img.fillCircle(photo, x: 35, y: 95, radius: 6, color: white);
    final processor = ImagePhotoProcessor();
    final source = await processor.normalize(img.encodePng(photo));
    final output = img.decodeJpg(
      (await processor.redact(source, [region])).bytes,
    )!;
    for (final g in glyphs) {
      final p = g.bounds.center;
      expect(output.getPixel(p.dx.toInt(), p.dy.toInt()).r, lessThan(60));
    }
    expect(output.getPixel(35, 95).r, greaterThan(210));
  });
}

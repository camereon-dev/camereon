import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/japanese_address_detector.dart';
import 'package:camereon/core/detection/japanese_phone_number_detector.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';
import 'package:camereon/services/text_recognizer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/combined-japanese-ocr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('単語全体に同じ枠が返っても四隅で傾きを復元し、不正な四隅なら矩形で隠す', () async {
    const address = 'team@example.com';
    final photo = SourcePhoto(
      bytes: img.encodePng(img.Image(width: 400, height: 200)),
      width: 400,
      height: 200,
    );
    for (final corners in [
      [20, 10, 140, 58, 134, 73, 14, 25],
      [20, 10, 140, 58, 134, 73, 134, 73],
      [1, 2, 3],
    ]) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {
          'lines': [
            [
              for (final char in address.split(''))
                {
                  'text': char,
                  'box': [14, 10, 140, 73],
                  'corners': corners,
                },
            ],
          ],
        },
      );
      final result = await JapaneseAddressDetector(
        recognizer: PlatformTextRecognizer(channel: channel),
        pixels: (photo) => rawThumbnail(photo, 200),
        addressMode: AddressDetectionMode.off,
      ).detect(photo);
      final r = result.candidates.single.region;
      expect(r.contains(const Offset(40, 24)), isTrue);
      expect(r.contains(const Offset(270, 135)), isTrue);
      final tilted = corners.last == 25;
      expect(r.shape, tilted ? HideShape.polygon : HideShape.rectangle);
      expect(r.contains(const Offset(50, 120)), !tilted);
    }
  });
  test('縮小画像のメールの文字枠を元写真に戻す', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return {
        'lines': [
          [
            {
              'text': '連絡：',
              'box': [0, 8, 20, 20],
            },
            {
              'text': 'user@',
              'box': [20, 8, 45, 20],
            },
            {
              'text': 'example.com',
              'box': [46, 9, 100, 21],
            },
            {
              'text': '。',
              'box': [100, 15, 104, 21],
            },
          ],
        ],
      };
    });
    final photo = SourcePhoto(
      bytes: img.encodePng(img.Image(width: 400, height: 100)),
      width: 400,
      height: 100,
    );
    final result = await JapaneseAddressDetector(
      recognizer: PlatformTextRecognizer(channel: channel),
      pixels: (photo) => rawThumbnail(photo, 200),
      addressMode: AddressDetectionMode.off,
    ).detect(photo);
    expect(calls, 1);
    expect(result.candidates.single.kind, CandidateKind.email);
    expect(
      result.candidates.single.region.toRect(),
      const Rect.fromLTRB(40, 16, 200, 42),
    );
  });
  test(
    'one OCR response supplies address, phone and financial number candidates',
    () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        expect(call.method, 'detect');
        return {
          'lines': [
            for (final (row, text) in [
              '東京都',
              '〒100-0001',
              'TEL:03-0000-1234',
              'TEL:12345678',
              '管理番号:09000009999',
              'TEL:123-4567',
              '050-1234 5678',
              '口座番号:0012345',
              'CARDNO4000 0000 0000 00 02',
            ].indexed)
              [
                for (var i = 0; i < text.length; i++)
                  {
                    'text': text[i],
                    'box': [
                      10 + i * 10,
                      10 + row * 30,
                      20 + i * 10,
                      26 + row * 30,
                    ],
                  },
              ],
          ],
        };
      });
      final photo = SourcePhoto(
        bytes: img.encodePng(img.Image(width: 400, height: 320)),
        width: 400,
        height: 320,
      );
      final result = await JapaneseAddressDetector(
        recognizer: PlatformTextRecognizer(channel: channel),
      ).detect(photo);
      expect(calls, 1);
      expect(
        result.candidates.where((c) => c.kind == CandidateKind.address),
        hasLength(greaterThanOrEqualTo(2)),
      );
      final phones = result.candidates
          .whereType<PhoneNumberCandidate>()
          .toList();
      expect(phones, hasLength(7));
      expect(phones.map((p) => p.automaticallySelected), [
        true,
        false,
        true,
        false,
        true,
        true,
        true,
      ]);
      final addressBoxes = result.candidates
          .where((c) => c.kind == CandidateKind.address)
          .map((c) => c.region.toRect());
      expect(
        addressBoxes.where(
          (box) =>
              (box.top >= 155 && box.top < 215) ||
              phones.skip(5).any((p) => p.region.toRect().overlaps(box)),
        ),
        isEmpty,
      );
      expect(phones.first.region.top, 67);
      expect(phones.first.region.left, 47);
      expect(phones[5].region.toRect(), const Rect.fromLTRB(57, 217, 133, 239));
      expect(phones[6].region.toRect(), const Rect.fromLTRB(67, 247, 273, 269));
      final off = await JapaneseAddressDetector(
        recognizer: PlatformTextRecognizer(channel: channel),
        addressMode: AddressDetectionMode.off,
      ).detect(photo);
      expect(calls, 2);
      expect(
        off.candidates.map((c) => c.kind),
        everyElement(CandidateKind.phone),
      );
      expect(off.candidates.map((c) => c.region), phones.map((c) => c.region));
    },
  );
}

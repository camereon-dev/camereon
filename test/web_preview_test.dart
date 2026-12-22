import 'dart:typed_data';

import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/japanese_address_detector.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:flutter_test/flutter_test.dart';

import '../web_preview/sample_text_recognizer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Web プレビューの編集画面が、サンプル写真で隠す枠を出せることを確かめる
  test('サンプル写真の正解データから、本物の検出器で住所と電話番号を見つける', () async {
    final photo = SourcePhoto(bytes: Uint8List(0), width: 640, height: 640);
    final result = await JapaneseAddressDetector(
      recognizer: const SampleTextRecognizer(),
      pixels: (_) async => RawPixels(Uint8List(0), 640, 640),
    ).detect(photo);
    bool hides(CandidateKind kind, Offset point) => result.candidates.any(
      (c) => c.kind == kind && c.region.contains(point),
    );
    // 「東京都サンプル区一丁目2-3」と「03-0000-1234」の行の中ほど
    expect(hides(CandidateKind.address, const Offset(250, 342)), isTrue);
    expect(hides(CandidateKind.phone, const Offset(250, 402)), isTrue);
    // 見出しの「お届け先」は隠さない
    expect(
      result.candidates.any((c) => c.region.contains(const Offset(130, 223))),
      isFalse,
    );
  });

  test('サンプル写真以外の大きさでは何も読み取らない', () async {
    final text = await const SampleTextRecognizer().recognize(
      RawPixels(Uint8List(0), 800, 600),
    );
    expect(text.lines, isEmpty);
  });

  test('住所の設定を切っていても電話番号は見つける', () async {
    final result = await JapaneseAddressDetector(
      recognizer: const SampleTextRecognizer(),
      pixels: (_) async => RawPixels(Uint8List(0), 640, 640),
      addressMode: AddressDetectionMode.off,
    ).detect(SourcePhoto(bytes: Uint8List(0), width: 640, height: 640));
    expect(result.candidates.map((c) => c.kind), contains(CandidateKind.phone));
    expect(
      result.candidates.map((c) => c.kind),
      isNot(contains(CandidateKind.address)),
    );
  });
}

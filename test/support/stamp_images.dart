import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camereon/core/photo/stamp_image.dart';

/// 一色の小さな [StampImage]。表示用の画像は透明。
StampImage testStamp({int side = 2, String? emoji, int red = 255}) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  return StampImage(
    image: recorder.endRecording().toImageSync(side, side),
    rgba: Uint8List.fromList([
      for (var i = 0; i < side * side; i++) ...[red, 0, 0, 255],
    ]),
    side: side,
    emoji: emoji,
  );
}

/// 絵文字も写真も小さな一色の画像にする。呼ばれた回数と受け取った写真を覚える。
class FakeStamps implements StampRenderer {
  final emojis = <String>[];
  final photos = <Uint8List>[];
  bool unreadable = false;

  @override
  Future<StampImage> emoji(String emoji) async {
    emojis.add(emoji);
    return testStamp(emoji: emoji);
  }

  @override
  Future<StampImage?> photo(Uint8List bytes) async {
    photos.add(bytes);
    return unreadable ? null : testStamp(red: 10);
  }
}

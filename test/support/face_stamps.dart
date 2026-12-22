import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camereon/core/photo/face_stamp.dart';

/// 一色の小さな [FaceStamp]。表示用の画像は透明。
FaceStamp testStamp({int side = 2, String? emoji, int red = 255}) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  return FaceStamp(
    image: recorder.endRecording().toImageSync(side, side),
    rgba: Uint8List.fromList([
      for (var i = 0; i < side * side; i++) ...[red, 0, 0, 255],
    ]),
    side: side,
    emoji: emoji,
  );
}

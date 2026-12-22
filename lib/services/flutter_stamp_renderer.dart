import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/photo/stamp_image.dart';

/// 端末の絵文字フォントと画像デコーダーで、枠に重ねる画像を作る。
final class FlutterStampRenderer implements StampRenderer {
  const FlutterStampRenderer({
    this.emojiSide = 512,
    this.photoSide = 1024,
    this.maxInputBytes = 128 * 1024 * 1024,
  });

  /// 絵文字の画像の一辺。絵文字フォントの元の大きさより十分大きい。
  final int emojiSide;

  /// 写真の画像の一辺。大きく写った枠に重ねても粗く見えない大きさ。
  final int photoSide;
  final int maxInputBytes;

  @override
  Future<StampImage> emoji(String emoji) async {
    // 字形の位置と大きさはフォントの行の高さで変わるので、一度描いて実際に色の付いた
    // 範囲を測り、正方形の真ん中にそろえて描き直す
    final room = emojiSide * 3 ~/ 2;
    final draft = await _record(room, (canvas, side) {
      final painter = TextPainter(
        text: TextSpan(
          text: emoji,
          style: TextStyle(fontSize: emojiSide * .8),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final fit = math.min(1.0, side / math.max(painter.width, painter.height));
      canvas
        ..translate(side / 2, side / 2)
        ..scale(fit);
      painter
        ..paint(canvas, Offset(-painter.width / 2, -painter.height / 2))
        ..dispose();
    });
    try {
      final ink = _inkBounds(draft);
      if (ink == null) throw StateError('emoji has no glyph');
      final scale = emojiSide * .92 / math.max(ink.width, ink.height);
      final stamp = await _record(emojiSide, (canvas, side) {
        canvas.drawImageRect(
          draft.image,
          ink,
          Rect.fromCenter(
            center: Offset(side / 2, side / 2),
            width: ink.width * scale,
            height: ink.height * scale,
          ),
          Paint()..filterQuality = FilterQuality.medium,
        );
      });
      return StampImage(
        image: stamp.image,
        rgba: stamp.rgba,
        side: stamp.side,
        emoji: emoji,
      );
    } finally {
      draft.dispose();
    }
  }

  /// 色の付いた画素を囲む範囲。何も描かれていなければ null。
  static Rect? _inkBounds(StampImage stamp) {
    final side = stamp.side;
    var left = side, top = side, right = -1, bottom = -1;
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        if (stamp.rgba[(y * side + x) * 4 + 3] == 0) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (right < 0) return null;
    return Rect.fromLTRB(
      left.toDouble(),
      top.toDouble(),
      right + 1.0,
      bottom + 1.0,
    );
  }

  @override
  Future<StampImage?> photo(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxInputBytes) return null;
    ui.Codec? codec;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      // パノラマ写真の中央を使う場合も、長辺の画素数が膨らまないようにする。
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final shorter = math.min(width, height);
          final longer = math.max(width, height);
          final scale = math.min(
            1.0,
            math.min(photoSide / shorter, 4 * photoSide / longer),
          );
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final shorter = math.min(image.width, image.height);
        final crop = Rect.fromCenter(
          center: Offset(image.width / 2, image.height / 2),
          width: shorter.toDouble(),
          height: shorter.toDouble(),
        );
        return await _record(math.min(photoSide, shorter), (canvas, side) {
          final square = Rect.fromLTWH(0, 0, side, side);
          canvas
            ..clipPath(Path()..addOval(square))
            ..drawImageRect(
              image,
              crop,
              square,
              Paint()..filterQuality = FilterQuality.medium,
            );
        });
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    } finally {
      codec?.dispose();
    }
  }

  Future<StampImage> _record(
    int side,
    void Function(Canvas canvas, double side) draw,
  ) async {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder), side.toDouble());
    final picture = recorder.endRecording();
    final ui.Image image;
    try {
      image = await picture.toImage(side, side);
    } finally {
      picture.dispose();
    }
    try {
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) throw StateError('stamp pixels');
      return StampImage(
        image: image,
        rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        side: side,
      );
    } catch (_) {
      image.dispose();
      rethrow;
    }
  }
}

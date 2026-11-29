import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'photo_images.dart';

/// Decoded RGBA pixels, row by row, 4 bytes each.
class RawPixels {
  const RawPixels(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Decode the normalized photo once, bounded to [maxSide], as RGBA pixels.
/// Encoding a 2560px PNG took 0.8-0.95s on the emulator; raw bytes take ~60ms.
Future<RawPixels> rawThumbnail(SourcePhoto photo, int maxSide) async {
  final longest = photo.width > photo.height ? photo.width : photo.height;
  final scale = longest > maxSide ? maxSide / longest : 1.0;
  final codec = await ui.instantiateImageCodec(
    photo.bytes,
    targetWidth: (photo.width * scale).round().clamp(1, maxSide),
    targetHeight: (photo.height * scale).round().clamp(1, maxSide),
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (data == null) throw StateError('Could not read pixels');
      return RawPixels(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        frame.image.width,
        frame.image.height,
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// The longest side of the pixels the detectors see.
const analysisSide = 2560;

final _analysis = Expando<Future<RawPixels>>('analysis pixels');

/// [photo] decoded once for analysis, at most [analysisSide] on the longest
/// side. Text and face detection share it instead of each decoding the full
/// photo again. Call [releaseAnalysisPixels] once detection is done.
Future<RawPixels> analysisPixels(SourcePhoto photo) {
  final cached = _analysis[photo];
  if (cached != null) return cached;
  final pixels = rawThumbnail(photo, analysisSide);
  _analysis[photo] = pixels;
  // A failed decode is not kept: the next attempt (a retry) tries again.
  unawaited(
    pixels.then(
      (_) {},
      onError: (Object _) {
        if (identical(_analysis[photo], pixels)) _analysis[photo] = null;
      },
    ),
  );
  return pixels;
}

/// Frees the shared pixels of [photo] (about 20MB for a large photo).
void releaseAnalysisPixels(SourcePhoto photo) => _analysis[photo] = null;

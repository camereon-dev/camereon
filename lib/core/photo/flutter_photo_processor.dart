import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'hide_region.dart';
import 'image_photo_processor.dart';
import 'photo_images.dart';
import 'photo_processing_exception.dart';
import 'photo_processor.dart';

/// Preview/analysis and editing use the same platform decoder, including EXIF
/// orientation and device JPEG variants. Only decoded pixels enter the editor;
/// export still uses the isolated, metadata-free redaction worker.
final class FlutterPhotoProcessor implements PhotoProcessor {
  FlutterPhotoProcessor({
    this.maxPixels = 25000000,
    this.maxInputBytes = 128 * 1024 * 1024,
  }) : _exporter = ImagePhotoProcessor(
         maxPixels: maxPixels,
         maxInputBytes: maxInputBytes,
       );

  final int maxPixels;
  final int maxInputBytes;
  final ImagePhotoProcessor _exporter;

  @override
  Future<SourcePhoto> normalize(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const PhotoProcessingException(PhotoProcessingFailure.invalidImage);
    }
    if (bytes.length > maxInputBytes) {
      throw const PhotoProcessingException(
        PhotoProcessingFailure.imageTooLarge,
      );
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width <= 0 || descriptor.height <= 0) {
        throw const PhotoProcessingException(
          PhotoProcessingFailure.invalidImage,
        );
      }
      if (descriptor.width > maxPixels ~/ descriptor.height) {
        throw const PhotoProcessingException(
          PhotoProcessingFailure.imageTooLarge,
        );
      }
      // Already a plain PNG (screenshots, photos the iOS side normalized):
      // nothing to rotate or strip, so skip decoding and re-encoding it.
      if (isPlainPng(bytes)) {
        return SourcePhoto(
          bytes: bytes.asUnmodifiableView(),
          width: descriptor.width,
          height: descriptor.height,
        );
      }
      codec = await descriptor.instantiateCodec();
      if (codec.frameCount != 1) {
        throw const PhotoProcessingException(
          PhotoProcessingFailure.unsupportedFormat,
        );
      }
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (png == null) {
          throw const PhotoProcessingException(
            PhotoProcessingFailure.encodingFailed,
          );
        }
        return SourcePhoto(
          bytes: png.buffer
              .asUint8List(png.offsetInBytes, png.lengthInBytes)
              .asUnmodifiableView(),
          width: frame.image.width,
          height: frame.image.height,
        );
      } finally {
        frame.image.dispose();
      }
    } on PhotoProcessingException {
      rethrow;
    } catch (_) {
      throw const PhotoProcessingException(PhotoProcessingFailure.invalidImage);
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  @override
  Future<RedactedJpeg> redact(SourcePhoto photo, List<HideRegion> regions) =>
      _exporter.redact(photo, regions);
}

/// PNG chunks that carry pixels or only affect how they decode the same way
/// everywhere. Anything else (text, time, EXIF/orientation, gamma, animation)
/// means the PNG is re-encoded.
const _plainPngChunks = {
  'IHDR', 'PLTE', 'tRNS', 'IDAT', 'IEND', 'sRGB', 'pHYs', 'sBIT', 'bKGD', //
};

/// Whether [bytes] is a well-formed single-image PNG with no metadata: only
/// [_plainPngChunks], or an sRGB colour profile. Such a PNG already meets
/// [SourcePhoto]'s contract and can be used as is.
@visibleForTesting
bool isPlainPng(Uint8List bytes) {
  const signature = [137, 80, 78, 71, 13, 10, 26, 10];
  if (bytes.length < 8) return false;
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) return false;
  }
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  var first = true;
  while (offset + 12 <= bytes.length) {
    final length = data.getUint32(offset);
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    final end = offset + 12 + length;
    if (end > bytes.length || (first && type != 'IHDR')) return false;
    first = false;
    if (type == 'IEND') return end == bytes.length;
    if (!_plainPngChunks.contains(type) &&
        !(type == 'iCCP' && _isSrgbProfile(bytes, offset + 8, length))) {
      return false;
    }
    offset = end;
  }
  return false;
}

/// An embedded profile named as sRGB (as the iOS normalizer writes) decodes
/// the same with or without colour management.
bool _isSrgbProfile(Uint8List bytes, int start, int length) {
  final name = <int>[];
  for (var i = start; i < start + length && i < start + 80; i++) {
    if (bytes[i] == 0) break;
    name.add(bytes[i]);
  }
  return String.fromCharCodes(name).contains('sRGB');
}

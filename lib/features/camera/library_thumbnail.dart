import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../services/photo_library_service.dart';

/// The image on the camera's library button: the newest library photo, or
/// the photo just saved here. Only a small decoded image is kept.
class LibraryThumbnail extends ChangeNotifier {
  LibraryThumbnail(this.library, {required this.side});

  final PhotoLibraryService library;

  /// Length of the image's shorter side, in pixels.
  final int side;

  ui.Image? _image;
  LibraryAccess _access = LibraryAccess.unknown;
  bool _asked = false;
  int _request = 0;
  bool _disposed = false;

  ui.Image? get image => _image;

  /// The app may list library photos, so the in-app grid can be used.
  bool get canBrowse =>
      _access == LibraryAccess.granted || _access == LibraryAccess.limited;

  /// Shows the newest library photo. Asks for library access the first time
  /// only; without access the button keeps its icon or the photo saved here.
  Future<void> refresh() async {
    final request = ++_request;
    final ask = !_asked;
    _asked = true;
    try {
      final latest = await library.latestThumbnail(size: side, request: ask);
      _access = latest.access;
      final bytes = latest.bytes;
      if (bytes == null || request != _request) return;
      await show(bytes);
    } catch (e) {
      // Platforms without the channel, such as widget tests, keep the icon.
      debugPrint('camera: could not read the photo library: $e');
    }
  }

  /// Shows [bytes] (an encoded image). [portrait] decodes along the shorter
  /// side when known, so a large photo is never decoded at full size.
  Future<void> show(Uint8List bytes, {bool? portrait}) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: portrait == true ? side : null,
        targetHeight: portrait == false ? side : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) {
        frame.image.dispose();
        return;
      }
      final previous = _image;
      _image = frame.image;
      notifyListeners();
      // RawImage keeps its own handle, so the old one can go now.
      previous?.dispose();
    } catch (e) {
      debugPrint('camera: could not show the thumbnail: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _image?.dispose();
    super.dispose();
  }
}

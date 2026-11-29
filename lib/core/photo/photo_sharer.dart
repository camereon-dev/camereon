import 'photo_images.dart';

/// Hands a saved, already-redacted JPEG to other apps right after saving.
abstract interface class PhotoSharer {
  /// Opens the system share sheet (X, messages, "Save to Files", ...).
  /// Returns false when nothing could be shown.
  Future<bool> share(RedactedJpeg jpeg);

  /// Opens the saved photo in the photo viewer (Android) or the Photos app
  /// (iOS, which cannot open one specific photo). Returns false on failure.
  Future<bool> open();
}

import '../core/photo/hide_region.dart';
import '../core/photo/photo_images.dart';
import '../core/photo/photo_processor.dart';
import '../core/photo/photo_saver.dart';

/// How a save attempt ended, for the screen to report.
enum SaveOutcome { saved, processingFailed, permissionDenied, failed }

/// Burns [HideRegion]s into a photo and saves the result as a new image.
/// Only the redacted JPEG ever reaches the photo library. Never throws.
class SaveRedactedPhoto {
  const SaveRedactedPhoto(this._processor, this._saver);

  final PhotoProcessor _processor;
  final PhotoSaver _saver;

  /// The saved JPEG is returned only when [SaveOutcome.saved].
  Future<({SaveOutcome outcome, RedactedJpeg? jpeg})> call(
    SourcePhoto photo,
    List<HideRegion> regions,
  ) async {
    final RedactedJpeg jpeg;
    try {
      jpeg = await _processor.redact(photo, regions);
    } catch (_) {
      return (outcome: SaveOutcome.processingFailed, jpeg: null);
    }
    SaveResult result;
    try {
      result = await _saver.save(jpeg);
    } catch (_) {
      result = const SaveFailed(SaveFailureReason.failed);
    }
    return switch (result) {
      SaveSucceeded() => (outcome: SaveOutcome.saved, jpeg: jpeg),
      SaveFailed(reason: SaveFailureReason.permissionDenied) => (
        outcome: SaveOutcome.permissionDenied,
        jpeg: null,
      ),
      SaveFailed() => (outcome: SaveOutcome.failed, jpeg: null),
    };
  }
}

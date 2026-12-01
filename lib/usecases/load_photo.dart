import 'dart:typed_data';

import '../core/photo/photo_images.dart';
import '../core/photo/photo_processing_exception.dart';
import '../core/photo/photo_processor.dart';

/// Why a photo could not be opened.
enum LoadFailure { tooLarge, unreadable }

/// The result of [LoadPhoto]: the photo, or why it could not be opened.
sealed class LoadResult {
  const LoadResult();
}

final class PhotoLoaded extends LoadResult {
  const PhotoLoaded(this.photo);
  final SourcePhoto photo;
}

final class PhotoLoadFailed extends LoadResult {
  const PhotoLoadFailed(this.reason);
  final LoadFailure reason;
}

/// Opens a photo for editing: turned upright, without metadata (EXIF, GPS).
/// Never throws.
class LoadPhoto {
  const LoadPhoto(this._processor);

  final PhotoProcessor _processor;

  Future<LoadResult> call(Future<Uint8List> Function() read) async {
    try {
      return PhotoLoaded(await _processor.normalize(await read()));
    } on PhotoProcessingException catch (e) {
      return PhotoLoadFailed(
        e.reason == PhotoProcessingFailure.imageTooLarge
            ? LoadFailure.tooLarge
            : LoadFailure.unreadable,
      );
    } catch (_) {
      return const PhotoLoadFailed(LoadFailure.unreadable);
    }
  }
}

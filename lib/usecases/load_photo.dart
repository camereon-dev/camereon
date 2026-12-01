import 'dart:typed_data';

import '../core/photo/photo_images.dart';
import '../core/photo/photo_processing_exception.dart';
import '../core/photo/photo_processor.dart';

/// 写真を開けなかった理由。
enum LoadFailure { tooLarge, unreadable }

/// [LoadPhoto] の結果。開いた写真か、開けなかった理由。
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

/// 編集用に、向きを直してメタデータ（EXIF・GPS）を除いた写真を開く。例外は投げない。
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

import '../core/photo/stamp_image.dart';
import '../core/photo/hide_region.dart';
import '../core/photo/photo_images.dart';
import '../core/photo/photo_processor.dart';
import '../core/photo/photo_saver.dart';

/// 保存の結果。画面が利用者に伝えるのに使う。
enum SaveOutcome { saved, processingFailed, permissionDenied, failed }

/// 写真に [HideRegion] と枠に重ねる画像を焼き込み、新しい写真として保存する。
/// 写真ライブラリに届くのは隠した JPEG だけ。例外は投げない。
class SaveRedactedPhoto {
  const SaveRedactedPhoto(this._processor, this._saver);

  final PhotoProcessor _processor;
  final PhotoSaver _saver;

  /// 保存した JPEG は [SaveOutcome.saved] のときだけ返す。
  Future<({SaveOutcome outcome, RedactedJpeg? jpeg})> call(
    SourcePhoto photo,
    List<HideRegion> regions, {
    List<PlacedStamp> stamps = const [],
  }) async {
    final RedactedJpeg jpeg;
    try {
      jpeg = await _processor.redact(photo, regions, stamps: stamps);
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

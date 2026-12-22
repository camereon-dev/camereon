import 'dart:typed_data';

import 'stamp_image.dart';
import 'hide_region.dart';
import 'photo_images.dart';

/// 写真の正規化と隠す範囲の焼き込み。画面から切り離し、端末内だけで処理する。
abstract interface class PhotoProcessor {
  /// 撮影・読み込みした画像を、向きを正規化しメタデータを除いた [SourcePhoto] にする。
  ///
  /// ImagePhotoProcessor は JPEG・静止 PNG を受け取り、中間 PNG を返す。
  /// 呼び出し時点の入力をコピーし、失敗は PhotoProcessingException で通知する。
  Future<SourcePhoto> normalize(Uint8List imageBytes);

  /// [regions] をすりガラス状に加工した JPEG を、[photo] と同じ画素サイズで作る。
  ///
  /// [photo] は normalize の結果を使う。空リストも許可する。
  /// 不正な寸法・領域は失敗とし、黙って領域を省かない。
  /// JPEG 再読込後の色には非可逆圧縮による誤差がある。
  ///
  /// [stamps]（枠に重ねる画像）は、すべての範囲を塗った後にその上へ描く。
  /// 透明な部分から元の写真が見えないよう、置き換える範囲は消しゴムの後でも隠す。
  Future<RedactedJpeg> redact(
    SourcePhoto photo,
    List<HideRegion> regions, {
    List<PlacedStamp> stamps = const [],
  });
}

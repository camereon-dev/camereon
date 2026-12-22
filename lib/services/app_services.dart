import '../core/analysis/face_detection.dart';
import '../core/detection/address_detection_mode.dart';
import '../core/detection/japanese_address_detector.dart';
import '../core/detection/region_detector.dart';
import '../core/detection/text_recognizer.dart';
import '../core/photo/stamp_image.dart';
import '../core/photo/flutter_photo_processor.dart';
import '../core/photo/frosted_preview.dart';
import '../core/photo/photo_processor.dart';
import '../core/photo/photo_saver.dart';
import '../core/photo/photo_sharer.dart';
import '../core/settings/app_settings.dart';
import 'app_info_service.dart';
import 'camera_service.dart';
import 'capture_files_service.dart';
import 'device_rotation_service.dart';
import 'face_detector.dart';
import 'flutter_stamp_renderer.dart';
import 'photo_library_service.dart';
import 'photo_picker_service.dart';
import 'photo_saver.dart';
import 'photo_sharer.dart';
import 'sample_photo_service.dart';
import 'system_settings_service.dart';
import 'text_recognizer.dart';

/// 端末の機能と写真の処理をまとめて画面に渡す入れ物。
/// `main` が本物を作って `AppScope` で配り、テストは使う分だけ差し替える。
class AppServices {
  AppServices({
    CameraSessionService Function({required CameraResolution resolution})?
    camera,
    DeviceRotationService Function()? rotation,
    SamplePhotoService? sample,
    CaptureFilesService? captures,
    PhotoPickerService? picker,
    PhotoLibraryService? library,
    PhotoSaver? saver,
    PhotoSharer? sharer,
    PhotoFaceDetector? faces,
    TextRecognizer? text,
    this._textDetector,
    PhotoProcessor? processor,
    FrostedPreviewer Function()? previewer,
    StampRenderer? stamps,
    SystemSettingsService? systemSettings,
    AppInfoService? appInfo,
  }) : camera = camera ?? CameraSessionService.new,
       rotation = rotation ?? DeviceRotationService.new,
       sample = sample ?? const SamplePhotoService(),
       captures = captures ?? CaptureFilesService(),
       picker = picker ?? const PhotoPickerService(),
       library = library ?? PhotoLibraryService(),
       saver = saver ?? PlatformPhotoSaver(),
       sharer = sharer ?? PlatformPhotoSharer(),
       faces = faces ?? PlatformFaceDetector(),
       text = text ?? PlatformTextRecognizer(),
       processor = processor ?? FlutterPhotoProcessor(),
       previewer = previewer ?? FrostedPreviewer.new,
       stamps = stamps ?? const FlutterStampRenderer(),
       systemSettings = systemSettings ?? const SystemSettingsService(),
       appInfo = appInfo ?? const AppInfoService();

  /// カメラ画面ごとに新しいカメラを作る。開いたカメラはそれぞれが持つ。
  final CameraSessionService Function({required CameraResolution resolution})
  camera;

  /// カメラ画面ごとに、センサーから端末の持ち方を読むものを作る。
  final DeviceRotationService Function() rotation;
  final SamplePhotoService sample;

  /// 撮影した加工前の写真の後始末。
  final CaptureFilesService captures;

  /// 写真の一覧を読む権限がないときに使う、端末の写真選択画面。
  final PhotoPickerService picker;

  /// 写真ライブラリの一覧・読み込みと、その権限。
  final PhotoLibraryService library;
  final PhotoSaver saver;
  final PhotoSharer sharer;
  final PhotoFaceDetector faces;

  /// 住所・番号・メールアドレスを探すための、端末内で動く OCR。
  final TextRecognizer text;
  final RegionDetector Function(AddressDetectionMode mode)? _textDetector;

  /// メタデータを除いて写真をデコードし、隠す範囲を焼き込む。
  final PhotoProcessor processor;

  /// 写真ごとに新しいすりガラスのプレビューを作る。それぞれがその写真の画素を持つ。
  final FrostedPreviewer Function() previewer;

  /// 枠に重ねる絵文字や写真を画像にする。
  final StampRenderer stamps;
  final SystemSettingsService systemSettings;
  final AppInfoService appInfo;

  /// [text] を使って、1枚の写真から住所・番号・メール・登録ワードを探す。
  RegionDetector textDetector(
    AddressDetectionMode mode, {
    List<String> customWords = const [],
  }) =>
      _textDetector?.call(mode) ??
      JapaneseAddressDetector(
        recognizer: text,
        addressMode: mode,
        customWords: customWords,
      );
}

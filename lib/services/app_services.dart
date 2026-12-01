import '../core/analysis/face_detection.dart';
import '../core/detection/address_detection_mode.dart';
import '../core/detection/japanese_address_detector.dart';
import '../core/detection/region_detector.dart';
import '../core/detection/text_recognizer.dart';
import '../core/photo/flutter_photo_processor.dart';
import '../core/photo/frosted_preview.dart';
import '../core/photo/photo_processor.dart';
import '../core/photo/photo_saver.dart';
import '../core/photo/photo_sharer.dart';
import '../core/settings/app_settings.dart';
import 'app_info.dart';
import 'camera_session.dart';
import 'device_rotation.dart';
import 'face_detector.dart';
import 'photo_library.dart';
import 'photo_picker.dart';
import 'photo_saver.dart';
import 'photo_sharer.dart';
import 'sample_photo.dart';
import 'system_settings.dart';
import 'text_recognizer.dart';

/// 端末の機能と写真の処理をまとめて画面に渡す入れ物。
/// `main` が本物を作って `AppScope` で配り、テストは使う分だけ差し替える。
class AppServices {
  AppServices({
    CameraSession Function({required CameraResolution resolution})? camera,
    DeviceRotation Function()? rotation,
    SamplePhoto? sample,
    PhotoPicker? picker,
    PhotoLibrary? library,
    PhotoSaver? saver,
    PhotoSharer? sharer,
    PhotoFaceDetector? faces,
    TextRecognizer? text,
    this._textDetector,
    PhotoProcessor? processor,
    FrostedPreviewer Function()? previewer,
    SystemSettings? systemSettings,
    AppInfo? appInfo,
  }) : camera = camera ?? CameraSession.new,
       rotation = rotation ?? DeviceRotation.new,
       sample = sample ?? const SamplePhoto(),
       picker = picker ?? const PhotoPicker(),
       library = library ?? PhotoLibrary(),
       saver = saver ?? PlatformPhotoSaver(),
       sharer = sharer ?? PlatformPhotoSharer(),
       faces = faces ?? PlatformFaceDetector(),
       text = text ?? PlatformTextRecognizer(),
       processor = processor ?? FlutterPhotoProcessor(),
       previewer = previewer ?? FrostedPreviewer.new,
       systemSettings = systemSettings ?? const SystemSettings(),
       appInfo = appInfo ?? const AppInfo();

  /// カメラ画面ごとに新しいカメラを作る。開いたカメラはそれぞれが持つ。
  final CameraSession Function({required CameraResolution resolution}) camera;

  /// カメラ画面ごとに、センサーから端末の持ち方を読むものを作る。
  final DeviceRotation Function() rotation;
  final SamplePhoto sample;

  /// 写真の一覧を読む権限がないときに使う、端末の写真選択画面。
  final PhotoPicker picker;

  /// 写真ライブラリの一覧・読み込みと、その権限。
  final PhotoLibrary library;
  final PhotoSaver saver;
  final PhotoSharer sharer;
  final PhotoFaceDetector faces;

  /// 住所と電話番号を探すための、端末内で動く OCR。
  final TextRecognizer text;
  final RegionDetector Function(AddressDetectionMode mode)? _textDetector;

  /// メタデータを除いて写真をデコードし、隠す範囲を焼き込む。
  final PhotoProcessor processor;

  /// 写真ごとに新しいすりガラスのプレビューを作る。それぞれがその写真の画素を持つ。
  final FrostedPreviewer Function() previewer;
  final SystemSettings systemSettings;
  final AppInfo appInfo;

  /// [text] を使って、1枚の写真から住所と電話番号を探す。
  RegionDetector textDetector(AddressDetectionMode mode) =>
      _textDetector?.call(mode) ??
      JapaneseAddressDetector(recognizer: text, addressMode: mode);
}

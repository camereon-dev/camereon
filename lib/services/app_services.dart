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
import 'app_info.dart';
import 'face_detector.dart';
import 'photo_library.dart';
import 'photo_picker.dart';
import 'photo_saver.dart';
import 'photo_sharer.dart';
import 'system_settings.dart';
import 'text_recognizer.dart';

/// Everything the screens use to reach the platform or to process photos, in
/// one place. `main` builds the real ones and `AppScope` hands them to every
/// screen; tests replace what they exercise.
///
/// The camera itself is the exception: CameraSession (features/camera) owns
/// the camera plugin.
class AppServices {
  AppServices({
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
  }) : picker = picker ?? const PhotoPicker(),
       library = library ?? PhotoLibrary(),
       saver = saver ?? PlatformPhotoSaver(),
       sharer = sharer ?? PlatformPhotoSharer(),
       faces = faces ?? PlatformFaceDetector(),
       text = text ?? PlatformTextRecognizer(),
       processor = processor ?? FlutterPhotoProcessor(),
       previewer = previewer ?? FrostedPreviewer.new,
       systemSettings = systemSettings ?? const SystemSettings(),
       appInfo = appInfo ?? const AppInfo();

  /// The system picker, when the app may not list the library.
  final PhotoPicker picker;

  /// Listing and reading library photos, and the library permission.
  final PhotoLibrary library;
  final PhotoSaver saver;
  final PhotoSharer sharer;
  final PhotoFaceDetector faces;

  /// On-device OCR for addresses and phone numbers.
  final TextRecognizer text;
  final RegionDetector Function(AddressDetectionMode mode)? _textDetector;

  /// Decodes photos without metadata, and burns the hidden areas into them.
  final PhotoProcessor processor;

  /// A new frosted preview for each photo; it holds that photo's pixels.
  final FrostedPreviewer Function() previewer;
  final SystemSettings systemSettings;
  final AppInfo appInfo;

  /// Finds addresses and numbers in one photo with [text].
  RegionDetector textDetector(AddressDetectionMode mode) =>
      _textDetector?.call(mode) ??
      JapaneseAddressDetector(recognizer: text, addressMode: mode);
}

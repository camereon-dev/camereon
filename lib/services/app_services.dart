import '../core/analysis/face_detection.dart';
import '../core/detection/text_recognizer.dart';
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

/// Every way the app reaches the platform, in one place. The camera itself is
/// the exception: CameraSession (features/camera) owns the camera plugin. Screens receive
/// these instead of calling the platform; tests replace what they exercise.
class AppServices {
  AppServices({
    PhotoPicker? picker,
    PhotoLibrary? library,
    PhotoSaver? saver,
    PhotoSharer? sharer,
    PhotoFaceDetector? faces,
    TextRecognizer? text,
    SystemSettings? systemSettings,
    AppInfo? appInfo,
  }) : picker = picker ?? const PhotoPicker(),
       library = library ?? PhotoLibrary(),
       saver = saver ?? PlatformPhotoSaver(),
       sharer = sharer ?? PlatformPhotoSharer(),
       faces = faces ?? PlatformFaceDetector(),
       text = text ?? PlatformTextRecognizer(),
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
  final SystemSettings systemSettings;
  final AppInfo appInfo;
}

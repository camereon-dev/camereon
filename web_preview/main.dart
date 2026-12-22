import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camereon/services/sample_photo_service.dart';
import 'package:flutter/widgets.dart';

import 'sample_camera_platform.dart';
import 'screen_gallery.dart';

/// PR の画面を Web で並べて確かめる入口。アプリには含めない。
/// `flutter build web -t web_preview/main.dart` でビルドする（docs/web-preview.md）。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sample = await (await const SamplePhotoService().load()).readAsBytes();
  CameraPlatform.instance = SampleCameraPlatform(sample);
  runApp(ScreenGalleryApp(sample: sample));
}

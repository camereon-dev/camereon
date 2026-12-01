import 'package:flutter/widgets.dart';

import 'app.dart';
import 'services/app_services.dart';
import 'services/capture_files.dart';
import 'repositories/settings_repository.dart';
import 'services/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsRepository(FileSettingsStore());
  // Finish cleanup before the camera can create a new capture, and read the
  // settings first so the camera opens once, at the chosen resolution.
  await Future.wait([deleteLeftoverCaptures(), settings.load()]);
  runApp(CamereonApp(services: AppServices(), settings: settings));
}

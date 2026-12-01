import 'package:flutter/widgets.dart';

import 'app.dart';
import 'repositories/settings_repository.dart';
import 'services/app_services.dart';
import 'services/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = AppServices();
  final settings = SettingsRepository(FileSettingsStore());
  // 新しく撮る前に前回の撮影の残りを消し、選んだ解像度でカメラを1回で開くため先に設定を読む
  await Future.wait([services.captures.deleteLeftovers(), settings.load()]);
  runApp(CamereonApp(services: services, settings: settings));
}

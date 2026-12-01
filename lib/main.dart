import 'package:flutter/widgets.dart';

import 'app.dart';
import 'services/app_services.dart';
import 'services/capture_files.dart';
import 'repositories/settings_repository.dart';
import 'services/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsRepository(FileSettingsStore());
  // 新しく撮る前に、前回残った撮影の一時ファイルを消し終えておく。
  // 設定を先に読み、選んだ解像度でカメラを1回で開く。
  await Future.wait([deleteLeftoverCaptures(), settings.load()]);
  runApp(CamereonApp(services: AppServices(), settings: settings));
}

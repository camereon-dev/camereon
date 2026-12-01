import 'package:camereon/app.dart';
import 'package:camereon/features/settings/settings_store.dart';
import 'package:camereon/services/app_services.dart';
import 'package:flutter/widgets.dart';

/// [child] under the app's [AppScope]. Services default to the real ones,
/// which tests reach through mocked channels; settings start at defaults.
Widget withServices(
  Widget child, {
  AppServices? services,
  SettingsController? settings,
}) => AppScope(
  services: services ?? AppServices(),
  settings: settings ?? SettingsController(MemorySettingsStore()),
  child: child,
);

/// The whole app, as `main` builds it, with in-memory settings.
CamereonApp testApp([SettingsController? settings]) => CamereonApp(
  services: AppServices(),
  settings: settings ?? SettingsController(MemorySettingsStore()),
);

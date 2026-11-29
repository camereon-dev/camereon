import 'package:flutter/material.dart';

import 'features/camera/camera_screen.dart';
import 'features/settings/settings_store.dart';
import 'services/app_services.dart';

class CamereonApp extends StatelessWidget {
  const CamereonApp({super.key, this.settings, this.services});

  final SettingsController? settings;

  /// The platform; tests pass fakes. Defaults to the real platform.
  final AppServices? services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'camereon',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF235C43),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: Colors.black,
      ),
      // 起動したらすぐ撮影できるよう、最初の画面をカメラにする
      home: CameraScreen(settings: settings, services: services),
    );
  }
}

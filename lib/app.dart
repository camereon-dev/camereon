import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/camera/camera_screen.dart';
import 'features/settings/settings_recovery_screen.dart';
import 'repositories/settings_repository.dart';
import 'services/app_services.dart';

class CamereonApp extends StatelessWidget {
  const CamereonApp({
    super.key,
    required this.services,
    required this.settings,
    this.navigatorKey,
  });

  final AppServices services;
  final SettingsRepository settings;

  /// Web プレビューが、カメラの上に確かめたい画面を開くために使う。
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: services,
      settings: settings,
      child: MaterialApp(
        navigatorKey: navigatorKey,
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
        home: ListenableBuilder(
          listenable: settings,
          builder: (_, _) => settings.loadFailed
              ? const SettingsRecoveryScreen()
              : const CameraScreen(),
        ),
      ),
    );
  }
}

/// 端末の機能（[AppServices]）と設定（[SettingsRepository]）を下のすべての画面に配る。
/// 画面は最初に1回だけ取り出して ViewModel に渡す。テストは偽物を入れて包む。
class AppScope extends StatelessWidget {
  const AppScope({
    super.key,
    required this.services,
    required this.settings,
    required this.child,
  });

  final AppServices services;
  final SettingsRepository settings;
  final Widget child;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<AppServices>.value(value: services),
      ChangeNotifierProvider<SettingsRepository>.value(value: settings),
    ],
    child: child,
  );
}

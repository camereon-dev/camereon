import 'package:flutter/services.dart';

/// The installed build's version, including CI's build name and number.
class AppInfoService {
  const AppInfoService({
    this.channel = const MethodChannel('dev.camereon/app_info'),
  });

  final MethodChannel channel;

  /// `(name, code)`, e.g. `('0.1.0-beta.141', '141')`. Throws when unknown.
  Future<(String, String)> version() async {
    final info = await channel.invokeMapMethod<String, String>('version');
    if (info == null) throw const FormatException('Missing version');
    return (info['versionName'] ?? '', info['versionCode'] ?? '');
  }
}

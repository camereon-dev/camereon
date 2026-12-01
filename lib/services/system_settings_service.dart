import 'package:flutter/services.dart';

/// Opens this app's page in the system settings, where permissions can be
/// changed after "don't ask again".
class SystemSettingsService {
  const SystemSettingsService({
    this.channel = const MethodChannel('dev.camereon/app_settings'),
  });

  final MethodChannel channel;

  /// Returns false when the settings could not be opened.
  Future<bool> open() async {
    try {
      await channel.invokeMethod<void>('open');
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

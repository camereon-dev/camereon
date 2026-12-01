import 'package:flutter/foundation.dart';

import '../../core/detection/address_detection_mode.dart';
import '../../core/detection/place_name_dictionary.dart';
import '../../core/detection/region_detector.dart';
import '../../core/settings/app_settings.dart';
import '../../repositories/settings_repository.dart';

/// The settings screen's ViewModel. Changes apply at once and are saved in
/// the background; there is nothing to confirm.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel(this._settings) {
    _settings.addListener(notifyListeners);
  }

  final SettingsRepository _settings;

  AppSettings get current => _settings.value;

  /// The last change could not be written; it is lost when the app closes.
  bool get saveFailed => _settings.saveFailed;
  void retrySave() => _settings.retrySave();

  // Each change reads the live value: two quick taps must not undo each other.
  void setAutoHide(CandidateKind kind, bool hide) =>
      _update((s) => s.withAutoHide(kind, hide));
  void setAddressMode(AddressDetectionMode mode) =>
      _update((s) => s.copyWith(addressMode: mode));
  void setResolution(CameraResolution resolution) =>
      _update((s) => s.copyWith(resolution: resolution));
  void setShowGrid(bool show) => _update((s) => s.copyWith(showGrid: show));

  /// Adds the address dictionary's source and terms to the license page.
  void prepareLicenses() => PlaceNameDictionary.registerLicense();

  void _update(AppSettings Function(AppSettings) change) =>
      _settings.update(change(_settings.value));

  @override
  void dispose() {
    _settings.removeListener(notifyListeners);
    super.dispose();
  }
}

import 'package:flutter/foundation.dart';

import '../../core/detection/address_detection_mode.dart';
import '../../core/detection/place_name_dictionary.dart';
import '../../core/detection/region_detector.dart';
import '../../core/settings/app_settings.dart';
import '../../repositories/settings_repository.dart';

/// 設定画面の ViewModel。変更はすぐ反映して裏で保存するので、確定の操作はない。
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel(this._settings) {
    _settings.addListener(notifyListeners);
  }

  final SettingsRepository _settings;

  AppSettings get current => _settings.value;

  bool get loadFailed => _settings.loadFailed;
  bool get recovering => _settings.recovering;
  Future<void> retryLoad() => _settings.load();
  Future<void> acceptRecoveredSettings() => _settings.acceptRecoveredSettings();

  /// 今回の変更を保存できず、アプリを閉じると失われる。
  bool get saveFailed => _settings.saveFailed;
  void retrySave() => _settings.retrySave();

  // 素早く2回押しても打ち消し合わないよう、毎回いまの値から変える
  void setAutoHide(CandidateKind kind, bool hide) =>
      _update((s) => s.withAutoHide(kind, hide));
  void setAddressMode(AddressDetectionMode mode) =>
      _update((s) => s.copyWith(addressMode: mode));
  void setResolution(CameraResolution resolution) =>
      _update((s) => s.copyWith(resolution: resolution));
  void setShowGrid(bool show) => _update((s) => s.copyWith(showGrid: show));
  AddWordResult addCustomWord(String word) {
    final result = current.validateCustomWord(word);
    if (result == AddWordResult.added) {
      setCustomWords([...current.customWords, word]);
    }
    return result;
  }

  void removeCustomWord(String word) => setCustomWords(
    current.customWords.where((item) => item != word).toList(),
  );

  void setCustomWords(List<String> words) =>
      _update((s) => s.withCustomWords(words));

  /// 住所の辞書の出典と利用条件を、ライセンスのページに載せる。
  void prepareLicenses() => PlaceNameDictionary.registerLicense();

  void _update(AppSettings Function(AppSettings) change) =>
      _settings.update(change(_settings.value));

  @override
  void dispose() {
    _settings.removeListener(notifyListeners);
    super.dispose();
  }
}

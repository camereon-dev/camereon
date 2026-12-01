import 'package:flutter/foundation.dart';

import '../core/settings/app_settings.dart';
import '../services/settings_store.dart';

/// The current settings. Changes apply at once; writes follow in order.
class SettingsRepository extends ValueNotifier<AppSettings> {
  SettingsRepository(this._store, [super.value = const AppSettings()]);

  final SettingsStore _store;
  Future<void> _saving = Future.value();
  bool _saveFailed = false;
  bool _disposed = false;
  int _saveVersion = 0;

  bool get saveFailed => _saveFailed;

  /// Completes when every change so far has been written (or failed).
  Future<void> get saved => _saving;

  Future<void> load() async {
    try {
      value = await _store.load();
    } catch (e) {
      debugPrint('settings: using defaults, could not load: $e');
    }
  }

  void update(AppSettings next) {
    if (next == value) return;
    _saveFailed = false;
    _save(next);
    value = next;
  }

  void retrySave() {
    if (!_saveFailed) return;
    _saveFailed = false;
    _save(value);
    notifyListeners();
  }

  void _save(AppSettings next) {
    final version = ++_saveVersion;
    _saving = _saving.then((_) async {
      var failed = false;
      try {
        await _store.save(next);
      } catch (e) {
        failed = true;
        debugPrint('settings: could not save: $e');
      }
      if (!_disposed && version == _saveVersion && failed != _saveFailed) {
        _saveFailed = failed;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

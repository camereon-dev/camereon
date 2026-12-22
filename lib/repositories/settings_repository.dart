import 'package:flutter/foundation.dart';

import '../core/settings/app_settings.dart';
import '../services/settings_store.dart';

/// 今の設定。変更はすぐ反映し、ファイルへの書き込みは後から順に行う。
class SettingsRepository extends ValueNotifier<AppSettings> {
  SettingsRepository(this._store, [super.value = const AppSettings()]);

  final SettingsStore _store;
  Future<void> _saving = Future.value();
  bool _saveFailed = false;
  bool _disposed = false;
  int _saveVersion = 0;

  bool _loadFailed = false;
  bool _recovering = false;
  bool get loadFailed => _loadFailed;
  bool get recovering => _recovering;
  bool get saveFailed => _saveFailed;

  /// ここまでの変更をすべて書き終えたら（失敗しても）完了する。
  Future<void> get saved => _saving;

  Future<void> load() async {
    if (_recovering) return;
    _recovering = true;
    notifyListeners();
    try {
      final result = await _store.load();
      if (_disposed) return;
      _saveFailed = false;
      _loadFailed = result.incomplete;
      value = result.settings;
    } catch (e) {
      _loadFailed = true;
      debugPrint('settings: load ${e.runtimeType}');
    } finally {
      _recovering = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// 復元できた設定での上書きを利用者が選んだときだけ呼ぶ。
  Future<void> acceptRecoveredSettings() async {
    if (!_loadFailed || _recovering) return;
    _recovering = true;
    _saveFailed = false;
    notifyListeners();
    try {
      await _store.save(value);
      _loadFailed = false;
    } catch (e) {
      _saveFailed = true;
      debugPrint('settings: save ${e.runtimeType}');
    } finally {
      _recovering = false;
      if (!_disposed) notifyListeners();
    }
  }

  void update(AppSettings next) {
    if (_loadFailed || _recovering || next == value) return;
    _saveFailed = false;
    _save(next);
    value = next;
  }

  void retrySave() {
    if (_loadFailed || _recovering || !_saveFailed) return;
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
        debugPrint('settings: save ${e.runtimeType}');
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

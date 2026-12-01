import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/settings/app_settings.dart';

abstract interface class SettingsStore {
  /// 例外は投げない。ファイルがない・読めないときは既定値を返す。
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

/// アプリのサポート用ディレクトリの小さな JSON ファイルに保存する。
class FileSettingsStore implements SettingsStore {
  FileSettingsStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static const fileName = 'settings.json';
  final Future<Directory> Function() _directory;

  Future<File> _file() async => File('${(await _directory()).path}/$fileName');

  @override
  Future<AppSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const AppSettings();
      return AppSettings.fromJson(jsonDecode(await file.readAsString()));
    } catch (e) {
      debugPrint('settings: using defaults, could not read: $e');
      return const AppSettings();
    }
  }

  @override
  Future<void> save(AppSettings settings) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // 書き込み中に落ちても壊れたファイルが残らないよう、別名で書いてから置き換える
    final pending = File('${file.path}.tmp');
    await pending.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await pending.rename(file.path);
  }
}

/// 今回の起動の間だけ設定を持つ。テスト用と、ファイルを使えないとき用。
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([this.saved]);
  AppSettings? saved;
  int saves = 0;

  @override
  Future<AppSettings> load() async => saved ?? const AppSettings();

  @override
  Future<void> save(AppSettings settings) async {
    saves++;
    saved = settings;
  }
}

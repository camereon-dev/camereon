import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/settings/app_settings.dart';

abstract interface class SettingsStore {
  /// 復元できた設定と、登録語をすべて読み込めたかを返す。
  Future<SettingsLoadResult> load();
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
  Future<SettingsLoadResult> load() async {
    try {
      final file = await _file();
      String contents;
      try {
        contents = await file.readAsString();
      } on PathNotFoundException {
        return (settings: const AppSettings(), incomplete: false);
      }
      return AppSettings.decode(jsonDecode(contents));
    } catch (e) {
      debugPrint('settings: load ${e.runtimeType}');
      return (settings: const AppSettings(), incomplete: true);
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
  Future<SettingsLoadResult> load() async =>
      (settings: saved ?? const AppSettings(), incomplete: false);

  @override
  Future<void> save(AppSettings settings) async {
    saves++;
    saved = settings;
  }
}

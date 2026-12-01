import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/settings/app_settings.dart';

abstract interface class SettingsStore {
  /// Never throws: a missing or unreadable store yields the defaults.
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

/// A small JSON file in the application support directory.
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
    // Write aside and swap, so a crash mid-write never leaves a torn file.
    final pending = File('${file.path}.tmp');
    await pending.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await pending.rename(file.path);
  }
}

/// Keeps settings for this run only; used by tests and as a fallback.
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

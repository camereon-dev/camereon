import 'dart:convert';
import 'dart:io';

import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:camereon/repositories/settings_repository.dart';
import 'package:camereon/services/settings_store.dart';
import 'package:camereon/features/settings/settings_view_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late FileSettingsStore store;
  File file() => File('${dir.path}/${FileSettingsStore.fileName}');

  setUp(() {
    dir = Directory.systemTemp.createTempSync('camereon-settings');
    store = FileSettingsStore(directory: () async => dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('defaults keep the current behavior', () {
    const settings = AppSettings();
    expect(settings.autoHideKinds, {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.email,
      CandidateKind.face,
    });
    expect(settings.resolution, CameraResolution.fullHd);
    expect(settings.showGrid, isFalse);
  });

  test('legacy address switch migrates to its corresponding mode', () {
    for (final hide in [true, false]) {
      final settings = AppSettings.fromJson({
        'autoHide': {'address': hide},
      });
      expect(
        settings.addressMode,
        hide ? AddressDetectionMode.placeNames : AddressDetectionMode.off,
      );
    }
  });

  test('以前の設定を保ち、メールアドレスはオンで始まる', () async {
    file().writeAsStringSync(
      jsonEncode({
        'version': 2,
        'addressMode': 'addressOnly',
        'autoHide': {'phone': false, 'face': false},
        'grid': true,
        'resolution': 'uhd',
      }),
    );
    final settings = (await store.load()).settings;
    expect(settings.autoHideKinds, {
      CandidateKind.address,
      CandidateKind.email,
    });
    expect(settings.addressMode, AddressDetectionMode.addressOnly);
    expect(settings.showGrid, isTrue);
    expect(settings.resolution, CameraResolution.uhd);
  });

  test('a missing file reads as the defaults', () async {
    expect(await store.load(), (
      settings: const AppSettings(),
      incomplete: false,
    ));
  });

  test('saved settings read back the same', () async {
    final settings = const AppSettings()
        .withAutoHide(CandidateKind.face, false)
        .withAutoHide(CandidateKind.email, false)
        .copyWith(
          addressMode: AddressDetectionMode.addressOnly,
          resolution: CameraResolution.uhd,
          showGrid: true,
        );
    await store.save(settings);
    expect(await store.load(), (settings: settings, incomplete: false));
    expect((await store.load()).settings, isNot(const AppSettings()));
    expect(
      File('${file().path}.tmp').existsSync(),
      isFalse,
      reason: 'the write is swapped into place',
    );

    await store.save(settings.withAutoHide(CandidateKind.face, true));
    expect(
      (await store.load()).settings.autoHideKinds,
      contains(CandidateKind.face),
    );
  });

  test('カスタムワードを保存し、空欄・重複・不正な値を除く', () async {
    final settings = const AppSettings().withCustomWords([
      '  社外秘  ',
      '社外秘',
      '',
      '連絡先',
    ]);
    expect(settings.customWords, ['社外秘', '連絡先']);
    await store.save(settings);
    expect((await store.load()).settings.customWords, ['社外秘', '連絡先']);

    final decoded = AppSettings.fromJson({
      'customWords': ['hello', null, 'HELLO', 42],
    });
    expect(decoded.customWords, ['hello']);
    expect(
      settings.withAutoHide(CandidateKind.face, false).customWords,
      settings.customWords,
    );
  });

  test('読み込み失敗を通知し、登録語や例外本文をログに残さず再試行できる', () async {
    const broken = '{"customWords":["架空の秘密語",}';
    file().writeAsStringSync(broken);
    final messages = <String?>[];
    final oldPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => messages.add(message);
    addTearDown(() => debugPrint = oldPrint);
    final repo = SettingsRepository(store);
    final vm = SettingsViewModel(repo);
    addTearDown(repo.dispose);
    addTearDown(vm.dispose);
    await repo.load();
    expect(vm.loadFailed, isTrue);
    expect(messages.join(), contains('FormatException'));
    expect(messages.join(), isNot(contains('架空の秘密語')));
    vm.setShowGrid(true);
    await repo.saved;
    expect(file().readAsStringSync(), broken);
    await store.save(const AppSettings(customWords: ['復旧']));
    await vm.retryLoad();
    expect(vm.loadFailed, isFalse);
    expect(vm.current.customWords, ['復旧']);
  });

  test('一部の登録語が壊れていれば利用者の確認後にだけ残った内容を保存する', () async {
    final repo = SettingsRepository(store);
    addTearDown(repo.dispose);
    for (final json in [
      {'version': 3},
      {'customWords': '語'},
      {
        'customWords': ['語', '長' * 101],
      },
      {
        'customWords': ['語', null],
      },
    ]) {
      file().writeAsStringSync(jsonEncode(json));
      await repo.load();
      expect(repo.loadFailed, isTrue);
    }
    expect(repo.value.customWords, ['語']);
    await repo.acceptRecoveredSettings();
    expect(repo.loadFailed, isFalse);
    expect(await store.load(), (settings: repo.value, incomplete: false));
  });

  test('saving creates a missing directory', () async {
    final nested = Directory('${dir.path}/not/yet');
    final store = FileSettingsStore(directory: () async => nested);
    await store.save(const AppSettings(showGrid: true));
    expect((await store.load()).settings.showGrid, isTrue);
  });

  for (final (name, bytes) in [
    ('broken JSON', utf8.encode('{"grid": tr')),
    ('empty', <int>[]),
    ('not an object', utf8.encode('[1, 2]')),
    ('not UTF-8', [0xff, 0xfe, 0x00, 0x80]),
  ]) {
    test('a corrupt file ($name) reads as the defaults', () async {
      file().writeAsBytesSync(bytes);
      expect(await store.load(), (
        settings: const AppSettings(),
        incomplete: true,
      ));
    });
  }

  test('malformed fields fall back one by one', () async {
    file().writeAsStringSync(
      jsonEncode({
        'autoHide': {'address': 'no', 'face': false, 'phone': false},
        'resolution': 'gigapixel',
        'grid': true,
      }),
    );
    final settings = (await store.load()).settings;
    expect(settings.autoHideKinds, {
      CandidateKind.address,
      CandidateKind.email,
    });
    expect(settings.resolution, CameraResolution.fullHd);
    expect(settings.showGrid, isTrue);
  });

  test('a kind missing from the file stays hidden automatically', () async {
    file().writeAsStringSync(jsonEncode({'autoHide': <String, bool>{}}));
    expect(
      (await store.load()).settings.autoHideKinds,
      const AppSettings().autoHideKinds,
    );
  });

  test('an unavailable directory reads as the defaults', () async {
    final store = FileSettingsStore(
      directory: () async => throw const FileSystemException('unavailable'),
    );
    expect(await store.load(), (
      settings: const AppSettings(),
      incomplete: true,
    ));
  });

  test(
    'the controller applies changes at once and saves them in order',
    () async {
      final memory = MemorySettingsStore();
      final controller = SettingsRepository(memory);
      addTearDown(controller.dispose);
      var notified = 0;
      controller.addListener(() => notified++);

      controller.update(controller.value.copyWith(showGrid: true));
      controller.update(controller.value.copyWith(showGrid: true));
      controller.update(
        controller.value.withAutoHide(CandidateKind.address, false),
      );
      expect(controller.value.showGrid, isTrue);
      expect(controller.value.autoHideKinds, {
        CandidateKind.phone,
        CandidateKind.email,
        CandidateKind.face,
      });
      expect(notified, 2);

      await controller.saved;
      expect(memory.saves, 2);
      expect(memory.saved, controller.value);

      final reloaded = SettingsRepository(memory);
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.value, controller.value);
    },
  );

  test('a failed save keeps the change for this run', () async {
    final controller = SettingsRepository(
      FileSettingsStore(
        directory: () async => throw const FileSystemException('read-only'),
      ),
    );
    addTearDown(controller.dispose);
    controller.update(const AppSettings(showGrid: true));
    await controller.saved;
    expect(controller.value.showGrid, isTrue);
  });
}

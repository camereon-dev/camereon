import 'dart:io';

import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:camereon/features/camera/camera_screen.dart';
import 'package:camereon/features/settings/settings_screen.dart';
import 'package:camereon/repositories/settings_repository.dart';
import 'package:camereon/services/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_scope.dart';

class _FailingStore extends MemorySettingsStore {
  _FailingStore(super.saved);
  bool fail = true;

  @override
  Future<void> save(AppSettings settings) async {
    if (fail) throw const FileSystemException('write failed');
    await super.save(settings);
  }
}

class _UnreadableStore extends MemorySettingsStore {
  int reads = 0;
  @override
  Future<SettingsLoadResult> load() async {
    reads++;
    return (
      settings: const AppSettings(customWords: ['復元済み']),
      incomplete: true,
    );
  }
}

void main() {
  late MemorySettingsStore store;
  late SettingsRepository settings;

  Future<void> open(WidgetTester tester, [AppSettings? initial]) async {
    store = MemorySettingsStore(initial);
    settings = SettingsRepository(store);
    addTearDown(settings.dispose);
    await settings.load();
    await tester.pumpWidget(
      withServices(
        const MaterialApp(home: SettingsScreen()),
        settings: settings,
      ),
    );
  }

  bool switchOn(WidgetTester tester, String key) =>
      tester.widget<SwitchListTile>(find.byKey(ValueKey(key))).value;

  testWidgets('復元に失敗した起動ではカメラを開かず、読み直しを選べる', (tester) async {
    final store = _UnreadableStore();
    final repo = SettingsRepository(store);
    addTearDown(repo.dispose);
    await repo.load();
    await tester.pumpWidget(testApp(repo));
    expect(find.byType(CameraScreen), findsNothing);
    expect(find.textContaining('自動で隠せません'), findsOneWidget);
    expect(find.text('復元済み'), findsOneWidget);
    await tester.tap(find.text('もう一度読み込む'));
    await tester.pumpAndSettle();
    expect(store.reads, 2);
    expect(store.saves, 0);
    expect(find.byType(CameraScreen), findsNothing);
  });

  testWidgets('shows a switch for each kind that can be hidden automatically', (
    tester,
  ) async {
    await open(tester);
    for (final kind in autoHideChoices) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('auto-hide-${kind.name}')),
          matching: find.text(kind.label),
        ),
        findsOneWidget,
      );
      expect(switchOn(tester, 'auto-hide-${kind.name}'), isTrue);
    }
    expect(find.text('住所'), findsOneWidget);
    expect(find.text('顔'), findsOneWidget);
    expect(
      tester
          .widget<RadioGroup<CameraResolution>>(
            find.byType(RadioGroup<CameraResolution>),
          )
          .groupValue,
      CameraResolution.fullHd,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('camera-grid-setting')).hitTestable(),
      100,
    );
    expect(switchOn(tester, 'camera-grid-setting'), isFalse);
  });

  testWidgets('auto-hide switches turn each kind off and on', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('auto-hide-face')));
    await tester.pump();
    expect(settings.value.autoHideKinds, {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.email,
    });
    expect(switchOn(tester, 'auto-hide-face'), isFalse);
    expect(find.text('地名があれば隠す'), findsOneWidget);

    await tester.tap(find.text('住所'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('住所だけ隠す'));
    await tester.pump();
    await settings.saved;
    expect(store.saved?.addressMode, AddressDetectionMode.addressOnly);
    await tester.tap(find.text('住所を探さない'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(settings.value.autoHideKinds, {
      CandidateKind.phone,
      CandidateKind.email,
    });

    await tester.tap(find.byKey(const ValueKey('auto-hide-face')));
    await tester.pump();
    expect(settings.value.autoHideKinds, {
      CandidateKind.phone,
      CandidateKind.email,
      CandidateKind.face,
    });
    await settings.saved;
    expect(store.saves, 4);
    expect(store.saved, settings.value);
  });

  testWidgets('a failed save can be retried from settings', (tester) async {
    final initial = const AppSettings().withAutoHide(CandidateKind.face, false);
    final store = _FailingStore(initial);
    final settings = SettingsRepository(store);
    addTearDown(settings.dispose);
    await settings.load();
    await tester.pumpWidget(
      withServices(
        const MaterialApp(home: SettingsScreen()),
        settings: settings,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('auto-hide-face')));
    await tester.pumpAndSettle();
    expect(switchOn(tester, 'auto-hide-face'), isTrue);
    expect(store.saved, initial);
    expect(find.textContaining('設定を保存できませんでした'), findsOneWidget);

    await tester.tap(find.text('再試行'));
    await tester.pumpAndSettle();
    expect(find.textContaining('設定を保存できませんでした'), findsOneWidget);

    store.fail = false;
    await tester.tap(find.text('再試行'));
    await tester.pumpAndSettle();
    expect(find.textContaining('設定を保存できませんでした'), findsNothing);
    expect(
      (await store.load()).settings.autoHideKinds,
      contains(CandidateKind.face),
    );
  });

  testWidgets('camera settings change resolution and grid', (tester) async {
    await open(tester);
    final uhd = find.byKey(const ValueKey('resolution-uhd'));
    await tester.scrollUntilVisible(uhd.hitTestable(), 100);
    await tester.tap(uhd);
    await tester.pump();
    expect(settings.value.resolution, CameraResolution.uhd);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('camera-grid-setting')).hitTestable(),
      100,
    );
    await tester.tap(find.byKey(const ValueKey('camera-grid-setting')));
    await tester.pump();
    expect(settings.value.showGrid, isTrue);
    await settings.saved;
    expect(store.saved, settings.value);
    expect(switchOn(tester, 'camera-grid-setting'), isTrue);
  });

  testWidgets('小さい画面で文字を拡大しても登録エラーを読める', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, const AppSettings(customWords: ['ABC']));
    final setting = find.byKey(const ValueKey('custom-words-setting'));
    await tester.scrollUntilVisible(setting, 120);
    await tester.tap(setting);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ａｂｃ');
    await tester.tap(find.byKey(const ValueKey('add-custom-word')));
    await tester.pump();
    expect(find.text('この言葉は登録済みです'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adds and removes a custom word', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('custom-words-setting')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('custom-word-input')),
      '社外秘',
    );
    await tester.tap(find.byKey(const ValueKey('add-custom-word')));
    await tester.pump();
    expect(settings.value.customWords, ['社外秘']);
    await settings.saved;
    expect(store.saved?.customWords, ['社外秘']);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('custom-word-社外秘')),
        matching: find.byTooltip('削除'),
      ),
    );
    await tester.pump();
    expect(settings.value.customWords, isEmpty);
  });

  testWidgets('opens with the saved settings', (tester) async {
    await open(
      tester,
      const AppSettings(
        resolution: CameraResolution.hd,
        showGrid: true,
      ).withAutoHide(CandidateKind.address, false),
    );
    await tester.pump();
    expect(find.text('住所を探さない'), findsOneWidget);
    expect(switchOn(tester, 'auto-hide-face'), isTrue);
    expect(
      tester
          .widget<RadioGroup<CameraResolution>>(
            find.byType(RadioGroup<CameraResolution>),
          )
          .groupValue,
      CameraResolution.hd,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('camera-grid-setting')).hitTestable(),
      100,
    );
    expect(switchOn(tester, 'camera-grid-setting'), isTrue);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

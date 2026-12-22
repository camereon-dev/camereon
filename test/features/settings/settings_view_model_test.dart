import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:camereon/features/settings/settings_view_model.dart';
import 'package:camereon/repositories/settings_repository.dart';
import 'package:camereon/services/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingStore implements SettingsStore {
  bool fail = true;
  AppSettings? saved;

  @override
  Future<SettingsLoadResult> load() async =>
      (settings: const AppSettings(), incomplete: false);

  @override
  Future<void> save(AppSettings settings) async {
    if (fail) throw StateError('disk full');
    saved = settings;
  }
}

void main() {
  test('空欄・正規化後の重複・文字数・件数の境界を判定する', () {
    final vm = SettingsViewModel(SettingsRepository(MemorySettingsStore()));
    addTearDown(vm.dispose);
    expect(vm.addCustomWord('　 '), AddWordResult.empty);
    expect(vm.addCustomWord(' Ａ ＢＣ '), AddWordResult.added);
    expect(vm.addCustomWord('abc'), AddWordResult.duplicate);
    vm.removeCustomWord('Ａ ＢＣ');
    expect(vm.current.customWords, isEmpty);
    expect(vm.addCustomWord('語' * 101), AddWordResult.tooLong);
    expect(vm.addCustomWord('語' * 100), AddWordResult.added);
    for (var i = 1; i < 100; i++) {
      expect(vm.addCustomWord('語$i'), AddWordResult.added);
    }
    expect(vm.addCustomWord('追加'), AddWordResult.full);
  });

  test('each change applies at once and is saved', () async {
    final store = MemorySettingsStore();
    final viewModel = SettingsViewModel(SettingsRepository(store));
    addTearDown(viewModel.dispose);
    var changes = 0;
    viewModel.addListener(() => changes++);

    viewModel
      ..setAutoHide(CandidateKind.face, false)
      ..setAddressMode(AddressDetectionMode.addressOnly)
      ..setResolution(CameraResolution.uhd)
      ..setShowGrid(true);
    expect(changes, 4);
    final current = viewModel.current;
    expect(current.autoHideKinds, {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.email,
    });
    expect(current.addressMode, AddressDetectionMode.addressOnly);
    expect(current.resolution, CameraResolution.uhd);
    expect(current.showGrid, isTrue);
    await pumpEventQueue();
    expect(store.saved, current);
  });

  test('a failed save is reported and can be retried', () async {
    final store = _FailingStore();
    final viewModel = SettingsViewModel(SettingsRepository(store));
    addTearDown(viewModel.dispose);
    viewModel.setShowGrid(true);
    await pumpEventQueue();
    expect(viewModel.saveFailed, isTrue);
    store.fail = false;
    viewModel.retrySave();
    await pumpEventQueue();
    expect(viewModel.saveFailed, isFalse);
    expect(store.saved?.showGrid, isTrue);
  });

  test('カスタムワードを即時反映して保存する', () async {
    final store = MemorySettingsStore();
    final viewModel = SettingsViewModel(SettingsRepository(store));
    addTearDown(viewModel.dispose);

    viewModel.setCustomWords(['社外秘']);
    expect(viewModel.current.customWords, ['社外秘']);
    await pumpEventQueue();
    expect(store.saved?.customWords, ['社外秘']);
  });
}

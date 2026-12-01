import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:camereon/features/camera/camera_view_model.dart';
import 'package:camereon/repositories/settings_repository.dart';
import 'package:camereon/services/app_services.dart';
import 'package:camereon/services/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_camera.dart';
import '../../support/fake_services.dart';

/// The camera stops responding when a picture is taken.
class _HungCamera extends FakeCameraPlatform {
  @override
  Future<XFile> takePicture(int cameraId) async =>
      throw TimeoutException('the camera did not respond');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeCameraPlatform camera;
  late FakePicker picker;
  late FakeSample sample;
  late SettingsRepository settings;
  late FakeCaptures captures;

  void useCamera(FakeCameraPlatform fake) {
    camera = fake;
    CameraPlatform.instance = fake;
  }

  setUp(() {
    useCamera(FakeCameraPlatform());
    picker = FakePicker();
    sample = FakeSample();
    settings = SettingsRepository(MemorySettingsStore());
    captures = FakeCaptures();
  });

  Future<CameraViewModel> opened() async {
    final viewModel = CameraViewModel.of(
      AppServices(
        library: FakeLibrary(),
        picker: picker,
        sample: sample,
        captures: captures,
      ),
      settings,
      thumbnailSide: 48,
    );
    addTearDown(viewModel.dispose);
    viewModel.openCamera();
    await pumpEventQueue();
    expect(viewModel.preview, isNotNull);
    return viewModel;
  }

  test('the camera is closed while editing and opens again after', () async {
    final viewModel = await opened();
    final edited = <XFile>[];
    final ok = await viewModel.takePicture((photo, {placeholder}) async {
      edited.add(photo);
      expect(viewModel.preview, isNull);
      expect(viewModel.busy, isTrue);
      return true;
    });
    await pumpEventQueue();
    expect(ok, isTrue);
    expect(edited, hasLength(1));
    expect(viewModel.preview, isNotNull);
    expect(viewModel.busy, isFalse);
    expect(camera.opened, ['back', 'back']);
  });

  test('a capture the editor never opened is deleted', () async {
    final viewModel = await opened();
    await viewModel.takePicture((_, {placeholder}) async => true);
    await pumpEventQueue();
    expect(captures.deleted, isEmpty, reason: 'the editor deletes it');
    await viewModel.takePicture((_, {placeholder}) async => false);
    await pumpEventQueue();
    expect(camera.pictures, 2);
    expect(captures.deleted.single.path, '/nonexistent/camereon-test.jpg');
  });

  test('only one way of getting a photo runs at a time', () async {
    final viewModel = await opened();
    final editing = Completer<void>();
    final first = viewModel.takePicture(
      (_, {placeholder}) => editing.future.then((_) => true),
    );
    await pumpEventQueue();
    var others = 0;
    picker.result = Uint8List.fromList([1]);
    await viewModel.openSample((_, {placeholder}) async => ++others > 0);
    await viewModel.pickElsewhere((_, {placeholder}) async => ++others > 0);
    await viewModel.editLibraryPhoto('photo-0', (_, {placeholder}) async {
      others++;
      return true;
    });
    expect(others, 0);
    expect(camera.pictures, 1);
    editing.complete();
    await first;
  });

  test('returning to the app while editing keeps the camera closed', () async {
    final viewModel = await opened();
    final editing = Completer<void>();
    final run = viewModel.takePicture(
      (_, {placeholder}) => editing.future.then((_) => true),
    );
    await pumpEventQueue();
    viewModel.lifecycleChanged(AppLifecycleState.paused);
    viewModel.lifecycleChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(viewModel.preview, isNull);
    editing.complete();
    await run;
    await pumpEventQueue();
    expect(viewModel.preview, isNotNull);
  });

  test('hiding the app releases the camera; returning opens it', () async {
    final viewModel = await opened();
    viewModel.lifecycleChanged(AppLifecycleState.inactive);
    expect(viewModel.preview, isNotNull, reason: 'a permission prompt');
    viewModel.lifecycleChanged(AppLifecycleState.hidden);
    viewModel.lifecycleChanged(AppLifecycleState.paused);
    expect(viewModel.preview, isNull);
    viewModel.lifecycleChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(viewModel.preview, isNotNull);
  });

  test('a camera that stops responding fails and opens again', () async {
    useCamera(_HungCamera());
    final viewModel = await opened();
    var edited = false;
    final ok = await viewModel.takePicture(
      (_, {placeholder}) async => edited = true,
    );
    await pumpEventQueue();
    expect(ok, isFalse);
    expect(edited, isFalse);
    expect(camera.opened, ['back', 'back']);
    expect(viewModel.busy, isFalse);
  });

  test('the system picker: cancelling is not a failure; an error is', () async {
    final viewModel = await opened();
    var edited = 0;
    Future<bool> edit(XFile _, {Uint8List? placeholder}) async => ++edited > 0;
    expect(await viewModel.pickElsewhere(edit), isTrue);
    expect(edited, 0);
    picker.fail = true;
    expect(await viewModel.pickElsewhere(edit), isFalse);
    picker
      ..fail = false
      ..result = Uint8List.fromList([1]);
    expect(await viewModel.pickElsewhere(edit), isTrue);
    expect(edited, 1);
  });

  test('the sample opens in the editor; a missing sample fails', () async {
    final viewModel = await opened();
    var edited = 0;
    Future<bool> edit(XFile _, {Uint8List? placeholder}) async => ++edited > 0;
    expect(await viewModel.openSample(edit), isTrue);
    sample.fail = true;
    expect(await viewModel.openSample(edit), isFalse);
    expect(edited, 1);
  });

  test('a photo from the library grid keeps its placeholder', () async {
    final viewModel = await opened();
    final placeholder = Uint8List.fromList([9]);
    Uint8List? shown;
    XFile? photo;
    await viewModel.editLibraryPhoto('photo-0', (file, {placeholder}) async {
      photo = file;
      shown = placeholder;
      return true;
    }, placeholder: placeholder);
    expect(shown, placeholder);
    expect(await photo!.readAsBytes(), [1, 2, 3]);
  });

  test('a new resolution reopens an open camera, not a closed one', () async {
    final viewModel = await opened();
    settings.update(settings.value.copyWith(resolution: CameraResolution.uhd));
    await pumpEventQueue();
    expect(camera.presets.last, ResolutionPreset.ultraHigh);
    final opens = camera.presets.length;

    viewModel.lifecycleChanged(AppLifecycleState.paused);
    settings.update(settings.value.copyWith(resolution: CameraResolution.hd));
    await pumpEventQueue();
    expect(camera.presets, hasLength(opens));
    viewModel.lifecycleChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(camera.presets.last, ResolutionPreset.high);
  });

  test('showing the grid only redraws', () async {
    final viewModel = await opened();
    var changes = 0;
    viewModel.addListener(() => changes++);
    settings.update(settings.value.copyWith(showGrid: true));
    expect(changes, 1);
    expect(viewModel.settings.showGrid, isTrue);
    expect(camera.opened, ['back']);
  });
}

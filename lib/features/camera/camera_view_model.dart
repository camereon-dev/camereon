import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../../core/photo/photo_images.dart';
import '../../core/settings/app_settings.dart';
import '../../repositories/settings_repository.dart';
import '../../services/app_services.dart';
import '../../services/camera_session.dart';
import '../../services/device_rotation.dart';
import '../../services/photo_library.dart';
import '../../services/photo_picker.dart';
import '../../services/sample_photo.dart';
import '../../services/system_settings.dart';
import 'library_thumbnail.dart';

export '../../services/camera_session.dart' show CameraIssue;

/// Opens the editor for [photo] and completes when the editor closes. The
/// screen supplies it, since only the screen can navigate.
typedef EditPhoto = Future<void> Function(
  XFile photo, {
  Uint8List? placeholder,
});

/// The camera screen's ViewModel: the live camera, the library button and
/// every way of getting a photo (shutter, library, system picker, sample).
///
/// Only one way runs at a time ([busy]). While the editor is open the camera
/// is closed, and it opens again when the editor closes. No widgets and no
/// BuildContext: the screen passes [EditPhoto] to open the editor, and shows
/// a message when a method returns false.
class CameraViewModel extends ChangeNotifier {
  CameraViewModel({
    required this._camera,
    required this._thumbnail,
    required this.rotation,
    required this._library,
    required this._picker,
    required this._sample,
    required this._systemSettings,
    required this._settings,
  }) {
    _camera.addListener(notifyListeners);
    _thumbnail.addListener(notifyListeners);
    _settings.addListener(_settingsChanged);
  }

  /// Builds the ViewModel from the app's services and settings.
  /// [thumbnailSide] is the library button's image size in pixels.
  factory CameraViewModel.of(
    AppServices services,
    SettingsRepository settings, {
    required int thumbnailSide,
  }) => CameraViewModel(
    camera: services.camera(resolution: settings.value.resolution),
    thumbnail: LibraryThumbnail(services.library, side: thumbnailSide),
    rotation: services.rotation(),
    library: services.library,
    picker: services.picker,
    sample: services.sample,
    systemSettings: services.systemSettings,
    settings: settings,
  );

  final CameraSession _camera;
  final LibraryThumbnail _thumbnail;

  /// How the phone is held; icons turn with it.
  final DeviceRotation rotation;
  final PhotoLibrary _library;
  final PhotoPicker _picker;
  final SamplePhoto _sample;
  final SystemSettings _systemSettings;
  final SettingsRepository _settings;

  bool _busy = false;
  bool _editing = false;
  bool _resumed = true;
  bool _disposed = false;

  // --- State ---------------------------------------------------------------

  /// The open camera for the preview, or null while closed, opening or failed.
  CameraController? get preview => _camera.controller;
  CameraIssue? get issue => _camera.issue;
  bool get canSwitch => _camera.canSwitch;

  /// A photo is being taken, chosen or edited; nothing else may start.
  bool get busy => _busy;
  bool get canTakePicture => preview != null && !_busy;

  /// The library button's image, or null for the plain icon.
  ui.Image? get thumbnail => _thumbnail.image;

  /// The app may list library photos, so its own grid can open.
  bool get canBrowse => _thumbnail.canBrowse;
  AppSettings get settings => _settings.value;

  // --- Camera ----------------------------------------------------------------

  /// Opens the camera, then refreshes the library button: after the camera's
  /// own permission prompt, never alongside it.
  void openCamera() {
    unawaited(
      _camera.open().then((current) {
        if (!_disposed && current) unawaited(_thumbnail.refresh());
      }),
    );
  }

  /// The camera is released while the app is hidden and opens on return.
  /// Permission prompts make the app inactive, so inactive does neither.
  void lifecycleChanged(ui.AppLifecycleState state) {
    _resumed = state == ui.AppLifecycleState.resumed;
    switch (state) {
      case ui.AppLifecycleState.hidden:
      case ui.AppLifecycleState.paused:
        if (!_camera.closed) _camera.close();
      case ui.AppLifecycleState.resumed:
        if (_camera.closed && !_editing) openCamera();
      case ui.AppLifecycleState.inactive:
      case ui.AppLifecycleState.detached:
        break;
    }
  }

  void switchLens() {
    if (!_busy) _camera.switchLens();
  }

  /// The app's page in the system settings, for the camera permission.
  Future<void> openSystemSettings() => _systemSettings.open();

  void _settingsChanged() {
    // A closed or failed camera uses the new resolution the next time it
    // opens. It is not reopened here, so no permission prompt appears again.
    if (_camera.setResolution(_settings.value.resolution) &&
        _camera.issue == null &&
        !_camera.closed &&
        !_editing) {
      openCamera();
      return;
    }
    notifyListeners();
  }

  // --- Getting a photo: each returns false when it failed. ------------------

  /// Takes a picture and edits it.
  Future<bool> takePicture(EditPhoto edit) => _run(() async {
    if (preview == null) return true;
    final XFile photo;
    try {
      // The screen is portrait-locked on Android, so the plugin always
      // assumes portrait. Capture in the orientation the phone is held in.
      // iOS reports no rotation; its plugin already follows the phone.
      photo = await _camera.takePicture(
        orientation: rotation.known ? rotation.captureOrientation : null,
      );
    } catch (e) {
      debugPrint('camera: failed to take picture: $e');
      if (e is TimeoutException && !_disposed) openCamera();
      return false;
    }
    await _edit(photo, edit);
    return true;
  });

  /// Edits a photo chosen in the app's own library grid.
  Future<void> editLibraryPhoto(
    String id,
    EditPhoto edit, {
    Uint8List? placeholder,
  }) async {
    await _run(() async {
      await _edit(LibraryPhoto(_library, id), edit, placeholder: placeholder);
      return true;
    });
  }

  /// Lets the user choose a photo in the system picker, and edits it.
  Future<bool> pickElsewhere(EditPhoto edit) => _run(() async {
    final Uint8List? bytes;
    try {
      bytes = await _picker.pick();
    } catch (_) {
      return false;
    }
    if (bytes == null) return true;
    await _edit(XFile.fromData(bytes, name: 'selected_photo'), edit);
    return true;
  });

  /// Edits the bundled sample photo.
  Future<bool> openSample(EditPhoto edit) => _run(() async {
    final XFile photo;
    try {
      photo = await _sample.load();
    } catch (e) {
      debugPrint('camera: failed to open sample: $e');
      return false;
    }
    await _edit(photo, edit);
    return true;
  });

  /// Shows a photo just saved by the editor on the library button.
  void showSaved(RedactedJpeg jpeg) => unawaited(
    _thumbnail.show(jpeg.bytes, portrait: jpeg.width <= jpeg.height),
  );

  /// Runs one way of getting a photo; while one runs, others do nothing.
  Future<bool> _run(Future<bool> Function() work) async {
    if (_busy) return true;
    _busy = true;
    notifyListeners();
    try {
      return await work();
    } finally {
      if (!_disposed) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> _edit(
    XFile photo,
    EditPhoto edit, {
    Uint8List? placeholder,
  }) async {
    if (_disposed) return;
    // Release the live stream, including a camera still opening, but open
    // the editor right away: closing the camera can take a moment.
    final hadCamera = _camera.issue == null && !_camera.closed;
    if (hadCamera) _camera.close();
    _editing = true;
    try {
      await edit(photo, placeholder: placeholder);
    } finally {
      _editing = false;
      if (!_disposed && (hadCamera || _camera.closed) && _resumed) {
        openCamera();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(_settingsChanged);
    _camera
      ..removeListener(notifyListeners)
      ..dispose();
    _thumbnail
      ..removeListener(notifyListeners)
      ..dispose();
    rotation.dispose();
    super.dispose();
  }
}

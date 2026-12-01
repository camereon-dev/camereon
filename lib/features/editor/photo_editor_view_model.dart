import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../../core/analysis/face_detection.dart';
import '../../core/detection/japanese_phone_number_detector.dart';
import '../../core/detection/region_detector.dart';
import '../../core/photo/frosted_preview.dart';
import '../../core/photo/hide_region.dart';
import '../../core/photo/photo_images.dart';
import '../../core/photo/photo_sharer.dart';
import '../../core/detection/address_detection_mode.dart';
import '../../services/app_services.dart';
import '../../services/system_settings.dart';
import '../../usecases/load_photo.dart';
import '../../usecases/save_redacted_photo.dart';
import 'detection_session.dart';
import 'frosted_patch_cache.dart';
import 'mask_history.dart';

export '../../usecases/save_redacted_photo.dart' show SaveOutcome;

/// The editor's ViewModel: everything it knows about one photo. Loading it,
/// the detected frames, the user's masks with undo and redo, and saving and
/// sharing.
///
/// It has no widgets and no BuildContext. Procedures go through the
/// [LoadPhoto] and [SaveRedactedPhoto] use cases and the injected services,
/// so the screen only draws this state and reports results to the user.
class PhotoEditorViewModel extends ChangeNotifier {
  PhotoEditorViewModel({
    required this.photo,
    required this._loadPhoto,
    required this._savePhoto,
    required this._sharer,
    required PhotoFaceDetector faceDetector,
    required RegionDetector textDetector,
    required FrostedPreviewer previewer,
    required this._autoHideKinds,
    this._systemSettings = const SystemSettings(),
    this._initialCandidates,
  }) : _patches = FrostedPatchCache(previewer) {
    _detection = DetectionSession(
      faceDetector: faceDetector,
      textDetector: textDetector,
      onFound: _hideAutomatically,
    )..addListener(_detectionChanged);
    _patches.addListener(notifyListeners);
  }

  /// Builds the ViewModel for [photo] from the app's services.
  factory PhotoEditorViewModel.of(
    AppServices services, {
    required XFile photo,
    required AddressDetectionMode addressMode,
    required Set<CandidateKind> autoHideKinds,
    List<RegionCandidate> Function(SourcePhoto)? initialCandidates,
  }) => PhotoEditorViewModel(
    photo: photo,
    loadPhoto: LoadPhoto(services.processor),
    savePhoto: SaveRedactedPhoto(services.processor, services.saver),
    sharer: services.sharer,
    faceDetector: services.faces,
    textDetector: services.textDetector(addressMode),
    previewer: services.previewer(),
    autoHideKinds: autoHideKinds,
    systemSettings: services.systemSettings,
    initialCandidates: initialCandidates,
  );

  final XFile photo;
  final LoadPhoto _loadPhoto;
  final SaveRedactedPhoto _savePhoto;
  final PhotoSharer _sharer;
  final Set<CandidateKind> _autoHideKinds;
  final SystemSettings _systemSettings;
  final List<RegionCandidate> Function(SourcePhoto)? _initialCandidates;
  final FrostedPatchCache _patches;
  late final DetectionSession _detection;
  final _history = MaskHistory();

  SourcePhoto? _source;
  bool _busy = true;
  String? _loadError;
  RedactedJpeg? _savedJpeg;
  bool _disposed = false;

  // --- State ---------------------------------------------------------------

  /// The normalized photo, once loaded.
  SourcePhoto? get source => _source;

  /// Loading or saving; nothing else can start meanwhile.
  bool get busy => _busy;

  /// Why loading failed, or null.
  String? get loadError => _loadError;

  List<RegionCandidate> get candidates => _detection.candidates;
  Set<RegionCandidate> get selected => _history.selected;

  /// Masks to draw and save, in order.
  List<HideRegion> get regions => _history.regions;
  Map<HideRegion, FrostedPatch> get patches => _patches.patches;

  bool get canUndo => !_busy && _history.canUndo;
  bool get canRedo => !_busy && _history.canRedo;

  /// The user changed something since opening.
  bool get edited => _history.edited;

  bool get scanning => _detection.scanning;
  bool get scanIncomplete => _detection.incomplete;
  bool get canRetry => _detection.canRetry;
  bool get truncated => _detection.truncated;

  /// Automatic results stay hidden behind the scan until they are complete,
  /// so the original never shows with a missing mask.
  bool get canEdit => !_busy && _source != null && !scanning;

  bool get saved => _savedJpeg != null;
  bool get canSave => canEdit && !saved;
  bool get canShare => saved && !_busy && !scanning;

  // --- Loading and detection -----------------------------------------------

  Future<void> load() async {
    _busy = true;
    _loadError = null;
    notifyListeners();
    final result = await _loadPhoto(photo.readAsBytes);
    if (_disposed) return;
    switch (result) {
      case PhotoLoaded(photo: final source):
        final initial = (_initialCandidates?.call(source) ?? const [])
            .where((c) => textKinds.contains(c.kind))
            .toList();
        _source = source;
        _detection.seed(initial);
        _history.reset(initial.where(_shouldHide));
        _patches.update(regions);
        unawaited(_patches.load(source));
      case PhotoLoadFailed(reason: LoadFailure.tooLarge):
        _loadError = '写真のサイズが対応上限を超えています';
      case PhotoLoadFailed():
        _loadError = '写真を読み込めませんでした';
    }
    _busy = false;
    notifyListeners();
  }

  /// Starts detection once the photo is loaded; while the app is in the
  /// background ([active] false) it waits until called again.
  void startDetection({required bool active}) {
    final source = _source;
    if (_busy || _loadError != null || source == null) return;
    _detection.start(source, active: active);
  }

  /// Face detection cannot run in the background.
  void pauseDetection() => _detection.pause();

  void retry() {
    final source = _source;
    if (_busy || source == null) return;
    _detection.retry(source);
  }

  /// Stops detection before the editor closes.
  void close() => _detection.cancel();

  bool _shouldHide(RegionCandidate candidate) =>
      _autoHideKinds.contains(candidate.kind) &&
      (candidate is! PhoneNumberCandidate || candidate.automaticallySelected);

  /// Automatic discovery isn't an undo step (see [MaskHistory]).
  void _hideAutomatically(RegionCandidate candidate) {
    if (!_shouldHide(candidate)) return;
    if (_history.hideAutomatically(candidate)) _savedJpeg = null;
  }

  void _detectionChanged() {
    _patches.update(regions);
    notifyListeners();
  }

  // --- Editing: each returns whether something changed. --------------------

  /// Hides [frames], or shows them all again when all are hidden.
  bool toggle(Set<RegionCandidate> frames) {
    if (!canEdit || frames.isEmpty) return false;
    _history.toggle(frames);
    _changed();
    return true;
  }

  /// The same for every frame of [kind], or of every kind when null.
  bool toggleKind(CandidateKind? kind) => toggle({
    for (final c in candidates)
      if (kind == null || c.kind == kind) c,
  });

  bool addStroke(HideRegion stroke) {
    if (!canEdit || !_history.addStroke(stroke)) return false;
    _changed();
    return true;
  }

  bool undo() => !_busy && _history.undo() && _changed();
  bool redo() => !_busy && _history.redo() && _changed();

  bool _changed() {
    _savedJpeg = null;
    _patches.update(regions);
    notifyListeners();
    return true;
  }

  // --- Saving and sharing ----------------------------------------------------

  /// Renders the current masks and saves the photo as a new image. The masks
  /// are captured when this starts; edits during the save don't change it.
  Future<SaveOutcome?> save() async {
    final source = _source;
    if (!canSave || source == null) return null;
    _busy = true;
    notifyListeners();
    final (:outcome, :jpeg) = await _savePhoto(source, List.of(regions));
    if (_disposed) return null;
    _busy = false;
    if (jpeg != null) _savedJpeg = jpeg;
    notifyListeners();
    return outcome;
  }

  /// The saved photo, for [SaveOutcome.saved] listeners.
  RedactedJpeg? get savedJpeg => _savedJpeg;

  /// Shares only the saved, redacted photo. Null when nothing can be shared.
  Future<bool?> share() async {
    final jpeg = _savedJpeg;
    if (!canShare || jpeg == null) return null;
    return _sharer.share(jpeg);
  }

  Future<bool> openSaved() => _sharer.open();

  /// The app's page in the system settings, when saving needs a permission.
  Future<void> openSystemSettings() => _systemSettings.open();

  @override
  void dispose() {
    _disposed = true;
    _detection
      ..removeListener(_detectionChanged)
      ..dispose();
    _patches
      ..removeListener(notifyListeners)
      ..dispose();
    // A capture is a temporary file; only the redacted copy may remain.
    if (photo.path.isNotEmpty) File(photo.path).delete().ignore();
    super.dispose();
  }
}

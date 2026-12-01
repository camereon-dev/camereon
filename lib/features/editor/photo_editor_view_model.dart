import 'dart:async';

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
import '../../services/capture_files_service.dart';
import '../../services/system_settings_service.dart';
import '../../usecases/load_photo.dart';
import '../../usecases/save_redacted_photo.dart';
import 'detection_session.dart';
import 'frosted_patch_cache.dart';
import 'mask_history.dart';

export '../../usecases/save_redacted_photo.dart' show SaveOutcome;

/// 編集画面で1枚の写真を扱う。読み込み・検出した枠・隠す範囲と元に戻す・保存と共有。
/// 手順は [LoadPhoto] と [SaveRedactedPhoto] に任せ、画面は状態を描いて結果を伝えるだけ。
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
    this._systemSettings = const SystemSettingsService(),
    CaptureFilesService? captures,
    this._initialCandidates,
  }) : _captures = captures ?? CaptureFilesService(),
       _patches = FrostedPatchCache(previewer) {
    _detection = DetectionSession(
      faceDetector: faceDetector,
      textDetector: textDetector,
      onFound: _hideAutomatically,
    )..addListener(_detectionChanged);
    _patches.addListener(notifyListeners);
  }

  /// アプリの Service から、[photo] を編集する ViewModel を組み立てる。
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
    captures: services.captures,
    initialCandidates: initialCandidates,
  );

  final XFile photo;
  final LoadPhoto _loadPhoto;
  final SaveRedactedPhoto _savePhoto;
  final PhotoSharer _sharer;
  final Set<CandidateKind> _autoHideKinds;
  final SystemSettingsService _systemSettings;
  final CaptureFilesService _captures;
  final List<RegionCandidate> Function(SourcePhoto)? _initialCandidates;
  final FrostedPatchCache _patches;
  late final DetectionSession _detection;
  final _history = MaskHistory();

  SourcePhoto? _source;
  bool _busy = true;
  String? _loadError;
  RedactedJpeg? _savedJpeg;
  bool _disposed = false;

  // --- 状態 ---

  /// 読み込んで正規化した写真。読み込むまでは null。
  SourcePhoto? get source => _source;

  /// 読み込み中か保存中。この間はほかの操作を始めない。
  bool get busy => _busy;

  /// 読み込めなかった理由の文言。読み込めたら null。
  String? get loadError => _loadError;

  List<RegionCandidate> get candidates => _detection.candidates;
  Set<RegionCandidate> get selected => _history.selected;

  /// 描いて保存する隠す範囲。この順に重ねる。
  List<HideRegion> get regions => _history.regions;
  Map<HideRegion, FrostedPatch> get patches => _patches.patches;

  bool get canUndo => !_busy && _history.canUndo;
  bool get canRedo => !_busy && _history.canRedo;

  /// 開いてから利用者が手を加えた。
  bool get edited => _history.edited;

  bool get scanning => _detection.scanning;
  bool get scanIncomplete => _detection.incomplete;
  bool get canRetry => _detection.canRetry;
  bool get truncated => _detection.truncated;

  /// 検出中は写真をぼかしたまま編集させない。隠し漏れのある元写真を見せないため。
  bool get canEdit => !_busy && _source != null && !scanning;

  bool get saved => _savedJpeg != null;
  bool get canSave => canEdit && !saved;
  bool get canShare => saved && !_busy && !scanning;

  // --- 読み込みと検出 ---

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

  /// 読み込み後に検出を始め、裏に回って止めた顔検出は前面に戻ったらやり直す。
  /// 裏にいる間（[active] が false）は、また呼ばれるまで待つ。
  void startDetection({required bool active}) {
    final source = _source;
    if (_busy || _loadError != null || source == null) return;
    _detection.start(source, active: active);
  }

  /// 顔の検出は裏では動かせないので止める。
  void pauseDetection() => _detection.pause();

  void retry() {
    final source = _source;
    if (_busy || source == null) return;
    _detection.retry(source);
  }

  /// 編集画面を閉じる前に検出を止める。
  void close() => _detection.cancel();

  bool _shouldHide(RegionCandidate candidate) =>
      _autoHideKinds.contains(candidate.kind) &&
      (candidate is! PhoneNumberCandidate || candidate.automaticallySelected);

  /// 自動で隠したものは「元に戻す」の対象にしない（[MaskHistory] を参照）。
  void _hideAutomatically(RegionCandidate candidate) {
    if (!_shouldHide(candidate)) return;
    if (_history.hideAutomatically(candidate)) _savedJpeg = null;
  }

  void _detectionChanged() {
    _patches.update(regions);
    notifyListeners();
  }

  // --- 編集（何か変わったら true を返す） ---

  /// [frames] を隠す。すべて隠れていれば、すべて見せる。
  bool toggle(Set<RegionCandidate> frames) {
    if (!canEdit || frames.isEmpty) return false;
    _history.toggle(frames);
    _changed();
    return true;
  }

  /// [kind] の枠すべてに [toggle] する。null ならすべての種類が対象。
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

  // --- 保存と共有 ---

  /// 今の隠す範囲を焼き込み、新しい写真として保存する。
  /// 範囲は呼んだ時点のものを使い、保存中の編集は反映しない。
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

  /// 保存した写真。[SaveOutcome.saved] を受け取った側が使う。
  RedactedJpeg? get savedJpeg => _savedJpeg;

  /// 保存した隠し済みの写真だけを共有する。共有できないときは null。
  Future<bool?> share() async {
    final jpeg = _savedJpeg;
    if (!canShare || jpeg == null) return null;
    return _sharer.share(jpeg);
  }

  Future<bool> openSaved() => _sharer.open();

  /// 保存に権限が要るとき、端末の設定でアプリのページを開く。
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
    // 撮影した写真は一時ファイル。端末に残すのは隠した写真だけにするため消す
    unawaited(_captures.delete(photo));
    super.dispose();
  }
}

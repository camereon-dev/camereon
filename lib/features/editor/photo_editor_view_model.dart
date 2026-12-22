import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../../core/analysis/face_detection.dart';
import '../../core/detection/japanese_phone_number_detector.dart';
import '../../core/detection/region_detector.dart';
import '../../core/photo/stamp_image.dart';
import '../../core/photo/frosted_preview.dart';
import '../../core/photo/hide_region.dart';
import '../../core/photo/photo_images.dart';
import '../../core/photo/photo_sharer.dart';
import '../../core/detection/address_detection_mode.dart';
import '../../services/app_services.dart';
import '../../services/capture_files_service.dart';
import '../../services/photo_picker_service.dart';
import '../../services/system_settings_service.dart';
import '../../usecases/load_photo.dart';
import '../../usecases/save_redacted_photo.dart';
import 'detection_session.dart';
import 'stamp_cache.dart';
import 'frosted_patch_cache.dart';
import 'mask_history.dart';
import 'stamp_selection.dart';

export '../../usecases/load_photo.dart' show LoadFailure;
export '../../usecases/save_redacted_photo.dart' show SaveOutcome;

/// 写真を選んで枠に重ねた結果。
enum StampPhotoOutcome { applied, cancelled, unreadable }

/// 編集画面で1枚の写真を扱う。読み込み・検出した枠・隠す範囲と元に戻す・隠し方の切り替え・保存と共有。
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
    required StampRenderer stampRenderer,
    required PhotoPickerService picker,
    this._initialCandidates,
  }) : _captures = captures ?? CaptureFilesService(),
       _patches = FrostedPatchCache(previewer),
       _stamps = StampCache(stampRenderer, picker) {
    _detection = DetectionSession(
      faceDetector: faceDetector,
      textDetector: textDetector,
      onFound: _hideAutomatically,
      visibleCustomWords: () => candidates
          .where(
            (c) => c.kind == CandidateKind.customWord && !selected.contains(c),
          )
          .map((c) => c.region),
    )..addListener(_detectionChanged);
    _patches.addListener(notifyListeners);
  }

  /// アプリの Service から、[photo] を編集する ViewModel を組み立てる。
  factory PhotoEditorViewModel.of(
    AppServices services, {
    required XFile photo,
    required AddressDetectionMode addressMode,
    required Set<CandidateKind> autoHideKinds,
    List<String> customWords = const [],
    List<RegionCandidate> Function(SourcePhoto)? initialCandidates,
  }) => PhotoEditorViewModel(
    photo: photo,
    loadPhoto: LoadPhoto(services.processor),
    savePhoto: SaveRedactedPhoto(services.processor, services.saver),
    sharer: services.sharer,
    faceDetector: services.faces,
    textDetector: services.textDetector(addressMode, customWords: customWords),
    previewer: services.previewer(),
    autoHideKinds: autoHideKinds,
    systemSettings: services.systemSettings,
    captures: services.captures,
    stampRenderer: services.stamps,
    picker: services.picker,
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
  final StampCache _stamps;
  late final DetectionSession _detection;
  final _history = MaskHistory();
  late final _selection = StampSelection(_history);

  SourcePhoto? _source;
  bool _busy = true;
  LoadFailure? _loadError;
  RedactedJpeg? _savedJpeg;
  bool _disposed = false;

  // --- 状態 ---

  /// 読み込んで正規化した写真。読み込むまでは null。
  SourcePhoto? get source => _source;

  /// 読み込み中か保存中。この間はほかの操作を始めない。
  bool get busy => _busy;

  /// 写真を読み込めなかった理由。読み込み中・成功時は null。
  LoadFailure? get loadError => _loadError;

  List<RegionCandidate> get candidates => _detection.candidates;
  Set<RegionCandidate> get selected => _history.selected;

  /// 描いて保存する隠す範囲。この順に重ねる。
  List<HideRegion> get regions => _history.regions;

  /// 隠す範囲を塗った後に、枠の上へ重ねる画像。
  List<PlacedStamp> get stamps => _history.placedStamps;
  Map<HideRegion, FrostedPatch> get patches => _patches.patches;

  bool get canUndo => !_busy && _history.canUndo;
  bool get canRedo => !_busy && _history.canRedo;

  /// 開いてから利用者が手を加えた。
  bool get edited => _history.edited;

  // 読み込み直後に裏に回った場合も、検出を始めるまで元の写真を見せない。
  bool get scanning =>
      _source != null && (!_detection.started || _detection.scanning);
  bool get scanIncomplete => _detection.incomplete;
  bool get canRetry => _detection.canRetry;
  bool get truncated => _detection.truncated;
  bool get needsSaveConfirmation => scanIncomplete || truncated;

  /// 検出中は写真をぼかしたまま編集させない。隠し漏れのある元写真を見せないため。
  bool get canEdit => !_busy && _source != null && !scanning;

  bool get saved => _savedJpeg != null;
  bool get canSave => canEdit && !saved && !_selection.pending;
  bool get canShare => saved && canEdit && !_selection.pending;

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
      case PhotoLoadFailed(:final reason):
        _loadError = reason;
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
    cancelStamp();
    _detection.retry(source);
  }

  /// 編集画面を閉じる前に検出を止める。
  void close() {
    _selection.cancel();
    _detection.cancel();
  }

  void cancelStamp() {
    if (!_selection.pending) return;
    _selection.cancel();
    notifyListeners();
  }

  bool _shouldHide(RegionCandidate candidate) =>
      (candidate.kind == CandidateKind.customWord ||
          _autoHideKinds.contains(candidate.kind)) &&
      (candidate is! PhoneNumberCandidate || candidate.automaticallySelected);

  /// 自動で隠したものは「元に戻す」の対象にしない（[MaskHistory] を参照）。
  void _hideAutomatically(List<RegionCandidate> candidates) {
    final hidden = candidates.where(_shouldHide).toList();
    if (hidden.isNotEmpty && _history.hideAutomatically(hidden))
      _savedJpeg = null;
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

  /// [kind] の枠すべてに [toggle] する。
  bool toggleKind(CandidateKind kind) => toggle({
    for (final c in candidates)
      if (c.kind == kind) c,
  });

  bool addStroke(HideRegion stroke) {
    if (!canEdit || !_history.addStroke(stroke)) return false;
    _changed();
    return true;
  }

  // --- 隠し方の切り替え ---

  List<RegionCandidate> get stampGroup => _selection.group(candidates);
  bool get canStamp => canEdit && candidates.isNotEmpty;

  Set<RegionCandidate> get stampTargets => _selection.targets(stampGroup);
  bool get stampsWholeGroup => _selection.all;
  StampImage? get targetStamp => _selection.current(stampTargets);
  bool get targetsFrosted => _selection.frosted(stampTargets);

  /// 画像を重ねている枠。
  Set<RegionCandidate> get stampedFrames => _history.stamps.keys.toSet();

  /// この画面で選んだ写真。新しいものが先。
  List<StampImage> get photoStamps => _stamps.photos;

  /// 同じ枠をもう一度選ぶと、同じ種類の枠すべてに戻る。
  bool targetFrame(RegionCandidate frame) {
    if (!canStamp || !candidates.contains(frame)) return false;
    _selection.select(frame);
    notifyListeners();
    return true;
  }

  /// 同じ種類の枠すべてを置き換えの対象に戻す。
  bool targetGroup() {
    if (stampsWholeGroup) return false;
    _selection.select(null);
    notifyListeners();
    return true;
  }

  /// 置き換える枠を隠して [stamp] を重ねる。null ならすりガラスだけに戻す。
  bool applyStamp(StampImage? stamp) {
    if (!canStamp) return false;
    final pending = _selection.pending;
    _selection.cancel();
    if (!_history.stamp(stampTargets, stamp)) {
      if (pending) notifyListeners();
      return false;
    }
    return _changed();
  }

  /// 置き換える枠を [emoji] にする。
  Future<bool> stampEmoji(String emoji) async {
    if (!canStamp) return false;
    final request = _selection.begin();
    notifyListeners();
    final stamp = await _stamps.emoji(emoji);
    if (_disposed || !_selection.finish(request)) return false;
    notifyListeners();
    if (stamp == null) return false;
    return applyStamp(stamp);
  }

  /// 端末の写真選択画面で選んだ写真を、置き換える枠に重ねる。
  /// 選んでいる間に置き換えられなくなったら（保存中など）null。
  Future<StampPhotoOutcome?> stampPhoto() async {
    if (!canStamp || _stamps.picking) return null;
    final request = _selection.begin();
    notifyListeners();
    final (:cancelled, :stamp) = await _stamps.pickPhoto();
    if (_disposed) return null;
    final latest = _selection.finish(request);
    notifyListeners();
    if (!latest) return null;
    if (stamp == null) {
      return cancelled
          ? StampPhotoOutcome.cancelled
          : StampPhotoOutcome.unreadable;
    }
    if (applyStamp(stamp)) return StampPhotoOutcome.applied;
    return null;
  }

  bool undo() => !_busy && _history.undo() && _changed();
  bool redo() => !_busy && _history.redo() && _changed();

  bool _changed() {
    _selection.cancel();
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
    final (:outcome, :jpeg) = await _savePhoto(
      source,
      List.of(regions),
      stamps: List.of(stamps),
    );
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
    _stamps.dispose();
    // 撮影した写真は一時ファイル。端末に残すのは隠した写真だけにするため消す
    unawaited(_captures.delete(photo));
    super.dispose();
  }
}

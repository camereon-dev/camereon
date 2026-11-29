import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/analysis/face_detection.dart';
import '../../core/detection/region_detector.dart';
import '../../core/photo/analysis_pixels.dart';
import '../../core/photo/hide_region.dart';
import '../../core/photo/photo_images.dart';
import 'face_detection_controller.dart';

/// Kinds the text (OCR) detector may contribute to the editor.
const textKinds = {CandidateKind.address, CandidateKind.phone};

/// Runs face and text detection for one photo and collects their frames.
///
/// Both start together. A frame found again by a retry is ignored, so a frame
/// the user revealed is never put back. [onFound] is called once for every
/// new frame, before listeners are notified.
class DetectionSession extends ChangeNotifier {
  DetectionSession({
    required PhotoFaceDetector faceDetector,
    required RegionDetector textDetector,
    required this.onFound,
  }) : _faces = FaceDetectionController(faceDetector),
       _text = textDetector {
    _faces.addListener(_facesChanged);
  }

  final FaceDetectionController _faces;
  final RegionDetector _text;
  final ValueChanged<RegionCandidate> onFound;

  final Map<String, RegionCandidate> _faceFrames = {};
  final List<RegionCandidate> _textFrames = [];
  final Map<CandidateKind, Set<HideRegion>> _seenText = {};
  bool _textRunning = false;
  bool _textFailed = false;
  bool _truncated = false;
  bool _started = false;
  SourcePhoto? _photo;
  int _epoch = 0;
  bool _disposed = false;

  /// Faces first, then text frames in the order found.
  List<RegionCandidate> get candidates => [
    ..._faceFrames.values,
    ..._textFrames,
  ];

  bool get scanning =>
      _textRunning || _faces.status == FaceDetectionStatus.detecting;

  /// A detector failed or was interrupted; some frames may be missing.
  bool get incomplete =>
      _textFailed ||
      _faces.status == FaceDetectionStatus.failed ||
      _faces.status == FaceDetectionStatus.cancelled;

  bool get canRetry => !scanning && (_textFailed || _faces.canRetry);

  /// The text detector stopped at its limit; not every frame is shown.
  bool get truncated => _truncated;

  /// Frames known before detection (the sample), treated as already found.
  void seed(Iterable<RegionCandidate> initial) {
    for (final candidate in initial) {
      if (!textKinds.contains(candidate.kind)) continue;
      _textFrames.add(candidate);
      _seenText.putIfAbsent(candidate.kind, () => {}).add(candidate.region);
    }
  }

  /// Starts both detectors once. While the app is in the background ([active]
  /// false) the start waits; call again when it returns.
  void start(SourcePhoto photo, {required bool active}) {
    if (_started || _disposed) return;
    if (!active) {
      _faces.markDeferred();
      return;
    }
    _started = true;
    _photo = photo;
    unawaited(_faces.detect(photo));
    unawaited(_detectText(photo));
  }

  /// Runs again whatever failed or was interrupted.
  void retry(SourcePhoto photo) {
    if (!canRetry) return;
    _photo = photo;
    if (_faces.canRetry) unawaited(_faces.detect(photo));
    unawaited(_detectText(photo));
  }

  /// Face detection stops (it can be retried); late text results are dropped.
  void cancel() {
    _faces.cancel();
    _epoch++;
  }

  /// Face detection cannot run in the background; it is retried on return.
  void pause() => _faces.cancel();

  void _facesChanged() {
    if (_disposed) return;
    for (final face in _faces.candidates) {
      _faceFrames.putIfAbsent(face.id, () {
        final frame = RegionCandidate(
          kind: CandidateKind.face,
          region: face.region,
        );
        onFound(frame);
        return frame;
      });
    }
    _releasePixelsWhenIdle();
    notifyListeners();
  }

  /// Both detectors share one decoded copy of the photo; free it once
  /// neither needs it. A retry decodes again.
  void _releasePixelsWhenIdle() {
    final photo = _photo;
    if (photo != null && !scanning) releaseAnalysisPixels(photo);
  }

  Future<void> _detectText(SourcePhoto photo) async {
    if (_textRunning) return;
    final epoch = ++_epoch;
    _textRunning = true;
    _textFailed = false;
    notifyListeners();
    try {
      final result = await _text.detect(photo);
      if (_disposed || epoch != _epoch) return;
      for (final candidate in result.candidates) {
        if (!textKinds.contains(candidate.kind)) continue;
        final seen = _seenText.putIfAbsent(candidate.kind, () => {});
        if (seen.any((old) => _sameRegion(old, candidate.region))) continue;
        seen.add(candidate.region);
        _textFrames.add(candidate);
        onFound(candidate);
      }
      _textFailed = result.partial;
      _truncated = _truncated || result.truncated;
    } catch (_) {
      if (_disposed || epoch != _epoch) return;
      _textFailed = true;
    } finally {
      if (!_disposed && epoch == _epoch) {
        _textRunning = false;
        _releasePixelsWhenIdle();
        notifyListeners();
      }
    }
  }

  static bool _sameRegion(HideRegion old, HideRegion current) {
    final a = old.toRect();
    final b = current.toRect();
    final overlap = a.intersect(b);
    final area = overlap.isEmpty ? 0.0 : overlap.width * overlap.height;
    return area >= a.width * a.height * .7 && area >= b.width * b.height * .7;
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    final photo = _photo;
    if (photo != null) releaseAnalysisPixels(photo);
    _faces.removeListener(_facesChanged);
    _faces.dispose();
    super.dispose();
  }
}

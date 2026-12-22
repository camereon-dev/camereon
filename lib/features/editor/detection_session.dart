import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/analysis/face_detection.dart';
import '../../core/detection/region_detector.dart';
import '../../core/detection/text_region.dart';
import '../../core/photo/analysis_pixels.dart';
import '../../core/photo/hide_region.dart';
import '../../core/photo/photo_images.dart';

/// 文字の検出（OCR）が編集画面に出せる種類。
const textKinds = {
  CandidateKind.address,
  CandidateKind.phone,
  CandidateKind.email,
  CandidateKind.customWord,
};

/// 顔の検出の状態。[interrupted]（裏に回った・編集画面を閉じた）と [failed] はやり直せる。
enum _Faces { idle, detecting, done, failed, interrupted }

/// 1枚の写真で顔と文字の検出を同時に走らせ、見つけた枠を集める。
/// やり直しで同じ枠が見つかっても無視し、利用者が見せた枠を隠し直さない。
class DetectionSession extends ChangeNotifier {
  DetectionSession({
    required this._faceDetector,
    required this._textDetector,
    required this.onFound,
    this.onReplaced,
  });

  final PhotoFaceDetector _faceDetector;
  final RegionDetector _textDetector;

  /// 今回新しく見つけた枠を検出結果ごとにまとめて通知する。
  final ValueChanged<List<RegionCandidate>> onFound;
  final ValueChanged<Map<RegionCandidate, RegionCandidate>>? onReplaced;
  // 再検出で位置が揺れても、過去に見つけた位置から現在の枠を引けるようにする。
  final Map<HideRegion, RegionCandidate> _wordFrames = {};

  final Map<String, RegionCandidate> _faceFrames = {};
  final List<RegionCandidate> _textFrames = [];
  final Map<CandidateKind, Set<HideRegion>> _seenText = {};
  var _faces = _Faces.idle;
  // 取り消した顔の検出もネイティブ側では動き続けるので、終わるまで次を始めない
  bool _faceCallRunning = false;
  bool _restartFaces = false;
  int _faceEpoch = 0;
  bool _textRunning = false;
  bool _textFailed = false;
  bool _truncated = false;
  bool _started = false;
  SourcePhoto? _photo;
  int _epoch = 0;
  bool _disposed = false;

  /// 顔の枠が先、そのあとに文字の枠を見つけた順に並べる。
  List<RegionCandidate> get candidates => [
    ..._faceFrames.values,
    ..._textFrames,
  ];

  bool get started => _started;
  bool get scanning => _textRunning || _faces == _Faces.detecting;

  /// 検出が失敗か中断した。見つかっていない枠があるかもしれない。
  bool get incomplete =>
      _textFailed || _faces == _Faces.failed || _faces == _Faces.interrupted;

  bool get canRetry => !scanning && (_textFailed || _canRetryFaces);

  bool get _canRetryFaces =>
      !_faceCallRunning &&
      (_faces == _Faces.failed || _faces == _Faces.interrupted);

  /// 文字の検出が上限で止まり、すべての枠は出ていない。
  bool get truncated => _truncated;

  /// 検出の前から分かっている枠（サンプル写真）を、見つけ済みとして入れる。
  void seed(Iterable<RegionCandidate> initial) {
    for (final candidate in initial) {
      if (!textKinds.contains(candidate.kind)) continue;
      if (candidate.kind == CandidateKind.customWord) {
        _wordFrames[candidate.region] = candidate;
      } else {
        _seenText.putIfAbsent(candidate.kind, () => {}).add(candidate.region);
      }
      _textFrames.add(candidate);
    }
  }

  /// 両方の検出を1回だけ始める。始めた後は、裏に回って止めた顔検出だけをやり直す。
  /// 裏にいる間（[active] が false）は始めないので、戻ったらもう一度呼ぶ。
  void start(SourcePhoto photo, {required bool active}) {
    if (_disposed) return;
    if (_started) {
      if (active) _resumeFaces(photo);
      return;
    }
    if (!active) {
      if (_faces == _Faces.idle) {
        _faces = _Faces.interrupted;
        notifyListeners();
      }
      return;
    }
    _started = true;
    _photo = photo;
    unawaited(_detectFaces(photo));
    unawaited(_detectText(photo));
  }

  /// 失敗・中断した検出だけをやり直す。
  void retry(SourcePhoto photo) {
    if (!canRetry) return;
    _photo = photo;
    if (_canRetryFaces) unawaited(_detectFaces(photo));
    unawaited(_detectText(photo));
  }

  /// 顔の検出を止め（やり直せる）、遅れて届く文字の結果は捨てる。
  void cancel() {
    _restartFaces = false;
    _interruptFaces();
    _epoch++;
  }

  /// 顔の検出は裏では動かせないので止める。戻って [start] を呼ぶとやり直す。
  void pause() {
    _restartFaces = false;
    _interruptFaces();
  }

  // 失敗はやり直しボタンに任せ、裏に回って止めたものだけ自動で戻す
  void _resumeFaces(SourcePhoto photo) {
    if (_faces != _Faces.interrupted) return;
    _photo = photo;
    // 止めた呼び出しが端末側でまだ動いているなら、終わってから始める
    if (_faceCallRunning) {
      _restartFaces = true;
      return;
    }
    unawaited(_detectFaces(photo));
  }

  void _interruptFaces() {
    if (_disposed || _faces != _Faces.detecting) return;
    _faceEpoch++;
    _faces = _Faces.interrupted;
    _releasePixelsWhenIdle();
    notifyListeners();
  }

  Future<void> _detectFaces(SourcePhoto photo) async {
    if (_disposed || _faceCallRunning) return;
    final epoch = ++_faceEpoch;
    _faceCallRunning = true;
    _faces = _Faces.detecting;
    notifyListeners();
    try {
      final found = await _faceDetector.detect(photo);
      if (_disposed || epoch != _faceEpoch) return;
      final added = <RegionCandidate>[];
      for (final face in found) {
        _faceFrames.putIfAbsent(face.id, () {
          final frame = RegionCandidate(
            kind: CandidateKind.face,
            region: face.region,
          );
          added.add(frame);
          return frame;
        });
      }
      if (added.isNotEmpty) onFound(added);
      _faces = _Faces.done;
    } catch (_) {
      if (_disposed || epoch != _faceEpoch) return;
      _faces = _Faces.failed;
    } finally {
      _faceCallRunning = false;
      final restart = _restartFaces && _faces == _Faces.interrupted;
      _restartFaces = false;
      if (restart && !_disposed) {
        unawaited(_detectFaces(photo));
      } else if (!_disposed) {
        _releasePixelsWhenIdle();
        notifyListeners();
      }
    }
  }

  /// 両方の検出で共有する画素を、どちらも使い終えたら手放す。やり直すとデコードし直す。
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
      final result = await _textDetector.detect(photo);
      if (_disposed || epoch != _epoch) return;
      final added = <RegionCandidate>[];
      final replacements = <RegionCandidate, RegionCandidate>{};
      final previous = _wordFrames.values.toSet();
      // 同じ位置で再検出できた枠を、別の近接した一致に割り当てない。
      if (previous.isNotEmpty) {
        for (final candidate in result.candidates) {
          if (candidate.kind == CandidateKind.customWord) {
            previous.remove(_wordFrames[candidate.region]);
          }
        }
      }
      for (final candidate in result.candidates) {
        if (!textKinds.contains(candidate.kind)) continue;
        if (candidate.kind == CandidateKind.customWord) {
          if (_wordFrames.containsKey(candidate.region)) continue;
          final old = previous
              .where((c) => _sameRegion(c.region, candidate.region))
              .firstOrNull;
          if (old != null) {
            previous.remove(old);
            final bounds = old.region.toRect().expandToInclude(
              candidate.region.toRect(),
            );
            final merged = RegionCandidate(
              kind: candidate.kind,
              region: HideRegion.fromRect(
                bounds,
                imageWidth: photo.width,
                imageHeight: photo.height,
              )!,
            );
            replacements[old] = merged;
            _wordFrames[candidate.region] = merged;
            continue;
          }
          _wordFrames[candidate.region] = candidate;
        } else {
          final seen = _seenText.putIfAbsent(candidate.kind, () => {});
          if (seen.any((old) => _sameRegion(old, candidate.region))) continue;
          seen.add(candidate.region);
        }
        _textFrames.add(candidate);
        added.add(candidate);
      }
      if (replacements.isNotEmpty) {
        for (var i = 0; i < _textFrames.length; i++) {
          _textFrames[i] = replacements[_textFrames[i]] ?? _textFrames[i];
        }
        _wordFrames.updateAll((_, frame) => replacements[frame] ?? frame);
        onReplaced?.call(replacements);
      }
      if (added.isNotEmpty) onFound(added);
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
    final overlap = textOverlap(old, current);
    return overlap.first >= .7 && overlap.second >= .7;
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    final photo = _photo;
    if (photo != null) releaseAnalysisPixels(photo);
    _faceEpoch++;
    super.dispose();
  }
}

import '../photo/hide_region.dart';
import '../photo/photo_images.dart';

/// Shared candidate contract. Detectors only return regions, never OCR text.
enum CandidateKind {
  address('住所'),
  phone('番号'),
  email('メールアドレス'),
  customWord('登録ワード'),
  face('顔');

  const CandidateKind(this.label);
  final String label;
}

class RegionCandidate {
  const RegionCandidate({required this.kind, required this.region});
  final CandidateKind kind;
  final HideRegion region;
}

class RegionDetection {
  RegionDetection({
    required List<RegionCandidate> candidates,
    this.truncated = false,
    this.partial = false,
  }) : candidates = List.unmodifiable(candidates);
  final List<RegionCandidate> candidates;
  final bool truncated;

  /// Some stages failed, but successful candidates remain available for editing.
  final bool partial;
}

abstract interface class RegionDetector {
  /// Coordinates are always in the normalized SourcePhoto, never screen pixels.
  Future<RegionDetection> detect(SourcePhoto photo);
}

class RegionDetectionException implements Exception {
  const RegionDetectionException();
}

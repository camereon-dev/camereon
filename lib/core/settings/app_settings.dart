import 'package:flutter/foundation.dart';

import 'custom_word.dart';
import '../detection/address_detection_mode.dart';
import '../detection/region_detector.dart';

/// 設定画面で自動で隠すかを選べる種類（表示順）。
/// ここに足すとスイッチが増え、全員オンから始まる。
const autoHideChoices = [
  CandidateKind.phone,
  CandidateKind.email,
  CandidateKind.face,
];

enum AddWordResult { added, empty, duplicate, tooLong, full }

const maxCustomWords = 100;
const maxCustomWordLength = 100;

/// カメラの撮影解像度。その大きさがない端末では、いちばん近いものを使う。
enum CameraResolution { hd, fullHd, uhd }

typedef SettingsLoadResult = ({AppSettings settings, bool incomplete});

@immutable
class AppSettings {
  const AppSettings({
    this.autoHideDisabled = const {},
    this.resolution = CameraResolution.fullHd,
    this.showGrid = false,
    this.addressMode = AddressDetectionMode.placeNames,
    this.customWords = const [],
  });

  /// 知らない項目や壊れた項目は既定値のままにする。
  factory AppSettings.fromJson(Object? json) => decode(json).settings;

  static SettingsLoadResult decode(Object? json) {
    if (json is! Map) return (settings: const AppSettings(), incomplete: true);
    final autoHide = json['autoHide'];
    final resolution = json['resolution'];
    final grid = json['grid'];
    final customWords = json['customWords'];
    final words = _readWords(customWords is List ? customWords : const []);
    final expectsWords =
        json.containsKey('customWords') ||
        (json['version'] is int && (json['version'] as int) >= 3);
    return (
      incomplete: words.incomplete || (expectsWords && customWords is! List),
      settings: AppSettings(
        autoHideDisabled: {
          if (autoHide is Map)
            for (final kind in autoHideChoices)
              if (autoHide[kind.name] == false) kind,
        },
        addressMode: AddressDetectionMode.values.firstWhere(
          (mode) => mode.name == json['addressMode'],
          orElse: () => autoHide is Map && autoHide['address'] == false
              ? AddressDetectionMode.off
              : AddressDetectionMode.placeNames,
        ),
        resolution: CameraResolution.values.firstWhere(
          (r) => r.name == resolution,
          orElse: () => CameraResolution.fullHd,
        ),
        showGrid: grid is bool && grid,
        customWords: words.values,
      ),
    );
  }

  /// 検出して枠は出すが、最初は隠さない種類。
  /// 新しく足した種類がオンから始まるよう、オフにした種類を持つ。
  final Set<CandidateKind> autoHideDisabled;
  final CameraResolution resolution;
  final AddressDetectionMode addressMode;

  /// カメラのプレビューに重ねる三分割の線。
  final bool showGrid;

  /// OCR で見つけると自動で隠す登録ワード。
  final List<String> customWords;

  /// 利用者が写真を見る前に、編集画面が隠しておく種類。
  Set<CandidateKind> get autoHideKinds => {
    if (addressMode != AddressDetectionMode.off) CandidateKind.address,
    for (final kind in autoHideChoices)
      if (!autoHideDisabled.contains(kind)) kind,
  };

  AppSettings withAutoHide(CandidateKind kind, bool hide) {
    if (kind == CandidateKind.address) {
      return copyWith(
        addressMode: hide
            ? (addressMode == AddressDetectionMode.off
                  ? AddressDetectionMode.placeNames
                  : addressMode)
            : AddressDetectionMode.off,
      );
    }
    return AppSettings(
      addressMode: addressMode,
      autoHideDisabled: hide
          ? autoHideDisabled.difference({kind})
          : autoHideDisabled.union({kind}),
      resolution: resolution,
      showGrid: showGrid,
      customWords: customWords,
    );
  }

  AddWordResult validateCustomWord(String input) {
    final key = normalizeCustomWord(input);
    if (key.isEmpty) return AddWordResult.empty;
    if (input.trim().runes.length > maxCustomWordLength) {
      return AddWordResult.tooLong;
    }
    if (customWords.any((word) => normalizeCustomWord(word) == key)) {
      return AddWordResult.duplicate;
    }
    if (customWords.length >= maxCustomWords) return AddWordResult.full;
    return AddWordResult.added;
  }

  AppSettings withCustomWords(List<String> words) =>
      copyWith(customWords: words);

  AppSettings copyWith({
    AddressDetectionMode? addressMode,
    Set<CandidateKind>? autoHideDisabled,
    CameraResolution? resolution,
    bool? showGrid,
    List<String>? customWords,
  }) => AppSettings(
    addressMode: addressMode ?? this.addressMode,
    autoHideDisabled: autoHideDisabled ?? this.autoHideDisabled,
    resolution: resolution ?? this.resolution,
    showGrid: showGrid ?? this.showGrid,
    customWords: customWords == null
        ? this.customWords
        : _readWords(customWords).values,
  );

  Map<String, Object?> toJson() => {
    'version': 3,
    'addressMode': addressMode.name,
    'autoHide': {
      for (final kind in autoHideChoices)
        kind.name: !autoHideDisabled.contains(kind),
    },
    'resolution': resolution.name,
    'grid': showGrid,
    'customWords': customWords,
  };

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      setEquals(other.autoHideDisabled, autoHideDisabled) &&
      other.addressMode == addressMode &&
      other.resolution == resolution &&
      other.showGrid == showGrid &&
      listEquals(other.customWords, customWords);

  @override
  int get hashCode => Object.hash(
    addressMode,
    Object.hashAllUnordered(autoHideDisabled),
    resolution,
    showGrid,
    Object.hashAll(customWords),
  );
}

({List<String> values, bool incomplete}) _readWords(Iterable<Object?> words) {
  final result = <String>[];
  final seen = <String>{};
  var incomplete = false;
  for (final word in words) {
    if (word is! String) {
      incomplete = true;
      continue;
    }
    final trimmed = word.trim();
    if (trimmed.isEmpty || trimmed.runes.length > maxCustomWordLength) {
      incomplete = true;
      continue;
    }
    if (!seen.add(normalizeCustomWord(trimmed))) continue;
    if (result.length == maxCustomWords) {
      incomplete = true;
      break;
    }
    result.add(trimmed);
  }
  return (values: List<String>.unmodifiable(result), incomplete: incomplete);
}

import 'package:flutter/foundation.dart';

import '../detection/address_detection_mode.dart';
import '../detection/region_detector.dart';

/// 設定画面で自動で隠すかを選べる種類（表示順）。
/// ここに足すとスイッチが増え、全員オンから始まる。
const autoHideChoices = [
  CandidateKind.phone,
  CandidateKind.email,
  CandidateKind.face,
];

/// カメラの撮影解像度。その大きさがない端末では、いちばん近いものを使う。
enum CameraResolution { hd, fullHd, uhd }

@immutable
class AppSettings {
  const AppSettings({
    this.autoHideDisabled = const {},
    this.resolution = CameraResolution.fullHd,
    this.showGrid = false,
    this.addressMode = AddressDetectionMode.placeNames,
  });

  /// 知らない項目や壊れた項目は既定値のままにする。
  factory AppSettings.fromJson(Object? json) {
    if (json is! Map) return const AppSettings();
    final autoHide = json['autoHide'];
    final resolution = json['resolution'];
    final grid = json['grid'];
    return AppSettings(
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
    );
  }

  /// 検出して枠は出すが、最初は隠さない種類。
  /// 新しく足した種類がオンから始まるよう、オフにした種類を持つ。
  final Set<CandidateKind> autoHideDisabled;
  final CameraResolution resolution;
  final AddressDetectionMode addressMode;

  /// カメラのプレビューに重ねる三分割の線。
  final bool showGrid;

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
    );
  }

  AppSettings copyWith({
    AddressDetectionMode? addressMode,
    CameraResolution? resolution,
    bool? showGrid,
  }) => AppSettings(
    addressMode: addressMode ?? this.addressMode,
    autoHideDisabled: autoHideDisabled,
    resolution: resolution ?? this.resolution,
    showGrid: showGrid ?? this.showGrid,
  );

  Map<String, Object?> toJson() => {
    'version': 2,
    'addressMode': addressMode.name,
    'autoHide': {
      for (final kind in autoHideChoices)
        kind.name: !autoHideDisabled.contains(kind),
    },
    'resolution': resolution.name,
    'grid': showGrid,
  };

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      setEquals(other.autoHideDisabled, autoHideDisabled) &&
      other.addressMode == addressMode &&
      other.resolution == resolution &&
      other.showGrid == showGrid;

  @override
  int get hashCode => Object.hash(
    addressMode,
    Object.hashAllUnordered(autoHideDisabled),
    resolution,
    showGrid,
  );
}

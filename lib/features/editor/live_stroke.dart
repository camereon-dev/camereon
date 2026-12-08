import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueNotifier;

/// 描画中の線を選択レイヤーとルーペで共有する。
class LiveStroke extends ChangeNotifier {
  final List<Offset> points = [];
  double radius = 0;
  bool reveal = false;
  Offset? finger;
  bool get active => points.isNotEmpty;

  /// 描画中に無効にする操作には、開始と終了だけを通知する。
  final ValueNotifier<bool> drawing = ValueNotifier(false);

  void start(Offset point, double radius, bool reveal, Offset finger) {
    points
      ..clear()
      ..add(point);
    this.radius = radius;
    this.reveal = reveal;
    this.finger = finger;
    drawing.value = true;
    notifyListeners();
  }

  void extend(Offset point, Offset finger) {
    this.finger = finger;
    if ((point - points.last).distance >= radius * .35 &&
        points.length < 4000) {
      points.add(point);
    }
    notifyListeners();
  }

  void clear() {
    points.clear();
    finger = null;
    drawing.value = false;
    notifyListeners();
  }

  @override
  void dispose() {
    drawing.dispose();
    super.dispose();
  }
}

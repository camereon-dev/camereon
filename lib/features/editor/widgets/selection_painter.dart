import 'package:flutter/material.dart';

import '../../../core/photo/stamp_image.dart';
import '../../../core/photo/frosted_preview.dart';
import '../../../core/photo/hide_region.dart';
import '../../../ui/glass_photo_chrome.dart';
import '../live_stroke.dart';

/// 隠す範囲を順に描く。すりガラスができるまでは不透明な色で覆い、準備中に元の写真を
/// 見せない。消しゴムの線は、それより前に描いたものをすべて切り抜く。
class SelectionPainter extends CustomPainter {
  SelectionPainter({
    required List<HideRegion> regions,
    required this.imageWidth,
    required this.imageHeight,
    this.patches = const {},
    this.stamps = const [],
    LiveStroke? live,
  }) : regions = protectedRegions(regions, stamps),
       _live = live,
       super(repaint: live);
  final List<HideRegion> regions;
  final Map<HideRegion, FrostedPatch> patches;

  /// 隠した枠の上に重ねる画像。消しゴムの影響を受けず、保存と同じくいちばん上に描く。
  final List<PlacedStamp> stamps;
  final int imageWidth;
  final int imageHeight;
  final LiveStroke? _live;

  static final _placeholder = Paint()..color = const Color(0xFFE2E8E5);
  static final _rim = glassMint.withValues(alpha: .9);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / imageWidth, size.height / imageHeight);
    final bounds = Rect.fromLTWH(
      0,
      0,
      imageWidth.toDouble(),
      imageHeight.toDouble(),
    );
    // 消しゴムはこのレイヤーだけを消し、下の写真を見せる
    canvas.saveLayer(bounds, Paint());
    final image = Paint()..filterQuality = FilterQuality.low;
    // 約1.5論理ピクセルの縁。すりガラスはなじませ、縁で範囲の境目を見せる
    final rim = 1.5 * imageWidth / size.width;
    for (final region in regions) {
      if (region.reveal || region.shape == HideShape.stroke) {
        if (!region.reveal) {
          _stroke(canvas, region.points, region.radius + rim, false, _rim);
        }
        _stroke(canvas, region.points, region.radius, region.reveal);
        if (region.reveal) continue;
      }
      final patch = patches[region];
      if (patch == null) {
        if (region.shape != HideShape.stroke) {
          canvas.drawPath(region.toPath(), _placeholder);
        }
      } else {
        canvas.drawImageRect(
          patch.image,
          Rect.fromLTWH(
            0,
            0,
            patch.image.width.toDouble(),
            patch.image.height.toDouble(),
          ),
          patch.bounds,
          image,
        );
      }
    }
    final live = _live;
    if (live != null && live.active) {
      if (!live.reveal) {
        _stroke(canvas, live.points, live.radius + rim, false, _rim);
      }
      canvas.save();
      if (live.reveal) {
        // 指を離す前も、置き換え中の部分は元に戻さない。
        for (final s in stamps) {
          final outside = s.region.toPath()
            ..addRect(bounds)
            ..fillType = PathFillType.evenOdd;
          canvas.clipPath(outside, doAntiAlias: false);
        }
      }
      _stroke(canvas, live.points, live.radius, live.reveal);
      canvas.restore();
    }
    canvas.restore();
    for (final placed in stamps) {
      final stamp = placed.stamp.image;
      canvas.drawImageRect(
        stamp,
        Rect.fromLTWH(0, 0, stamp.width.toDouble(), stamp.height.toDouble()),
        placed.rect,
        image,
      );
    }
    canvas.restore();
  }

  /// ペンは不透明に覆う（すりガラスができたら上に描く）。消しゴムはレイヤーの下を消す。
  void _stroke(
    Canvas canvas,
    List<Offset> points,
    double radius,
    bool clear, [
    Color? color,
  ]) {
    final paint = Paint()
      ..color = color ?? _placeholder.color
      ..blendMode = clear ? BlendMode.clear : BlendMode.srcOver;
    if (points.length == 1) {
      canvas.drawCircle(points.first, radius, paint);
      return;
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(Path()..addPolygon(points, false), paint);
  }

  @override
  bool shouldRepaint(covariant SelectionPainter oldDelegate) =>
      oldDelegate.imageWidth != imageWidth ||
      oldDelegate.imageHeight != imageHeight ||
      oldDelegate.regions != regions ||
      oldDelegate.patches != patches ||
      oldDelegate.stamps != stamps;
}

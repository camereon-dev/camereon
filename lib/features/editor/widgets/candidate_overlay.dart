import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../core/detection/region_detector.dart';
import '../../../core/photo/hide_region.dart';
import '../../../ui/glass_photo_chrome.dart';

/// 枠そのものを操作に使い、同じ位置にある候補も別々に選べるようにする。
class CandidateOverlay extends StatelessWidget {
  const CandidateOverlay({
    super.key,
    required this.candidates,
    required this.imageWidth,
    required this.imageHeight,
    this.selectedCandidates = const {},
    this.stamped = const {},
    this.focused = const {},
    this.onToggle,
  });
  final List<RegionCandidate> candidates;
  final int imageWidth;
  final int imageHeight;
  final Set<RegionCandidate> selectedCandidates;

  /// 画像を重ねた枠。画像の色を変えないよう、内側を塗らない。
  final Set<RegionCandidate> stamped;

  /// 置き換える対象として選んでいる枠。太い線で目立たせる。
  final Set<RegionCandidate> focused;
  final ValueChanged<RegionCandidate>? onToggle;
  Set<HideRegion> get selectedRegions => {
    for (final c in selectedCandidates) c.region,
  };

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(Object.hashAll(candidates)),
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420),
    curve: Curves.easeOutCubic,
    builder: (context, value, _) => CustomPaint(
      painter: CandidatePainter(
        candidates: candidates,
        selected: selectedCandidates,
        stamped: stamped,
        focused: focused,
        imageWidth: imageWidth,
        imageHeight: imageHeight,
        reveal: value,
        onToggle: onToggle,
      ),
    ),
  );
}

class CandidatePainter extends CustomPainter {
  CandidatePainter({
    required this.candidates,
    required this.selected,
    required this.imageWidth,
    required this.imageHeight,
    required this.reveal,
    this.stamped = const {},
    this.focused = const {},
    this.onToggle,
  });
  final List<RegionCandidate> candidates;
  final Set<RegionCandidate> selected;
  final Set<RegionCandidate> stamped;
  final Set<RegionCandidate> focused;
  final int imageWidth;
  final int imageHeight;
  final double reveal;
  final ValueChanged<RegionCandidate>? onToggle;

  Rect _rect(RegionCandidate c, Size size) => Rect.fromLTRB(
    c.region.left * size.width / imageWidth,
    c.region.top * size.height / imageHeight,
    c.region.right * size.width / imageWidth,
    c.region.bottom * size.height / imageHeight,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final toCanvas = Matrix4.diagonal3Values(
      size.width / imageWidth,
      size.height / imageHeight,
      1,
    ).storage;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: .35 * reveal)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final idleFill = Paint()
      ..color = Colors.white.withValues(alpha: .07 * reveal);
    final idleEdge = Paint()
      ..color = Colors.white.withValues(alpha: .7 * reveal)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final appliedFill = Paint()
      ..color = glassMint.withValues(alpha: .12 * reveal);
    final appliedEdge = Paint()
      ..color = glassMint.withValues(alpha: .95 * reveal)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final focusEdge = Paint()
      ..color = Colors.white.withValues(alpha: reveal)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (final candidate in candidates) {
      final applied = selected.contains(candidate);
      final path = candidate.region.toPath().transform(toCanvas);
      canvas.drawPath(path, shadow);
      if (!stamped.contains(candidate)) {
        canvas.drawPath(path, applied ? appliedFill : idleFill);
      }
      canvas.drawPath(
        path,
        focused.contains(candidate)
            ? focusEdge
            : applied
            ? appliedEdge
            : idleEdge,
      );
      final rect = _rect(candidate, size);
      if (applied && rect.width >= 28 && rect.height >= 28) {
        final center = rect.topRight + const Offset(-12, 12);
        // 斜めの文字から離れた場所にチェックを出さない。
        if (candidate.region.shape == HideShape.polygon &&
            !path.contains(center)) {
          continue;
        }
        canvas.drawCircle(
          center,
          8,
          Paint()..color = glassMint.withValues(alpha: reveal),
        );
        canvas.drawPath(
          Path()
            ..moveTo(center.dx - 3, center.dy)
            ..lineTo(center.dx - .5, center.dy + 2.5)
            ..lineTo(center.dx + 3.5, center.dy - 2.5),
          Paint()
            ..color = const Color(0xFF142A25).withValues(alpha: reveal)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    canvas.restore();
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (var i = 0; i < candidates.length; i++)
          CustomPainterSemantics(
            key: ObjectKey(candidates[i]),
            rect: _rect(candidates[i], size),
            properties: SemanticsProperties(
              label: '${candidates[i].kind.label}の候補 ${i + 1}',
              textDirection: TextDirection.ltr,
              button: true,
              toggled: selected.contains(candidates[i]),
              onTap: onToggle == null ? null : () => onToggle!(candidates[i]),
            ),
          ),
      ];
  @override
  bool shouldRepaint(CandidatePainter oldDelegate) =>
      oldDelegate.candidates != candidates ||
      oldDelegate.selected != selected ||
      !setEquals(oldDelegate.stamped, stamped) ||
      !setEquals(oldDelegate.focused, focused) ||
      oldDelegate.reveal != reveal ||
      oldDelegate.imageWidth != imageWidth ||
      oldDelegate.imageHeight != imageHeight;
  @override
  bool shouldRebuildSemantics(CandidatePainter oldDelegate) =>
      shouldRepaint(oldDelegate);
}

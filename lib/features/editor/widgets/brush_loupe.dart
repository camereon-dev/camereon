import 'package:flutter/material.dart';

import '../../camera/glass_photo_chrome.dart';
import 'editor_canvas.dart';
import 'selection_painter.dart';

/// A magnified view above the finger while painting, so the spot being
/// painted is never hidden under it. The ring shows the brush size. Place it
/// directly in the screen's Stack.
class BrushLoupe extends StatelessWidget {
  const BrushLoupe({super.key, required this.live});

  final LiveStroke live;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: live,
    builder: (context, _) {
      final finger = live.finger;
      if (finger == null || !live.active) return const SizedBox.shrink();
      const size = 112.0;
      const lift = 96.0;
      final above = finger.dy - lift - size / 2 >= 0;
      final offset = Offset(0, above ? lift : -lift);
      final center = finger - offset;
      const ring = brushScreenRadius * 1.6;
      return Positioned(
        left: center.dx - size / 2,
        top: center.dy - size / 2,
        child: IgnorePointer(
          child: RawMagnifier(
            size: const Size(size, size),
            focalPointOffset: offset,
            magnificationScale: 1.6,
            decoration: const MagnifierDecoration(
              shape: CircleBorder(side: BorderSide(color: glassMint, width: 2)),
            ),
            child: Center(
              child: Container(
                width: ring * 2,
                height: ring * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // Dark ring with a light halo: visible on paper and on night.
                  border: Border.all(color: Colors.black54, width: 1.2),
                  boxShadow: const [
                    BoxShadow(color: Colors.white54, spreadRadius: 1),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

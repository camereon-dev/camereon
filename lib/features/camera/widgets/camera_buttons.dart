import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../ui/glass_photo_chrome.dart';

/// Tap target that shrinks slightly while pressed and dims when disabled.
class _Pressable extends StatefulWidget {
  const _Pressable({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.tooltip = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget child;
  final bool tooltip;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onTapDown: enabled ? (_) => _press(true) : null,
        onTapUp: enabled ? (_) => _press(false) : null,
        onTapCancel: enabled ? () => _press(false) : null,
        child: AnimatedScale(
          scale: _down ? .9 : 1,
          duration: const Duration(milliseconds: 100),
          child: AnimatedOpacity(
            opacity: enabled ? 1 : .4,
            duration: const Duration(milliseconds: 150),
            child: widget.child,
          ),
        ),
      ),
    );
    return widget.tooltip
        ? Tooltip(
            message: widget.label,
            excludeFromSemantics: true,
            child: button,
          )
        : button;
  }
}

/// Circular button on a faint fill: grey on black, frosted over the preview.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.label,
    required this.icon,
    required this.turns,
    required this.onPressed,
    this.size = 56,
    this.iconKey,
  });

  final String label;
  final IconData icon;
  final double turns;
  final VoidCallback? onPressed;
  final double size;
  final Key? iconKey;

  @override
  Widget build(BuildContext context) => _Pressable(
    label: label,
    onPressed: onPressed,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: .16),
      ),
      child: AnimatedRotation(
        key: iconKey,
        turns: turns,
        duration: const Duration(milliseconds: 200),
        child: Icon(icon, color: Colors.white, size: size * .5),
      ),
    ),
  );
}

/// Opens the photo library to edit a photo. Shows the newest library photo,
/// and a pencil badge so it reads as "pick a photo and edit it".
class LibraryButton extends StatelessWidget {
  const LibraryButton({
    super.key,
    required this.thumbnail,
    required this.turns,
    required this.onPressed,
  });

  static const size = 56.0;

  final ui.Image? thumbnail;
  final double turns;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final image = thumbnail;
    return _Pressable(
      key: const ValueKey('pick-photo'),
      label: '写真を選んで編集',
      onPressed: onPressed,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: ClipOval(
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: .16),
                    child: AnimatedRotation(
                      turns: turns,
                      duration: const Duration(milliseconds: 200),
                      child: image == null
                          ? const Icon(
                              Icons.photo_library_outlined,
                              color: Colors.white,
                              size: 26,
                            )
                          : TweenAnimationBuilder<double>(
                              key: ObjectKey(image),
                              tween: Tween(begin: .6, end: 1),
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutBack,
                              builder: (context, scale, child) =>
                                  Transform.scale(scale: scale, child: child),
                              child: SizedBox.expand(
                                child: RawImage(
                                  key: const ValueKey('library-thumbnail'),
                                  image: image,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: glassMint,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black, width: 2),
                ),
                child: const Icon(
                  Icons.edit_rounded,
                  size: 12,
                  color: Color(0xFF142A25),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ShutterButton extends StatelessWidget {
  const ShutterButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _Pressable(
    label: '撮影する',
    tooltip: false,
    onPressed: onPressed,
    child: Container(
      width: 80,
      height: 80,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      ),
    ),
  );
}

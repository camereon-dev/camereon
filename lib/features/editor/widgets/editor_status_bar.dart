import 'package:flutter/material.dart';

import '../../camera/glass_photo_chrome.dart';

/// Icons only, top right: progress, a failed scan to retry, the saved photo
/// to open, a note that not every frame is shown, and a press-and-hold look
/// at the original. Empty when there is nothing to show.
class EditorStatusBar extends StatelessWidget {
  const EditorStatusBar({
    super.key,
    required this.busy,
    required this.scanning,
    required this.incomplete,
    required this.saved,
    required this.truncated,
    required this.canPeek,
    required this.peeking,
    required this.onRetry,
    required this.onOpen,
    required this.onPeek,
  });

  /// Loading or saving.
  final bool busy;
  final bool scanning;
  final bool incomplete;
  final bool saved;
  final bool truncated;

  /// Something is hidden, so there is an original to look at.
  final bool canPeek;
  final bool peeking;
  final VoidCallback? onRetry;
  final VoidCallback onOpen;
  final ValueChanged<bool> onPeek;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      if (busy || scanning)
        Semantics(
          label: busy ? '仕上げています' : '検出中',
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: glassMint,
                // Reduced motion: a still ring instead of a spinner.
                value: MediaQuery.disableAnimationsOf(context) ? .3 : null,
              ),
            ),
          ),
        )
      else if (incomplete)
        IconButton(
          tooltip: '一部を検出できませんでした',
          onPressed: onRetry,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: const Icon(
            Icons.refresh_rounded,
            color: Color(0xFFFFCB8A),
            size: 22,
          ),
        )
      else if (saved)
        GlassIconButton(
          label: '写真アプリで開く',
          icon: Icons.check_circle_rounded,
          onPressed: onOpen,
        )
      else if (truncated)
        const Tooltip(
          message: '一部の候補を表示しています',
          child: Padding(
            padding: EdgeInsets.all(13),
            child: Icon(Icons.info_outline_rounded, color: Colors.white70),
          ),
        ),
      if (canPeek && !scanning) _PeekButton(peeking: peeking, onPeek: onPeek),
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return PhotoGlass(
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// Hold to see the photo without masks; release to hide them again.
class _PeekButton extends StatelessWidget {
  const _PeekButton({required this.peeking, required this.onPeek});

  final bool peeking;
  final ValueChanged<bool> onPeek;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '押している間、元の写真を表示',
    child: Listener(
      onPointerDown: (_) => onPeek(true),
      onPointerUp: (_) => onPeek(false),
      onPointerCancel: (_) => onPeek(false),
      child: SizedBox(
        key: const ValueKey('peek-original'),
        width: 48,
        height: 48,
        child: Icon(
          peeking ? Icons.visibility_rounded : Icons.visibility_outlined,
          color: peeking ? glassMint : Colors.white,
          size: 22,
        ),
      ),
    ),
  );
}

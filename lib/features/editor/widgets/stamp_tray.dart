import 'package:flutter/material.dart';

import '../../../core/photo/stamp_image.dart';
import '../../../core/detection/region_detector.dart';
import '../../../ui/glass_photo_chrome.dart';

/// 枠に重ねられる絵文字。
const stampEmojis = [
  '😀', '😎', '🥳', '😺', '🐶', '🐻', '🐼', '🐰', '🦊', '🙈', '👽', '🤖', //
];

/// 置き換えで選べるもの。左から、すりガラス・写真を選ぶ・選んだ写真・絵文字。
/// 押すと、選んでいる枠（[wholeGroup] なら同じ種類の枠すべて）がすぐに変わる。
/// コールバックが null の操作は押せない。
class StampTray extends StatelessWidget {
  const StampTray({
    super.key,
    required this.photos,
    required this.current,
    required this.frosted,
    required this.wholeGroup,
    required this.count,
    required this.kind,
    required this.onClose,
    required this.onTargetAll,
    required this.onFrost,
    required this.onPickPhoto,
    required this.onStamp,
    required this.onEmoji,
  });

  /// この画面で選んだ写真。
  final List<StampImage> photos;

  /// 選んでいる枠に今重ねている画像（枠ごとに違えば null）。
  final StampImage? current;

  /// 選んでいる枠を、すりガラスだけで隠している。
  final bool frosted;
  final bool wholeGroup;
  final int count;
  final CandidateKind kind;
  final VoidCallback onClose;
  final VoidCallback? onTargetAll;
  final VoidCallback? onFrost;
  final VoidCallback? onPickPhoto;
  final ValueChanged<StampImage>? onStamp;
  final ValueChanged<String>? onEmoji;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      GlassIconButton(
        label: '置き換えを終える',
        icon: Icons.check_rounded,
        onPressed: onClose,
      ),
      Container(width: 1, height: 20, color: Colors.white12),
      Expanded(
        child: SingleChildScrollView(
          key: const ValueKey('stamp-tray'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              if (count > 1)
                _Choice(
                  label: wholeGroup
                      ? 'すべての${kind.label}を置き換え中'
                      : 'すべての${kind.label}を置き換える',
                  selected: wholeGroup,
                  onTap: onTargetAll,
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text(
                        kind == CandidateKind.face ? '全員' : '全件',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: wholeGroup ? glassMint : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              _Choice(
                label: 'すりガラスで隠す',
                selected: frosted,
                onTap: onFrost,
                child: const Icon(
                  Icons.blur_on_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              _Choice(
                label: '写真を選んで置き換える',
                selected: false,
                onTap: onPickPhoto,
                child: const Icon(
                  Icons.add_photo_alternate_outlined,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              for (final (i, photo) in photos.indexed)
                _Choice(
                  label: '選んだ写真${i + 1}にする',
                  selected: identical(current, photo),
                  onTap: onStamp == null ? null : () => onStamp!(photo),
                  child: ClipOval(
                    child: RawImage(
                      image: photo.image,
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              for (final emoji in stampEmojis)
                _Choice(
                  label: '$emojiにする',
                  selected: current?.emoji == emoji,
                  onTap: onEmoji == null ? null : () => onEmoji!(emoji),
                  // 文字サイズの設定で丸からはみ出さないよう、絵文字は大きさを固定する
                  child: Text(
                    emoji,
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(fontSize: 24, height: 1.1),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: selected ? .16 : .06),
              border: Border.all(
                color: selected ? glassMint : Colors.transparent,
                width: 2,
              ),
            ),
            child: Opacity(opacity: onTap == null ? .4 : 1, child: child),
          ),
        ),
      ),
    ),
  );
}

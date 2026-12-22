import 'package:camereon/core/photo/photo_images.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 1つだけ選ぶ切り替え。日本語の字形を後から読み込んでも幅が足りるよう、1つずつ自分の幅で並べる。
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final value in values)
        ChoiceChip(
          label: Text(label(value)),
          selected: value == selected,
          showCheckmark: false,
          onSelected: (_) => onSelected(value),
        ),
    ],
  );
}

class LabeledColumn extends StatelessWidget {
  const LabeledColumn({
    super.key,
    required this.label,
    required this.height,
    required this.child,
  });

  final String label;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        height: height,
        child: Text(label, style: Theme.of(context).textTheme.titleSmall),
      ),
      child,
    ],
  );
}

/// 端末の大きさのまま描いてから、表示に合わせて縮める。タップの位置も一緒に変換される。
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({
    super.key,
    required this.size,
    required this.scale,
    required this.child,
  });

  final Size size;
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(36 * scale);
    return SizedBox(
      width: size.width * scale,
      height: size.height * scale,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 2,
          ),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: FittedBox(
            child: SizedBox.fromSize(size: size, child: child),
          ),
        ),
      ),
    );
  }
}

class OutputPanel extends StatelessWidget {
  const OutputPanel({super.key, required this.output});

  final ValueListenable<RedactedJpeg?> output;

  @override
  Widget build(BuildContext context) => Card.outlined(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: ValueListenableBuilder(
        valueListenable: output,
        builder: (context, jpeg, _) => jpeg == null
            ? const Center(
                child: Text(
                  '編集画面で保存・共有すると、書き出した JPEG をここに表示します。',
                  textAlign: TextAlign.center,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Image.memory(
                      jpeg.bytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${jpeg.width}×${jpeg.height}・'
                    '${(jpeg.bytes.length / 1024).round()} KB',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
      ),
    ),
  );
}

/// 外側の横スクロールはホイールとスクロールバーだけにし、編集画面でなぞる操作を奪わない。
class WheelOnlyScrollBehavior extends MaterialScrollBehavior {
  const WheelOnlyScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {};
}

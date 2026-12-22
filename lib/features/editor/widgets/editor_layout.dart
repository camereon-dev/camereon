import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/photo/photo_images.dart';
import '../../../ui/glass_photo_chrome.dart';

/// 操作バーの実寸を引いた領域を写真とルーペが共有する。
class EditorLayout extends StatelessWidget {
  const EditorLayout({
    super.key,
    required this.retake,
    required this.status,
    required this.canvas,
    required this.loupe,
    required this.dock,
  });

  final Widget retake, status, canvas, loupe, dock;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final short = constraints.maxHeight < 480;
        final gutter = short || constraints.maxWidth < 360 ? 8.0 : 16.0;
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: gutter,
            vertical: short ? 4 : 12,
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [retake, status],
              ),
              SizedBox(height: short ? 4 : 12),
              Expanded(
                child: Stack(fit: StackFit.expand, children: [canvas, loupe]),
              ),
              SizedBox(height: short ? 4 : 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: short ? 820 : 480),
                child: dock,
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// いちばん後ろに敷く、強くぼかして暗くした写真。
class EditorBackdrop extends StatelessWidget {
  const EditorBackdrop({super.key, required this.source});

  final SourcePhoto source;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Opacity(
        opacity: .22,
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 44, sigmaY: 44),
          // 強くぼかすので、小さくデコードしても見た目は変わらない
          child: Image.memory(
            source.bytes,
            fit: BoxFit.cover,
            cacheWidth: 512,
            excludeFromSemantics: true,
          ),
        ),
      ),
    ),
  );
}

/// 読み込み中はぼかした [placeholder] の上にスピナー、失敗したら理由と再試行ボタンを出す。
class EditorLoading extends StatelessWidget {
  const EditorLoading({
    super.key,
    required this.error,
    required this.placeholder,
    required this.onRetry,
  });

  final String? error;
  final Uint8List? placeholder;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    final placeholder = this.placeholder;
    return Center(
      child: error != null
          ? SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error, style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 12),
                  TextButton(onPressed: onRetry, child: const Text('再試行')),
                ],
              ),
            )
          : Stack(
              alignment: Alignment.center,
              children: [
                if (placeholder != null)
                  Positioned.fill(
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Image.memory(
                        placeholder,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: glassMint,
                  ),
                ),
              ],
            ),
    );
  }
}

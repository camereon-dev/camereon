import 'dart:math' as math;

import 'package:camereon/core/photo/photo_images.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'gallery_widgets.dart';
import 'preview_phone.dart';

// CI がビルドのときに渡す。手元のビルドでは空。
const _pr = String.fromEnvironment('PREVIEW_PR');
const _commit = String.fromEnvironment('PREVIEW_COMMIT');

String get _title => _pr.isEmpty ? 'camereon 画面プレビュー' : 'camereon PR #$_pr';
String get _build => _pr.isEmpty
    ? '手元のビルド'
    : 'PR #$_pr・${_commit.substring(0, math.min(7, _commit.length))}';

const _note =
    'カメラはサンプル写真、文字の読み取りはサンプルの正解データで代わりにしています。'
    '顔は検出しません。保存・共有した画像は「書き出した画像」に出ます。'
    '端末での動きは Android 確認用 APK で確かめてください。';

/// 画面の大きさと、ステータスバー・ホームバーの分の余白。
enum PreviewDevice {
  iphone('iPhone', Size(393, 852), EdgeInsets.only(top: 59, bottom: 34)),
  android('Android', Size(412, 915), EdgeInsets.only(top: 24, bottom: 24)),
  small('小さい画面', Size(320, 568), EdgeInsets.only(top: 20));

  const PreviewDevice(this.label, this.size, this.padding);
  final String label;
  final Size size;
  final EdgeInsets padding;
}

class ScreenGalleryApp extends StatelessWidget {
  const ScreenGalleryApp({super.key, required this.sample});

  final Uint8List sample;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: _title,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF235C43),
        brightness: Brightness.dark,
      ),
    ),
    // 外側には Navigator を作らない。端末ごとのダイアログをその端末の中に出すため
    builder: (context, _) => ScreenGallery(sample: sample),
  );
}

/// 端末を並べる。狭い画面（スマホで開いたとき）はアプリ1台だけを全画面で見せる。
class ScreenGallery extends StatefulWidget {
  const ScreenGallery({super.key, required this.sample});

  final Uint8List sample;

  @override
  State<ScreenGallery> createState() => _ScreenGalleryState();
}

class _ScreenGalleryState extends State<ScreenGallery> {
  static const _textScales = [1.0, 1.5, 2.0];

  var _device = PreviewDevice.iphone;
  var _textScale = 1.0;
  final _output = ValueNotifier<RedactedJpeg?>(null);
  final _scroll = ScrollController();

  // 広い表示と狭い表示を行き来しても、各端末の画面の状態を保つ
  late var _phones = _newPhones();

  static Map<PreviewScreen, GlobalKey> _newPhones() => {
    for (final screen in PreviewScreen.values)
      screen: GlobalKey(debugLabel: screen.name),
  };

  void _reset() => setState(() {
    _phones = _newPhones();
    _output.value = null;
  });

  @override
  void dispose() {
    _output.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 各端末のアプリがタブの題名を上書きするので、描き終えてから戻す
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => SystemChrome.setApplicationSwitcherDescription(
        ApplicationSwitcherDescription(label: _title),
      ),
    );
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth >= 720 ? _wide(context) : _narrow(context),
      ),
    );
  }

  Widget _phone(
    PreviewScreen screen, {
    required Size size,
    required EdgeInsets padding,
    double? textScale,
  }) {
    final base = MediaQuery.of(context);
    return MediaQuery(
      data: base.copyWith(
        size: size,
        padding: padding,
        viewPadding: padding,
        viewInsets: EdgeInsets.zero,
        systemGestureInsets: EdgeInsets.zero,
        textScaler: textScale == null
            ? base.textScaler
            : TextScaler.linear(textScale),
      ),
      child: PreviewPhone(
        key: _phones[screen],
        screen: screen,
        sample: widget.sample,
        onOutput: (jpeg) => _output.value = jpeg,
        version: _pr.isEmpty ? 'web' : 'pr$_pr',
      ),
    );
  }

  Widget _wide(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
            child: Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const _Title(),
                ChoiceRow<PreviewDevice>(
                  values: PreviewDevice.values,
                  selected: _device,
                  label: (device) =>
                      '${device.label} '
                      '${device.size.width.round()}×'
                      '${device.size.height.round()}',
                  onSelected: (device) => setState(() => _device = device),
                ),
                ChoiceRow<double>(
                  values: _textScales,
                  selected: _textScale,
                  label: (scale) => '文字 ${(scale * 100).round()}%',
                  onSelected: (scale) => setState(() => _textScale = scale),
                ),
                OutlinedButton.icon(
                  onPressed: _reset,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('最初から'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              _note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, area) {
                const labelHeight = 32.0;
                const margin = 16.0;
                final size = _device.size;
                // 縦に収まるまで縮める。横にあふれた分はスクロールで見る
                final scale =
                    ((area.maxHeight - labelHeight - 2 * margin) / size.height)
                        .clamp(.3, 1.0);
                return ScrollConfiguration(
                  behavior: const WheelOnlyScrollBehavior(),
                  child: Scrollbar(
                    controller: _scroll,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: margin,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final screen in PreviewScreen.values) ...[
                            LabeledColumn(
                              label: screen.label,
                              height: labelHeight,
                              child: PhoneFrame(
                                size: size,
                                scale: scale,
                                child: _phone(
                                  screen,
                                  size: size,
                                  padding: _device.padding,
                                  textScale: _textScale,
                                ),
                              ),
                            ),
                            const SizedBox(width: 24),
                          ],
                          LabeledColumn(
                            label: '書き出した画像',
                            height: labelHeight,
                            child: SizedBox(
                              width: 280,
                              height: size.height * scale,
                              child: OutputPanel(output: _output),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // スマホではアプリ1台を全画面で出し、画面はアプリのボタンで移る
  Widget _narrow(BuildContext context) => Column(
    children: [
      SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              const Expanded(child: _Title()),
              IconButton(
                onPressed: _reset,
                icon: const Icon(Icons.restart_alt, semanticLabel: '最初から'),
              ),
            ],
          ),
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, area) => _phone(
            PreviewScreen.camera,
            size: area.biggest,
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ),
      ),
    ],
  );
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('camereon 画面プレビュー', style: theme.textTheme.titleLarge),
        Text(
          _build,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

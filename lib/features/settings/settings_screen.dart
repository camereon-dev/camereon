import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/detection/address_detection_mode.dart';
import '../../core/settings/app_settings.dart';
import '../../repositories/settings_repository.dart';
import '../../ui/app_version.dart';
import '../../ui/glass_photo_chrome.dart';
import 'settings_view_model.dart';

/// 設定画面。変更はすぐ反映され、確定の操作はない。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.onOpenSample});

  /// 設定画面を閉じてから、同梱のサンプル写真を編集画面で開く。
  final VoidCallback? onOpenSample;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _settings = SettingsViewModel(context.read<SettingsRepository>());

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  static Widget _resolutionTile(CameraResolution resolution) {
    final (title, note) = switch (resolution) {
      CameraResolution.hd => ('軽量（720p）', '小さな文字は見つけにくくなります'),
      CameraResolution.fullHd => ('標準（1080p）', null),
      CameraResolution.uhd => ('高画質（4K）', '細かな文字まで写ります。仕上げに時間がかかります'),
    };
    return RadioListTile<CameraResolution>(
      key: ValueKey('resolution-${resolution.name}'),
      value: resolution,
      title: Text(title),
      subtitle: note == null ? null : Text(note),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, title: const Text('設定')),
      body: _SettingsBody(
        child: ListenableBuilder(
          listenable: _settings,
          builder: (context, _) => Column(
            children: [
              if (_settings.saveFailed)
                MaterialBanner(
                  content: Semantics(
                    liveRegion: true,
                    child: const Text('設定を保存できませんでした。アプリを閉じると変更が失われます。'),
                  ),
                  actions: [
                    TextButton(
                      onPressed: _settings.retrySave,
                      child: const Text('再試行'),
                    ),
                  ],
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    const _Heading('自動で隠す'),
                    ListTile(
                      title: const Text('住所'),
                      subtitle: Text(_settings.current.addressMode.label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _AddressSettingsScreen(settings: _settings),
                        ),
                      ),
                    ),
                    for (final kind in autoHideChoices)
                      SwitchListTile(
                        key: ValueKey('auto-hide-${kind.name}'),
                        title: Text(kind.label),
                        value: _settings.current.autoHideKinds.contains(kind),
                        onChanged: (hide) => _settings.setAutoHide(kind, hide),
                      ),
                    ListTile(
                      key: const ValueKey('custom-words-setting'),
                      title: const Text('カスタム除外ワード'),
                      subtitle: Text(
                        '${_settings.current.customWords.length}件登録中',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _CustomWordsSettingsScreen(settings: _settings),
                        ),
                      ),
                    ),
                    const _Heading('カメラ'),
                    const _Heading(
                      '解像度',
                      sub: true,
                      note: '端末が対応していない場合は、近い解像度で撮影します。',
                    ),
                    RadioGroup<CameraResolution>(
                      groupValue: _settings.current.resolution,
                      onChanged: (resolution) {
                        if (resolution == null) return;
                        _settings.setResolution(resolution);
                      },
                      child: Column(
                        children: [
                          for (final resolution in CameraResolution.values)
                            _resolutionTile(resolution),
                        ],
                      ),
                    ),
                    SwitchListTile(
                      key: const ValueKey('camera-grid-setting'),
                      title: const Text('グリッド'),
                      subtitle: const Text('プレビューに縦横3分割の線を表示します'),
                      value: _settings.current.showGrid,
                      onChanged: _settings.setShowGrid,
                    ),
                    const _Heading('アプリ情報'),
                    if (widget.onOpenSample case final open?)
                      ListTile(
                        key: const ValueKey('open-sample'),
                        title: const Text('サンプルで試す'),
                        subtitle: const Text('架空の宛名ラベルで、隠す流れを試せます'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.of(context).pop();
                          open();
                        },
                      ),
                    ListTile(
                      title: const Text('データ出典・ライセンス'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        _settings.prepareLicenses();
                        showLicensePage(
                          context: context,
                          applicationName: 'camereon',
                        );
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: const AppVersion(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.note, this.sub = false});

  final String title;
  final String? note;

  /// 区切りそのものではなく、区切りの中の小見出し。
  final bool sub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = this.note;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, sub ? 12 : 28, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: sub
                  ? theme.textTheme.titleSmall
                  : theme.textTheme.titleSmall?.copyWith(
                      color: glassMint,
                      fontWeight: FontWeight.w700,
                    ),
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white70,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

extension on AddressDetectionMode {
  String get label => switch (this) {
    AddressDetectionMode.off => '住所を探さない',
    AddressDetectionMode.addressOnly => '住所だけ隠す',
    AddressDetectionMode.placeNames => '地名があれば隠す',
  };
}

class _AddressSettingsScreen extends StatelessWidget {
  const _AddressSettingsScreen({required this.settings});
  final SettingsViewModel settings;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, title: const Text('住所')),
    body: _SettingsBody(
      child: ListenableBuilder(
        listenable: settings,
        builder: (_, _) => RadioGroup<AddressDetectionMode>(
          groupValue: settings.current.addressMode,
          onChanged: (mode) {
            if (mode != null) settings.setAddressMode(mode);
          },
          child: ListView(
            children: [
              for (final mode in AddressDetectionMode.values)
                RadioListTile<AddressDetectionMode>(
                  value: mode,
                  title: Text(mode.label),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CustomWordsSettingsScreen extends StatefulWidget {
  const _CustomWordsSettingsScreen({required this.settings});
  final SettingsViewModel settings;

  @override
  State<_CustomWordsSettingsScreen> createState() =>
      _CustomWordsSettingsScreenState();
}

class _CustomWordsSettingsScreenState
    extends State<_CustomWordsSettingsScreen> {
  final _word = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  void _addWord() {
    final value = _word.text.trim();
    final words = widget.settings.current.customWords;
    if (value.isEmpty) {
      setState(() => _error = '隠したい言葉を入力してください');
      return;
    }
    if (value.length > maxCustomWordLength) {
      setState(() => _error = '$maxCustomWordLength文字以内で入力してください');
      return;
    }
    if (words.any((word) => word.toLowerCase() == value.toLowerCase())) {
      setState(() => _error = 'この言葉は登録済みです');
      return;
    }
    if (words.length >= maxCustomWords) {
      setState(() => _error = '登録できるのは最大$maxCustomWords件です');
      return;
    }
    widget.settings.setCustomWords([...words, value]);
    _word.clear();
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      title: const Text('カスタム除外ワード'),
    ),
    body: _SettingsBody(
      child: ListenableBuilder(
        listenable: widget.settings,
        builder: (_, _) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (widget.settings.saveFailed)
              MaterialBanner(
                content: const Text('設定を保存できませんでした。アプリを閉じると変更が失われます。'),
                actions: [
                  TextButton(
                    onPressed: widget.settings.retrySave,
                    child: const Text('再試行'),
                  ),
                ],
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text('登録した言葉が写真内で見つかると、自動で隠します。'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const ValueKey('custom-word-input'),
                controller: _word,
                maxLength: maxCustomWordLength,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addWord(),
                decoration: InputDecoration(
                  labelText: '隠したい言葉',
                  errorText: _error,
                  suffixIcon: IconButton(
                    key: const ValueKey('add-custom-word'),
                    tooltip: '追加',
                    onPressed: _addWord,
                    icon: const Icon(Icons.add),
                  ),
                ),
              ),
            ),
            if (widget.settings.current.customWords.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('登録した言葉はありません'),
              )
            else
              for (final word in widget.settings.current.customWords)
                ListTile(
                  key: ValueKey('custom-word-${word.toLowerCase()}'),
                  title: Text(word),
                  trailing: IconButton(
                    tooltip: '削除',
                    icon: const Icon(Icons.close),
                    onPressed: () => widget.settings.setCustomWords(
                      widget.settings.current.customWords
                          .where((current) => current != word)
                          .toList(),
                    ),
                  ),
                ),
          ],
        ),
      ),
    ),
  );
}

/// 横画面や大きな端末でも、スイッチと設定名が離れすぎないようにする。
class _SettingsBody extends StatelessWidget {
  const _SettingsBody({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: child,
      ),
    ),
  );
}

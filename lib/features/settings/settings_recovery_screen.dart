import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../repositories/settings_repository.dart';
import 'settings_view_model.dart';

/// 登録語の欠落に気づかないまま検出・保存に進むことを防ぐ。
class SettingsRecoveryScreen extends StatefulWidget {
  const SettingsRecoveryScreen({super.key});

  @override
  State<SettingsRecoveryScreen> createState() => _SettingsRecoveryScreenState();
}

class _SettingsRecoveryScreenState extends State<SettingsRecoveryScreen> {
  late final _settings = SettingsViewModel(context.read<SettingsRepository>());

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('設定の復元')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: _settings,
        builder: (_, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('設定をすべて読み込めませんでした。復元できなかった登録ワードは自動で隠せません。'),
            Text('復元できた登録ワード（${_settings.current.customWords.length}件）'),
            for (final word in _settings.current.customWords) Text(word),
            TextButton(
              onPressed: _settings.recovering ? null : _settings.retryLoad,
              child: const Text('もう一度読み込む'),
            ),
            const Text('設定を上書きする場合は、撮影前に設定画面から不足したワードを登録してください。'),
            if (_settings.saveFailed) const Text('上書きできませんでした。もう一度お試しください。'),
            OutlinedButton(
              onPressed: _settings.recovering
                  ? null
                  : _settings.acceptRecoveredSettings,
              child: const Text('復元できた内容で設定を上書きする'),
            ),
          ],
        ),
      ),
    ),
  );
}

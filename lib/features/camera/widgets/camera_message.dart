import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../camera_session.dart';

const _appSettings = MethodChannel('dev.camereon/app_settings');

/// Why the camera cannot show a preview, and what the user can do about it.
class CameraMessage extends StatelessWidget {
  const CameraMessage({super.key, required this.issue, required this.onRetry});

  final CameraIssue issue;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, title, body) = switch (issue) {
      CameraIssue.permissionDenied => (
        Icons.no_photography_rounded,
        'カメラの使用が許可されていません',
        '撮影するには、カメラへのアクセスを許可してください。'
            '許可を求める画面が出ない場合は、設定から許可できます。',
      ),
      CameraIssue.permissionSettingsRequired => (
        Icons.no_photography_rounded,
        'カメラの使用が許可されていません',
        '設定を開いて、camereonのカメラへのアクセスをオンにしてください。',
      ),
      CameraIssue.noCamera => (
        Icons.videocam_off_rounded,
        'カメラが見つかりません',
        'この端末で使えるカメラがありません。',
      ),
      CameraIssue.failed => (
        Icons.error_outline_rounded,
        'カメラを起動できませんでした',
        '他のアプリがカメラを使っていないか確認して、もう一度お試しください。',
      ),
      CameraIssue.permissionRestricted => (
        Icons.lock_outline_rounded,
        'カメラの利用が制限されています',
        '端末の利用制限を確認してください。写真の選択やサンプルは利用できます。',
      ),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const SizedBox(height: 48),
          Icon(icon, size: 48, color: Colors.white70),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: Colors.white70,
              height: 1.6,
            ),
          ),
          if (issue != CameraIssue.noCamera &&
              issue != CameraIssue.permissionRestricted &&
              issue != CameraIssue.permissionSettingsRequired) ...[
            const SizedBox(height: 28),
            FilledButton(
              onPressed: onRetry,
              child: Text(
                issue == CameraIssue.permissionDenied ? '許可する' : 'もう一度試す',
              ),
            ),
          ],
          if (issue == CameraIssue.permissionDenied ||
              issue == CameraIssue.permissionSettingsRequired) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _appSettings.invokeMethod<void>('open'),
              child: const Text('設定を開く'),
            ),
          ],
        ],
      ),
    );
  }
}

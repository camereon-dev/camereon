import 'package:flutter/material.dart';

import '../services/app_info.dart';

/// The installed version and build number, for problem reports.
class AppVersion extends StatefulWidget {
  const AppVersion({super.key, this.info = const AppInfo()});

  final AppInfo info;

  @override
  State<AppVersion> createState() => _AppVersionState();
}

class _AppVersionState extends State<AppVersion> {
  late final _version = widget.info.version();

  @override
  Widget build(BuildContext context) => FutureBuilder<(String, String)>(
    future: _version,
    builder: (context, snapshot) {
      final version = snapshot.data;
      return Text(switch (version) {
        (final name, final code) => 'バージョン $name ($code)',
        null when snapshot.hasError => 'バージョンを取得できませんでした',
        null => 'バージョンを確認中…',
      }, style: Theme.of(context).textTheme.bodySmall);
    },
  );
}

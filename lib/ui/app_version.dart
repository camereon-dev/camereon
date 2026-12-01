import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_services.dart';

/// The installed version and build number, for problem reports.
class AppVersion extends StatefulWidget {
  const AppVersion({super.key});

  @override
  State<AppVersion> createState() => _AppVersionState();
}

class _AppVersionState extends State<AppVersion> {
  late final _version = context.read<AppServices>().appInfo.version();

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

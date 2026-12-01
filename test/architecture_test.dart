import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The layering in docs/architecture.md, checked so it cannot drift.
void main() {
  final sources = {
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        file.path: file.readAsStringSync(),
  };

  test('only services talk to the platform through channels', () {
    final offenders = [
      for (final MapEntry(:key, :value) in sources.entries)
        if (!key.startsWith('lib/services/') &&
            RegExp(r'\bMethodChannel\(').hasMatch(value))
          key,
    ];
    expect(offenders, isEmpty);
  });

  test('core depends on neither services, features nor ui', () {
    final offenders = [
      for (final MapEntry(:key, :value) in sources.entries)
        if (key.startsWith('lib/core/') &&
            RegExp(r"import '[^']*(services|features|ui)/").hasMatch(value))
          key,
    ];
    expect(offenders, isEmpty);
  });

  // Screens read AppServices with context.read and hand what they need to
  // their controllers, so controllers stay testable without widgets.
  test('only screens and widgets read dependencies from provider', () {
    final offenders = [
      for (final MapEntry(:key, :value) in sources.entries)
        if ((key.startsWith('lib/core/') ||
                key.startsWith('lib/services/') ||
                RegExp(r'(extends|with) (ChangeNotifier|ValueNotifier)\b')
                    .hasMatch(value)) &&
            value.contains('package:provider/'))
          key,
    ];
    expect(offenders, isEmpty);
  });

  test('services and shared ui do not depend on features', () {
    final offenders = [
      for (final MapEntry(:key, :value) in sources.entries)
        if ((key.startsWith('lib/services/') || key.startsWith('lib/ui/')) &&
            RegExp(r"import '[^']*features/").hasMatch(value))
          key,
    ];
    expect(offenders, isEmpty);
  });
}

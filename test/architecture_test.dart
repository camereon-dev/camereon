import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The layers in docs/architecture.md, checked so they cannot drift.
///
/// ```
/// View        features/**/*_screen.dart, features/**/widgets/, ui/
/// ViewModel   the other files in features/
/// UseCase     usecases/
/// Repository  repositories/
/// Service     services/
/// Model       core/
/// ```
void main() {
  final sources = {
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        file.path: file.readAsStringSync(),
  };

  bool isView(String path) =>
      path.startsWith('lib/ui/') ||
      (path.startsWith('lib/features/') &&
          (path.endsWith('_screen.dart') || path.contains('/widgets/')));
  bool isViewModel(String path) =>
      path.startsWith('lib/features/') && !isView(path);

  /// Files in a layer with an import matching [pattern].
  List<String> offenders(bool Function(String path) inLayer, String pattern) =>
      [
        for (final MapEntry(:key, :value) in sources.entries)
          if (inLayer(key) && RegExp("import '$pattern").hasMatch(value)) key,
      ];

  test('only services talk to the platform through channels', () {
    final offenders = [
      for (final MapEntry(:key, :value) in sources.entries)
        if (!key.startsWith('lib/services/') &&
            RegExp(r'\bMethodChannel\(').hasMatch(value))
          key,
    ];
    expect(offenders, isEmpty);
  });

  test('Model (core) depends on no other layer', () {
    expect(
      offenders(
        (p) => p.startsWith('lib/core/'),
        r"[^']*(services|features|ui|usecases|repositories)/",
      ),
      isEmpty,
    );
  });

  test('Services depend only on the model', () {
    expect(
      offenders(
        (p) => p.startsWith('lib/services/'),
        r"[^']*(features|ui|usecases|repositories)/",
      ),
      isEmpty,
    );
  });

  test('Repositories depend only on services and the model', () {
    expect(
      offenders(
        (p) => p.startsWith('lib/repositories/'),
        r"[^']*(features|ui|usecases)/",
      ),
      isEmpty,
    );
  });

  // Use cases take the model's interfaces (PhotoProcessor, PhotoSaver ...),
  // so tests hand them fakes without any platform.
  test('UseCases depend only on the model, and know no widgets', () {
    expect(
      offenders(
        (p) => p.startsWith('lib/usecases/'),
        r"([^']*(services|features|ui|repositories)/|package:flutter/(material|widgets|cupertino))",
      ),
      isEmpty,
    );
  });

  // So every ViewModel can be tested without building a widget.
  test('ViewModels know neither widgets nor provider', () {
    expect(
      offenders(
        isViewModel,
        r"package:(flutter/(material|widgets|cupertino)|provider/)",
      ),
      isEmpty,
    );
  });

  // A screen builds its ViewModel from AppServices and leaves the rest to it.
  test('Views reach use cases and services only through ViewModels', () {
    final views = [
      for (final MapEntry(:key, :value) in sources.entries)
        if (isView(key) &&
            (RegExp(r"import '[^']*usecases/").hasMatch(value) ||
                RegExp(r"import '[^']*services/(?!app_services\.dart)")
                    .hasMatch(value)))
          key,
    ];
    expect(views, isEmpty);
  });

  test('Services and shared ui do not depend on features', () {
    expect(
      offenders(
        (p) => p.startsWith('lib/services/') || p.startsWith('lib/ui/'),
        r"[^']*features/",
      ),
      isEmpty,
    );
  });
}

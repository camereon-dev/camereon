import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

// A4 で端末・アセットへのアクセスを Service に移したら、対応する例外を削除する。
const _a4Exceptions = {
  ('lib/core/detection/place_name_dictionary.dart', 'rootBundle'),
  ('lib/features/camera/camera_screen.dart', 'package:camera/'),
  ('lib/features/camera/camera_view_model.dart', 'package:camera/'),
  ('lib/features/editor/photo_editor_screen.dart', 'package:camera/'),
  ('lib/features/editor/photo_editor_view_model.dart', 'package:camera/'),
};

/// 同じファイルへの依存は import の書き方にかかわらず同じパスで検査する。
String _target(String file, String uri) {
  const package = 'package:camereon/';
  if (uri.startsWith(package)) {
    return Uri.parse('lib/${uri.substring(package.length)}')
        .normalizePath()
        .path;
  }
  return Uri.parse(file).resolve(uri).toString();
}

String? _layerViolation(String file, String target) {
  final layer = file.split('/')[1];
  final forbidden = switch (layer) {
    'core' => const {'services', 'features', 'ui', 'usecases', 'repositories'},
    'services' => const {'features', 'ui', 'usecases', 'repositories'},
    'repositories' => const {'features', 'ui', 'usecases'},
    'usecases' => const {'services', 'features', 'ui', 'repositories'},
    'ui' => const {'features'},
    _ => const <String>{},
  };
  if (target.startsWith('lib/') && forbidden.contains(target.split('/')[1])) {
    return '$layer 層からの禁止依存: $target';
  }

  final view =
      layer == 'ui' ||
      (layer == 'features' &&
          (file.endsWith('_screen.dart') || file.contains('/widgets/')));
  if (view &&
      (target.startsWith('lib/usecases/') ||
          (target.startsWith('lib/services/') &&
              target != 'lib/services/app_services.dart'))) {
    return 'View からの直接依存: $target';
  }
  final viewModel = layer == 'features' && !view;
  const widgetLibraries = {
    'package:flutter/material.dart',
    'package:flutter/widgets.dart',
    'package:flutter/cupertino.dart',
  };
  if (((viewModel || layer == 'usecases') &&
          widgetLibraries.contains(target)) ||
      (viewModel && target.startsWith('package:provider/'))) {
    return '$layer 層からの UI 依存: $target';
  }
  return null;
}

Set<String> _violations(String file, String source) {
  final unit = parseString(content: source, path: file).unit;
  final rules = <String>{};
  final service = file.startsWith('lib/services/');
  for (final directive in unit.directives.whereType<NamespaceDirective>()) {
    for (final literal in [
      directive.uri,
      for (final c in directive.configurations) c.uri,
    ]) {
      final target = _target(file, literal.stringValue!);
      final violation = _layerViolation(file, target);
      if (violation != null) rules.add(violation);
      if (!service) {
        if (target == 'dart:io') rules.add(target);
        for (final plugin in ['package:path_provider/', 'package:camera/']) {
          if (target.startsWith(plugin)) rules.add(plugin);
        }
      }
    }
  }
  if (!service) {
    // トークンを見て、コメントや文字列に書いた説明を違反に数えない。
    for (var token = unit.beginToken; !token.isEof; token = token.next!) {
      if (token.lexeme == 'rootBundle') rules.add('rootBundle');
      if (token.lexeme == 'MethodChannel' && token.next?.lexeme == '(') {
        rules.add('MethodChannel');
      }
    }
  }
  return rules;
}

void main() {
  test('相対パスと package URI で同じ層違反を報告する', () {
    const file = 'lib/features/editor/example_screen.dart';
    const target = 'lib/services/photo_saver.dart';
    for (final uri in [
      '../../services/photo_saver.dart',
      'package:camereon/services/photo_saver.dart',
    ]) {
      expect(_violations(file, 'import "$uri";'), {'View からの直接依存: $target'});
    }
  });

  test('Service 外の端末アクセスを個別に検出する', () {
    const source = """
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:path_provider/path_provider.dart';
final bundle = rootBundle;
final channel = MethodChannel('example');
""";
    expect(_violations('lib/example.dart', source), {
      'dart:io',
      'package:camera/',
      'package:path_provider/',
      'rootBundle',
      'MethodChannel',
    });
    expect(_violations('lib/services/example.dart', source), isEmpty);
  });

  test('lib の層依存と端末アクセスは規約に従う', () {
    final violations = <(String, String)>{};
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final path = file.uri.pathSegments.join('/');
      for (final rule in _violations(path, file.readAsStringSync())) {
        violations.add((path, rule));
      }
    }
    expect(violations.difference(_a4Exceptions), isEmpty);
    expect(
      _a4Exceptions.difference(violations),
      isEmpty,
      reason: '解消した A4 の例外を削除してください',
    );
  });
}

import 'package:camereon/features/camera/library_screen.dart';
import 'package:camereon/features/camera/widgets/camera_layout.dart';
import 'package:camereon/features/settings/settings_screen.dart';
import 'package:camereon/services/app_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_scope.dart';
import 'support/fake_services.dart';

void main() {
  for (final (size, columns) in [
    (const Size(320, 568), 3),
    (const Size(390, 844), 4),
    (const Size(844, 390), 8),
    (const Size(1024, 768), 10),
  ]) {
    testWidgets('画面 $size にカメラ、一覧、設定を収める', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final wide = size.width > size.height;
      final padding = wide
          ? const FakeViewPadding(left: 40, right: 40, bottom: 20)
          : const FakeViewPadding(top: 24, bottom: 34);
      tester.view.padding = padding;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      Future<void> open(Widget widget) async {
        await tester.pumpWidget(
          withServices(
            MaterialApp(home: widget),
            services: AppServices(library: FakeLibrary(total: 50)),
          ),
        );
        await tester.pumpAndSettle();
      }

      const preview = ValueKey('preview'), controls = ValueKey('controls');
      await open(
        const SafeArea(
          child: CameraLayout(
            previewAspectRatio: .75,
            preview: SizedBox.expand(key: preview),
            topBar: SizedBox.expand(),
            controls: SizedBox.expand(key: controls),
          ),
        ),
      );
      final area = tester.getRect(find.byKey(preview));
      final buttons = tester.getRect(find.byKey(controls));
      expect(area.width / area.height, closeTo(.75, .001));
      if (wide) expect(area.right, lessThanOrEqualTo(buttons.left));
      expect(buttons.bottom, lessThanOrEqualTo(size.height - padding.bottom));
      await open(const LibraryScreen());
      final grid = tester.widget<GridView>(find.byType(GridView));
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, columns);
      expect(
        tester.getRect(find.byType(GridView)).left,
        greaterThanOrEqualTo(padding.left),
      );
      await open(const SettingsScreen());
      final list = tester.getRect(find.byType(ListView));
      expect(list.width, lessThanOrEqualTo(640));
      expect(list.bottom, lessThanOrEqualTo(size.height - padding.bottom));
      expect(tester.takeException(), isNull);
    });
  }
}

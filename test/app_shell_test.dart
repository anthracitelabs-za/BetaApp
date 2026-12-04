import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/main.dart';

void main() {
  testWidgets('builds the Scanner route at normal size', (tester) async {
    await tester.pumpWidget(const ScannerApp(fixtureMode: true));
    expect(find.text('Scanner'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps Scanner visible at narrow and enlarged size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const ScannerApp(fixtureMode: true));

    expect(find.text('Scanner'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

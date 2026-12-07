import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/app/scanner_app.dart';

export 'package:qrscanner/app/scanner_app.dart';

void main() {
  const fixtureMode = kDebugMode && bool.fromEnvironment('QRSCANNER_TEST_MODE');
  const deviceTestMode =
      kDebugMode && bool.fromEnvironment('QRSCANNER_DEVICE_TEST_MODE');
  runApp(
    const ScannerApp(fixtureMode: fixtureMode, deviceTestMode: deviceTestMode),
  );
}
